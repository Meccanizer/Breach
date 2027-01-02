#include "game_world.h"

#include "convert.h"
#include "core/panel_mesh.h"
#include "core/noise.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <cstring>
#include <type_traits>

#include <algorithm>

using namespace godot;

// Lets the engine's worker threads do the parts.
static void share_out(int parts, const std::function<void(int)> &do_part) {
    WorkerThreadPool *pool = WorkerThreadPool::get_singleton();
    const auto call = [](void *what, uint32_t part) { (*static_cast<const std::function<void(int)> *>(what))(int(part)); };
    pool->wait_for_group_task_completion(pool->add_native_group_task(call, const_cast<std::function<void(int)> *>(&do_part), parts, -1, true, "Dust and loose pieces"));
}

void GameWorld::_notification(int what) {
    if (Engine::get_singleton()->is_editor_hint()) return;
    if (what == NOTIFICATION_READY) {
        adopt_panels(this);
        show_doors();
        set_physics_process(true);
        set_process(true);
        world.use_workers(share_out);
    } else if (what == NOTIFICATION_PHYSICS_PROCESS) {
        step();
    } else if (what == NOTIFICATION_PROCESS) {
        redraw_walls(get_process_delta_time());
    }
}

// The mesh of a shot wall takes as long as the hit itself. At high frame rates it waits for a frame without a physics
// step, a few milliseconds later, and each wall gets its own; otherwise all of them are drawn at once.
void GameWorld::redraw_walls(double delta) {
    constexpr double FAST = 1.0 / 130; // there are frames without a step in between
    const bool busy = std::exchange(stepped, false);
    if (undrawn.empty() || (busy && delta < FAST)) return;
    while (!undrawn.empty()) {
        const uint32_t id = *undrawn.begin();
        undrawn.erase(undrawn.begin());
        BreakablePanel *panel = panel_for(id);
        if (!panel) continue;
        panel->redraw(world.panel(id));
        if (delta < FAST) return;
    }
}

void GameWorld::take_in(BreakablePanel *panel) {
    const Transform3D at = panel->get_global_transform().orthonormalized();
    const core::Pose pose{to_core(at.origin), to_core(at.basis.get_column(0)), to_core(at.basis.get_column(1)), to_core(at.basis.get_column(2))};
    const uint32_t id = world.add_panel(pose, panel->new_grid());
    panels.push_back(ObjectID(panel->get_instance_id()));
    panel_ids[panel->get_instance_id()] = id;
    if (panel->get_hinge() > 0) {
        world.hang(id, panel->get_hinge() == 2);
        world.set_door(id, Math::deg_to_rad(panel->get_start_angle()));
        shown_angles.push_back(0);
    }
}

void GameWorld::adopt_panels(Node *node) {
    for (int i = 0; i < node->get_child_count(); i++) {
        Node *child = node->get_child(i);
        if (BreakablePanel *panel = Object::cast_to<BreakablePanel>(child)) {
            take_in(panel);
        }
        adopt_panels(child);
    }
}

BreakablePanel *GameWorld::panel_for(uint32_t id) const {
    return id && id <= panels.size() ? Object::cast_to<BreakablePanel>(ObjectDB::get_instance(panels[id - 1])) : nullptr;
}

uint32_t GameWorld::id_of(BreakablePanel *panel) const {
    if (!panel) return 0;
    auto found = panel_ids.find(panel->get_instance_id());
    return found == panel_ids.end() ? 0 : found->second;
}

void GameWorld::use_door(BreakablePanel *door, const Vector3 &user) {
    const uint32_t id = id_of(door);
    ERR_FAIL_COND_MSG(!id || !world.is_door(id), "This is not a door of this GameWorld.");
    if (world.is_barred(id)) return;
    world.use_door(id, to_core(user));
    emit_signal("door_used", door, !Math::is_zero_approx(world.door_target(id)));
}

void GameWorld::set_door(BreakablePanel *door, float angle, float target) {
    if (const uint32_t id = id_of(door)) world.set_door(id, Math::deg_to_rad(angle), Math::deg_to_rad(target));
}

float GameWorld::door_target(BreakablePanel *door) const {
    const uint32_t id = id_of(door);
    return id ? Math::rad_to_deg(world.door_target(id)) : 0;
}

void GameWorld::bar_doors(const Array &doors, const Array &boards, bool locked, const Vector3 &lock) {
    std::vector<uint32_t> ids[2];
    for (int k = 0; k < 2; k++) {
        const Array &all = k ? boards : doors;
        for (int i = 0; i < all.size(); i++)
            if (const uint32_t id = id_of(Object::cast_to<BreakablePanel>(all[i]))) ids[k].push_back(id);
    }
    ERR_FAIL_COND_MSG(ids[0].empty(), "There is no door of this GameWorld to bar.");
    world.bar_doors(ids[0], ids[1], locked, to_core(lock));
}

bool GameWorld::is_barred(BreakablePanel *door) const {
    const uint32_t id = id_of(door);
    return id && world.is_barred(id);
}

bool GameWorld::is_locked(BreakablePanel *door) const {
    const uint32_t id = id_of(door);
    return id && world.is_locked(id);
}

void GameWorld::hold_door(BreakablePanel *door, bool held) {
    if (const uint32_t id = id_of(door)) world.hold_door(id, held);
}

float GameWorld::door_angle(BreakablePanel *door) const {
    const uint32_t id = id_of(door);
    return id ? Math::rad_to_deg(world.door_angle(id)) : 0;
}

int GameWorld::door_turns(BreakablePanel *door) const {
    const uint32_t id = id_of(door);
    const float left = id ? world.door_target(id) - world.door_angle(id) : 0;
    return left > 0 ? 1 : left < 0 ? -1 : 0;
}

void GameWorld::show_doors() {
    const std::vector<core::Door> &doors = world.doors();
    for (size_t i = 0; i < doors.size(); i++) {
        if (doors[i].angle == shown_angles[i]) continue;
        shown_angles[i] = doors[i].angle;
        const core::Pose &pose = world.pose(doors[i].panel);
        if (BreakablePanel *panel = panel_for(doors[i].panel)) {
            Basis turned;
            turned.set_column(0, to_godot(pose.right));
            turned.set_column(1, to_godot(pose.up));
            turned.set_column(2, to_godot(pose.normal));
            panel->set_global_transform(Transform3D(turned, to_godot(pose.origin)));
            if (doors[i].angle == doors[i].target) emit_signal("door_stopped", panel, !Math::is_zero_approx(doors[i].angle));
        }
    }
}

int GameWorld::fire(int gun, const Vector3 &pos, const Vector3 &dir, float stray, int64_t seed, int64_t owner, int rewind) {
    ERR_FAIL_INDEX_V(gun, core::GUN_COUNT, 0);
    core::BulletDef def = core::GUNS[gun];
    def.speed *= speed_scale;
    return int(world.fire(def, to_core(pos), to_core(dir), stray, uint32_t(seed), uint32_t(owner), gun, rewind));
}

void GameWorld::set_body(int64_t id, const PackedFloat32Array &parts) {
    ERR_FAIL_COND(parts.size() % 8 != 0);
    std::vector<core::BodyPart> all;
    for (int i = 0; i < parts.size(); i += 8)
        all.push_back({{parts[i], parts[i + 1], parts[i + 2]}, {parts[i + 3], parts[i + 4], parts[i + 5]}, parts[i + 6], core::Zone(CLAMP(int(parts[i + 7]), 0, core::ZONES - 1))});
    world.set_body(uint32_t(id), std::move(all));
}

void GameWorld::remove_body(int64_t id) { world.remove_body(uint32_t(id)); }

static_assert(std::is_trivially_copyable_v<core::Change>);

PackedByteArray GameWorld::take_changes() {
    const std::vector<core::Change> changes = world.take_changes();
    PackedByteArray bytes;
    if (changes.empty()) return bytes;
    bytes.resize(int64_t(changes.size() * sizeof(core::Change)));
    std::memcpy(bytes.ptrw(), changes.data(), changes.size() * sizeof(core::Change));
    return bytes;
}

void GameWorld::apply_changes(const PackedByteArray &bytes) {
    ERR_FAIL_COND(bytes.size() % sizeof(core::Change) != 0);
    std::vector<core::Change> changes(bytes.size() / sizeof(core::Change));
    std::memcpy(changes.data(), bytes.ptr(), size_t(bytes.size()));
    for (const core::Change &change : changes) {
        const std::vector<uint32_t> walls = world.apply(change);
        if (walls.empty() || change.type == core::Change::Burst) continue; // grenades are shown in the next step
        BreakablePanel *panel = panel_for(change.panel);
        if (change.type == core::Change::Blasted && panel) {
            const float z = change.from_back ? -panel->get_thickness() : 0;
            show_blast(panel, walls, panel->get_global_transform().xform(Vector3(change.at.x, change.at.y, z)), panel->get_global_transform().basis.get_column(2).normalized(), change.heavy);
            continue;
        }
        (world.panel(change.panel).any_removed() ? changed : undrawn).insert(change.panel);
        if (change.type == core::Change::Wrecked) blasted.insert(change.panel);
    }
}

float GameWorld::bullet_speed(int gun) const {
    ERR_FAIL_INDEX_V(gun, core::GUN_COUNT, 0);
    return core::GUNS[gun].speed * speed_scale;
}

void GameWorld::blast(BreakablePanel *panel, const Vector3 &world_pos, bool heavy) {
    ERR_FAIL_NULL(panel);
    auto found = panel_ids.find(panel->get_instance_id());
    ERR_FAIL_COND_MSG(found == panel_ids.end(), "This panel does not belong to this GameWorld.");
    const Vector3 local = panel->get_global_transform().affine_inverse().xform(world_pos);
    const core::Blast kind = heavy ? core::Blast::Heavy : core::Blast::Strip;
    const uint32_t seed = found->second * 7919u + ++blasts;
    const bool from_back = local.z < -panel->get_thickness() * 0.5f;
    show_blast(panel, world.blast(found->second, {float(local.x), float(local.y)}, kind, seed, from_back), world_pos, panel->get_global_transform().basis.get_column(2).normalized(), heavy);
}

void GameWorld::show_blast(BreakablePanel *panel, const std::vector<uint32_t> &walls, const Vector3 &world_pos, const Vector3 &normal, bool heavy) {
    for (uint32_t id : walls) {
        if (world.panel(id).any_removed()) {
            changed.insert(id);
            blasted.insert(id);
        } else {
            undrawn.insert(id); // held, but blackened
        }
    }
    emit_signal("exploded", panel, world_pos, normal, heavy);
}

bool GameWorld::strike(BreakablePanel *panel, const Vector3 &pos, const Vector3 &way, float energy) {
    ERR_FAIL_NULL_V(panel, false);
    auto found = panel_ids.find(panel->get_instance_id());
    if (found == panel_ids.end()) return false;
    return world.strike(found->second, to_core(pos), to_core(way), energy);
}

bool GameWorld::hurt_door(BreakablePanel *door, float share, const Vector3 &pos, const Vector3 &way) {
    const uint32_t id = id_of(door);
    return id && world.hurt_door(id, share, to_core(pos), to_core(way.normalized()));
}

Dictionary GameWorld::blow(const Vector3 &eye, const Vector3 &way, bool butt, int owner, bool hit_people) {
    Dictionary found;
    ERR_FAIL_COND_V(way.is_zero_approx(), found);
    const auto landed = world.blow(to_core(eye), to_core(way), core::BLOWS[butt], uint32_t(owner), hit_people);
    if (!landed.landed) return found;
    found["at"] = to_godot(landed.pos);
    found["body"] = int64_t(landed.body);
    found["wall"] = landed.panel ? int(world.panel(landed.panel).material()) : -1;
    return found;
}

void GameWorld::fling_door(BreakablePanel *door) {
    if (const uint32_t id = id_of(door)) world.fling_door(id);
}

void GameWorld::adopt(BreakablePanel *panel) {
    ERR_FAIL_NULL(panel);
    if (!id_of(panel)) take_in(panel);
}

void GameWorld::draw_up(BreakablePanel *blind, float share) {
    const uint32_t id = id_of(blind);
    if (!id) return;
    blind->set_drawn(CLAMP(share, 0.0f, 1.0f));
    world.draw_up(id, blind->is_away());
    blind->show_grid(world.panel(id));
}

void GameWorld::repair(BreakablePanel *panel) {
    const uint32_t id = id_of(panel);
    if (!id) return;
    changed.erase(id);
    undrawn.erase(id);
    blasted.erase(id);
    world.panel(id) = panel->new_grid();
    panel->show_grid(world.panel(id));
    emit_signal("panel_opened", panel);
}

PackedInt32Array GameWorld::solid_tiles(BreakablePanel *panel) {
    PackedInt32Array result;
    const uint32_t id = id_of(panel);
    if (id && !panel->is_away()) {
        for (const auto &rect : core::solid_rects(world.panel(id))) {
            result.push_back(rect.c);
            result.push_back(rect.r);
            result.push_back(rect.w);
            result.push_back(rect.h);
        }
    }
    return result;
}

void GameWorld::wreck(BreakablePanel *panel) {
    const uint32_t id = id_of(panel);
    if (!id || !world.panel(id).solid_count()) return;
    world.wreck(id);
    changed.insert(id);
    blasted.insert(id);
}

void GameWorld::clear_out(BreakablePanel *panel) {
    const uint32_t id = id_of(panel);
    if (id && world.clear_out(id)) changed.insert(id);
}

void GameWorld::retire(BreakablePanel *panel) {
    const uint32_t id = id_of(panel);
    if (!id) return;
    core::PanelGrid &grid = world.panel(id);
    grid.remove_all();
    grid.take_removed();
    panel->show_grid(grid);
}

void GameWorld::frame_doors(const Array &leaves, const PackedInt32Array &boxes) {
    std::vector<uint32_t> doors;
    std::vector<int> solids;
    for (int i = 0; i < leaves.size(); ++i) {
        const uint32_t id = id_of(Object::cast_to<BreakablePanel>(leaves[i]));
        if (id && world.is_door(id)) doors.push_back(id);
    }
    for (int i = 0; i < boxes.size(); ++i)
        if (world.box_kind(boxes[i]) == 2) solids.push_back(boxes[i]);
    if (doors.empty() || solids.empty()) return;
    frame_leaves[doors.front()] = doors;
    world.frame_doors(std::move(doors), std::move(solids));
}

int GameWorld::add_box(const AABB &box) { return world.add_box(to_core(box.position), to_core(box.get_end())); }
void GameWorld::move_box(int id, const AABB &box) { world.move_box(id, to_core(box.position), to_core(box.get_end())); }

static core::Pose pose_of(const Transform3D &at) {
    const Basis b = at.basis.orthonormalized();
    return {to_core(at.origin), to_core(b.get_column(0)), to_core(b.get_column(1)), to_core(b.get_column(2))};
}
int GameWorld::add_solid(const Transform3D &middle, const Vector3 &size, float keeps) { return world.add_solid(pose_of(middle), to_core(size), keeps); }
void GameWorld::move_solid(int id, const Transform3D &middle) { world.move_solid(id, pose_of(middle)); }
void GameWorld::remove_box(int id) { world.remove_box(id); }

void GameWorld::step() {
    world.step();
    show_doors();
    for (const core::Event &event : world.take_events()) announce(event);
    for (const core::Burst &burst : world.take_bursts()) {
        burst_by = burst.owner;
        show_blast(panel_for(burst.panel), burst.walls, to_godot(burst.pos), to_godot(burst.normal), true);
        burst_by = -1;
    }
    stepped = true;
    // However many bullets hit a wall in this step, it is opened once.
    for (uint32_t id : std::exchange(changed, {})) {
        if (BreakablePanel *panel = panel_for(id)) {
            core::PanelGrid &grid = world.panel(id);
            undrawn.insert(id);
            panel->open_up(grid);
            PackedVector3Array places, drops;
            const Transform3D at = panel->get_global_transform();
            auto center = [&](const core::Cell &c) {
                return at.xform(Vector3((c.c + 0.5f) * grid.piece(), (c.r + 0.5f) * grid.piece(), -grid.thickness() * 0.5f));
            };
            std::vector<core::Cell> fallen;
            for (const core::Cell &c : grid.take_removed(&fallen)) places.push_back(center(c));
            for (const core::Cell &c : fallen) drops.push_back(center(c));
            const bool blast = blasted.erase(id) > 0;
            emit_signal("panel_opened", panel);
            emit_signal("pieces_broken", panel, places, blast);
            if (!places.is_empty()) emit_signal("panel_fragments", panel, places, drops, blast);
        }
    }
}

void GameWorld::announce(const core::Event &e) {
    const Vector3 pos = to_godot(e.pos), normal = to_godot(e.normal);
    switch (e.type) {
        case core::Event::DoorBurst: emit_signal("door_burst", panel_for(e.panel), pos, to_godot(e.way)); break;
        case core::Event::LockBroken: emit_signal("lock_broken", panel_for(e.panel), pos, to_godot(e.way)); break;
        case core::Event::BoardBroke:
            changed.insert(e.panel);
            emit_signal("board_broke", panel_for(e.panel), pos, to_godot(e.way));
            break;
        case core::Event::FrameBroke:
            for (uint32_t leaf : frame_leaves.at(e.panel))
                if (world.panel(leaf).any_removed()) {
                    changed.insert(leaf);
                    blasted.insert(leaf);
                }
            emit_signal("door_frame_broke", panel_for(e.panel), to_godot(e.way));
            break;
        case core::Event::Fired: emit_signal("bullet_fired", int(e.bullet), pos, normal); break;
        case core::Event::PanelHit:
            if (e.hit == core::Hit::Mark) undrawn.insert(e.panel);
            else if (e.hit != core::Hit::None) changed.insert(e.panel);
            emit_signal("bullet_contact", int(e.bullet), pos, e.ended);
            emit_signal("panel_hit", panel_for(e.panel), pos, normal, int(e.hit));
            if (e.ended) emit_signal("bullet_ended", int(e.bullet), pos);
            break;
        case core::Event::BoxHit:
            if (world.box_serial(e.box) == e.box_serial) {
                if (e.gun == core::FIST.kind || e.gun == core::BUTT.kind)
                    emit_signal("box_melee", pos, e.box, to_godot(e.way));
                emit_signal("box_hit", pos, normal, e.box, e.damage, to_godot(e.way));
            }
            if (e.ended) emit_signal("bullet_ended", int(e.bullet), pos);
            break;
        case core::Event::BodyHit:
            emit_signal("body_hit", int64_t(e.body), int(e.zone), e.gun, e.damage, pos, to_godot(e.way), int64_t(e.owner), e.far, int64_t(e.shot));
            if (e.ended) emit_signal("bullet_ended", int(e.bullet), pos);
            break;
        case core::Event::Expired: emit_signal("bullet_ended", int(e.bullet), pos); break;
    }
}

void GameWorld::pour_smoke(const Vector3 &pos) { world.pour_smoke(to_core(pos)); }

int GameWorld::throw_smoke(const Vector3 &pos, const Vector3 &velocity) { return int(world.throw_can(to_core(pos), to_core(velocity))); }

PackedVector3Array GameWorld::smoke_cans() const {
    PackedVector3Array out;
    for (const core::Can &can : world.cans()) out.push_back(to_godot(can.pos));
    return out;
}

float GameWorld::smoke_between(const Vector3 &a, const Vector3 &b) const { return world.smoke_between(to_core(a), to_core(b)); }

bool GameWorld::sun_reaches(const AABB &box, const Vector3 &to_sun, float apart) const {
    return world.sun_reaches(to_core(box.position), to_core(box.get_end()), to_core(to_sun), apart);
}
PackedByteArray GameWorld::sun_reaches_each(const PackedVector3Array &corners, const Vector3 &to_sun, float apart) const {
    std::vector<core::Vec3> all;
    for (const Vector3 &corner : corners) all.push_back(to_core(corner));
    PackedByteArray reached;
    for (uint8_t one : world.sun_reaches(all, to_core(to_sun), apart)) reached.push_back(one);
    return reached;
}
float GameWorld::openness(const Vector3 &a, const Vector3 &b) const { return world.openness(to_core(a), to_core(b)); }
bool GameWorld::is_clear(const Vector3 &a, const Vector3 &b) const { return world.lets_light(to_core(a), to_core(b)); }
bool GameWorld::can_see(const Vector3 &a, const Vector3 &b) const { return world.can_see(to_core(a), to_core(b)); }

void GameWorld::light_smoke(const Color &around, const PackedVector3Array &places, const PackedColorArray &colors, const PackedFloat32Array &ranges) {
    ERR_FAIL_COND(places.size() != colors.size() || places.size() != ranges.size());
    std::vector<core::Lamp> lamps;
    for (int i = 0; i < places.size(); i++)
        lamps.push_back({to_core(places[i]), {colors[i].r, colors[i].g, colors[i].b}, ranges[i], ranges[i] <= 0});
    world.light_smoke({around.r, around.g, around.b}, std::move(lamps));
}

Color GameWorld::light_at(const Vector3 &pos) const {
    const core::Vec3 light = world.light_at(to_core(pos));
    return Color(light.x, light.y, light.z);
}

Color GameWorld::smoke_at(const Vector3 &pos) const {
    const core::Smoke::Inside here = world.smoke().at(to_core(pos));
    return Color(here.light.x, here.light.y, here.light.z, here.thickness);
}

void GameWorld::draw_smoke(const Ref<MultiMesh> &onto, const Vector3 &eye, const Vector3 &ahead, float fraction, const TypedArray<Plane> &frustum) {
    ERR_FAIL_COND(onto.is_null());
    constexpr float UNSEEN = 0.039f; // thinner than this the shader rounds all of it down to nothing
    constexpr int FLOATS = 20; // 12 for the transform, 4 for the color, 4 of our own
    const int room = onto->get_instance_count();
    const std::vector<core::Puff> &puffs = world.smoke().puffs();
    const float back = core::TICK * (1 - fraction);
    smoke_order.clear();
    if (!puffs.empty()) {
        Plane planes[6];
        const int plane_count = std::min(6, int(frustum.size()));
        for (int side = 0; side < plane_count; side++) planes[side] = frustum[side];

        for (int i = 0; i < int(puffs.size()); i++) {
            const core::Puff &p = puffs[i];
            const float thickness = p.density() * core::tuning::SMOKE_THICK;
            if (thickness <= UNSEEN) continue;
            const Vector3 at = to_godot(p.pos - p.vel * back);
            // A camera-facing square projects onto each plane by at most this half-width.
            const float extent = p.radius * 1.415f;
            bool outside = false;
            for (int side = 0; side < plane_count; side++) {
                if (planes[side].distance_to(at) <= extent) continue;
                outside = true;
                break;
            }
            if (!outside) smoke_order.push_back({(at - eye).dot(ahead), i, thickness});
        }
    }
    const int count = std::min(room, int(smoke_order.size()));
    if (count == 0) {
        if (onto->get_visible_instance_count() != 0) onto->set_visible_instance_count(0);
        return;
    }
    std::sort(smoke_order.begin(), smoke_order.end(), [](const SmokeDraw &a, const SmokeDraw &b) {
        return a.depth == b.depth ? a.index < b.index : a.depth > b.depth;
    });
    if (buffer.size() != room * FLOATS) buffer.resize(room * FLOATS);
    float *out = buffer.ptrw();
    for (int n = 0; n < count; n++, out += FLOATS) {
        const SmokeDraw &draw = smoke_order[smoke_order.size() - count + n];
        const core::Puff &p = puffs[draw.index];
        const core::Vec3 at = p.pos - p.vel * back;
        const float turn = core::chance(p.seed, 3, 3) * 6.2831853f + p.age * (core::chance(p.seed, 4, 3) - 0.5f) * 0.5f;
        // columns of the basis: low corner of the free room, high corner, {radius, turn, thickness}
        const float values[FLOATS] = {
                p.low.x, p.high.x, p.radius, at.x,
                p.low.y, p.high.y, turn, at.y,
                p.low.z, p.high.z, draw.thickness, at.z,
                p.light.x, p.light.y, p.light.z, 1,
                core::chance(p.seed, 5, 3), p.age / p.life, float(int(p.kind)), 1 / (1 + 0.09f * p.crowd)};
        std::copy(values, values + FLOATS, out);
    }
    onto->set_buffer(buffer);
    onto->set_visible_instance_count(count);
}

void GameWorld::raise_dust(const Vector3 &pos, const Vector3 &normal, int kind, float gone, float share) {
    ERR_FAIL_INDEX(kind, 6);
    world.dust(to_core(pos), to_core(normal), core::Material(kind), MAX(gone, 0.0f), share);
}

void GameWorld::throw_bit(int form, int look, const Vector3 &pos, const Vector3 &speed, float size, float high, float life, const Color &tone, const Color &light, float wait) {
    ERR_FAIL_INDEX(form, core::FORMS);
    thrown++;
    core::Bit bit;
    bit.form = core::Form(form);
    bit.look = uint8_t(look);
    bit.pos = to_core(pos);
    bit.vel = to_core(speed);
    bit.size = size;
    bit.high = high;
    bit.life = life;
    bit.age = -wait;
    bit.tone = {tone.r, tone.g, tone.b};
    bit.light = {light.r, light.g, light.b};
    bit.turn = core::chance(thrown, 1, 6) * 6.2831853f;
    bit.spin = (core::chance(thrown, 2, 6) - 0.5f) * 26;
    world.throw_bit(bit);
}

int GameWorld::bit_count(int form) const {
    int count = 0;
    for (const auto *all : {&world.bits().small(), &world.bits().chunks()})
        for (const core::Bit &b : *all) count += int(b.form) == form;
    return count;
}

PackedVector3Array GameWorld::bit_places(int form) const {
    PackedVector3Array out;
    for (const auto *all : {&world.bits().small(), &world.bits().chunks()})
        for (const core::Bit &b : *all)
            if (int(b.form) == form) out.push_back(to_godot(b.pos));
    return out;
}

void GameWorld::draw_bits(const Ref<MultiMesh> &onto, bool chunks, const Vector3 &eye, const Vector3 &ahead, float fraction) {
    ERR_FAIL_COND(onto.is_null());
    constexpr int FLOATS = 20;
    const std::vector<core::Bit> &bits = chunks ? world.bits().chunks() : world.bits().small();
    const int room = onto->get_instance_count();
    if (bits.empty()) {
        if (onto->get_visible_instance_count() != 0) onto->set_visible_instance_count(0);
        return;
    }
    PackedFloat32Array &numbers = bit_buffers[chunks];
    if (numbers.size() != room * FLOATS) numbers.resize(room * FLOATS);
    float *out = numbers.ptrw();
    const core::Vec3 from = to_core(eye), way = to_core(ahead);
    int count = 0;
    for (const core::Bit &b : bits) {
        if (count == room) break;
        if (b.age < 0 || (b.pos - from).dot(way) < -0.3f) continue;
        const core::Vec3 at = b.was + (b.pos - b.was) * fraction;
        // columns of the basis: {size, height, turn}, speed, color
        const float values[FLOATS] = {
                b.size, b.vel.x, b.tone.x, at.x,
                b.high, b.vel.y, b.tone.y, at.y,
                b.turn, b.vel.z, b.tone.z, at.z,
                b.light.x, b.light.y, b.light.z, CLAMP((b.life - b.age) / 0.35f, 0.0f, 1.0f),
                float(int(b.form)) + (b.rests ? 0.5f : 0.0f), float(b.look), core::chance(b.seed, 1, 8), b.age / b.life};
        std::copy(values, values + FLOATS, out);
        out += FLOATS;
        count++;
    }
    onto->set_buffer(numbers);
    onto->set_visible_instance_count(count);
}

PackedInt32Array GameWorld::bullet_ids() const {
    PackedInt32Array out;
    for (const core::Bullet &b : world.bullets()) out.push_back(int(b.id));
    return out;
}

PackedInt32Array GameWorld::bullet_guns() const {
    PackedInt32Array out;
    for (const core::Bullet &b : world.bullets()) out.push_back(b.kind);
    return out;
}

PackedVector3Array GameWorld::bullet_positions() const {
    PackedVector3Array out;
    for (const core::Bullet &b : world.bullets()) out.push_back(to_godot(b.pos));
    return out;
}

PackedVector3Array GameWorld::bullet_velocities() const {
    PackedVector3Array out;
    for (const core::Bullet &b : world.bullets()) out.push_back(to_godot(b.vel));
    return out;
}

void GameWorld::_bind_methods() {
    ClassDB::bind_method(D_METHOD("fire", "gun", "pos", "dir", "stray", "seed", "owner", "rewind_ticks"), &GameWorld::fire, DEFVAL(0.0f), DEFVAL(0), DEFVAL(0), DEFVAL(0));
    ClassDB::bind_method(D_METHOD("set_body", "id", "parts"), &GameWorld::set_body);
    ClassDB::bind_method(D_METHOD("remove_body", "id"), &GameWorld::remove_body);
    ClassDB::bind_method(D_METHOD("lead"), &GameWorld::lead);
    ClassDB::bind_method(D_METHOD("follow"), &GameWorld::follow);
    ClassDB::bind_method(D_METHOD("repair", "panel"), &GameWorld::repair);
    ClassDB::bind_method(D_METHOD("solid_tiles", "panel"), &GameWorld::solid_tiles);
    ClassDB::bind_method(D_METHOD("take_changes"), &GameWorld::take_changes);
    ClassDB::bind_method(D_METHOD("apply_changes", "bytes"), &GameWorld::apply_changes);
    ClassDB::bind_method(D_METHOD("panel_number", "panel"), &GameWorld::panel_number);
    ClassDB::bind_method(D_METHOD("panel_by_number", "number"), &GameWorld::panel_by_number);
    ClassDB::bind_method(D_METHOD("set_door", "door", "angle", "target"), &GameWorld::set_door);
    ClassDB::bind_method(D_METHOD("door_target", "door"), &GameWorld::door_target);
    ClassDB::bind_method(D_METHOD("blast", "panel", "world_pos", "heavy"), &GameWorld::blast);
    ClassDB::bind_method(D_METHOD("grenade_owner"), &GameWorld::grenade_owner);
    ClassDB::bind_method(D_METHOD("adopt", "panel"), &GameWorld::adopt);
    ClassDB::bind_method(D_METHOD("draw_up", "blind", "share"), &GameWorld::draw_up);
    ClassDB::bind_method(D_METHOD("wreck", "panel"), &GameWorld::wreck);
    ClassDB::bind_method(D_METHOD("clear_out", "panel"), &GameWorld::clear_out);
    ClassDB::bind_method(D_METHOD("retire", "panel"), &GameWorld::retire);
    ClassDB::bind_method(D_METHOD("hurt_door", "door", "share", "pos", "way"), &GameWorld::hurt_door);
    ClassDB::bind_method(D_METHOD("fling_door", "door"), &GameWorld::fling_door);
    ClassDB::bind_method(D_METHOD("blow", "eye", "way", "butt", "owner", "hit_people"), &GameWorld::blow, DEFVAL(true));
    ClassDB::bind_method(D_METHOD("strike", "panel", "pos", "way", "energy"), &GameWorld::strike);
    ClassDB::bind_method(D_METHOD("use_door", "door", "user"), &GameWorld::use_door);
    ClassDB::bind_method(D_METHOD("bar_doors", "doors", "boards", "locked", "lock"), &GameWorld::bar_doors);
    ClassDB::bind_method(D_METHOD("is_barred", "door"), &GameWorld::is_barred);
    ClassDB::bind_method(D_METHOD("is_locked", "door"), &GameWorld::is_locked);
    ClassDB::bind_method(D_METHOD("hold_door", "door", "held"), &GameWorld::hold_door);
    ClassDB::bind_method(D_METHOD("door_angle", "door"), &GameWorld::door_angle);
    ClassDB::bind_method(D_METHOD("door_turns", "door"), &GameWorld::door_turns);
    ClassDB::bind_method(D_METHOD("frame_doors", "leaves", "boxes"), &GameWorld::frame_doors);
    ClassDB::bind_method(D_METHOD("add_box", "box"), &GameWorld::add_box);
    ClassDB::bind_method(D_METHOD("move_box", "id", "box"), &GameWorld::move_box);
    ClassDB::bind_method(D_METHOD("add_solid", "middle", "size", "keeps"), &GameWorld::add_solid);
    ClassDB::bind_method(D_METHOD("move_solid", "id", "middle"), &GameWorld::move_solid);
    ClassDB::bind_method(D_METHOD("remove_box", "id"), &GameWorld::remove_box);
    ClassDB::bind_method(D_METHOD("set_speed_scale", "value"), &GameWorld::set_speed_scale);
    ClassDB::bind_method(D_METHOD("get_speed_scale"), &GameWorld::get_speed_scale);
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "speed_scale", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_speed_scale", "get_speed_scale");
    ClassDB::bind_method(D_METHOD("bullet_speed", "gun"), &GameWorld::bullet_speed);
    ClassDB::bind_method(D_METHOD("pour_smoke", "pos"), &GameWorld::pour_smoke);
    ClassDB::bind_method(D_METHOD("throw_smoke", "pos", "velocity"), &GameWorld::throw_smoke);
    ClassDB::bind_method(D_METHOD("smoke_cans"), &GameWorld::smoke_cans);
    ClassDB::bind_method(D_METHOD("smoke_count"), &GameWorld::smoke_count);
    ClassDB::bind_method(D_METHOD("smoke_between", "a", "b"), &GameWorld::smoke_between);
    ClassDB::bind_method(D_METHOD("sun_reaches", "box", "to_sun", "apart"), &GameWorld::sun_reaches);
    ClassDB::bind_method(D_METHOD("sun_reaches_each", "corners", "to_sun", "apart"), &GameWorld::sun_reaches_each);
    ClassDB::bind_method(D_METHOD("openness", "a", "b"), &GameWorld::openness);
    ClassDB::bind_method(D_METHOD("is_clear", "a", "b"), &GameWorld::is_clear);
    ClassDB::bind_method(D_METHOD("can_see", "a", "b"), &GameWorld::can_see);
    ClassDB::bind_method(D_METHOD("light_smoke", "around", "places", "colors", "ranges"), &GameWorld::light_smoke);
    ClassDB::bind_method(D_METHOD("draw_smoke", "onto", "eye", "ahead", "fraction", "frustum"), &GameWorld::draw_smoke);
    ClassDB::bind_method(D_METHOD("smoke_at", "pos"), &GameWorld::smoke_at);
    ClassDB::bind_method(D_METHOD("light_at", "pos"), &GameWorld::light_at);
    ClassDB::bind_method(D_METHOD("raise_dust", "pos", "normal", "kind", "gone", "share"), &GameWorld::raise_dust, DEFVAL(0.0f), DEFVAL(1.0f));
    ClassDB::bind_method(D_METHOD("box_kind", "box"), &GameWorld::box_kind);
    ClassDB::bind_method(D_METHOD("throw_bit", "form", "look", "pos", "speed", "size", "high", "life", "tone", "light", "wait"), &GameWorld::throw_bit, DEFVAL(0.0f));
    ClassDB::bind_method(D_METHOD("bit_count", "form"), &GameWorld::bit_count);
    ClassDB::bind_method(D_METHOD("bit_places", "form"), &GameWorld::bit_places);
    ClassDB::bind_method(D_METHOD("draw_bits", "onto", "chunks", "eye", "ahead", "fraction"), &GameWorld::draw_bits);
    ClassDB::bind_method(D_METHOD("bullet_ids"), &GameWorld::bullet_ids);
    ClassDB::bind_method(D_METHOD("bullet_guns"), &GameWorld::bullet_guns);
    ClassDB::bind_method(D_METHOD("bullet_positions"), &GameWorld::bullet_positions);
    ClassDB::bind_method(D_METHOD("bullet_velocities"), &GameWorld::bullet_velocities);

    const PropertyInfo id(Variant::INT, "id"), pos(Variant::VECTOR3, "pos"), normal(Variant::VECTOR3, "normal");
    const PropertyInfo panel(Variant::OBJECT, "panel", PROPERTY_HINT_NODE_TYPE, "BreakablePanel", PROPERTY_USAGE_DEFAULT, "BreakablePanel");
    ADD_SIGNAL(MethodInfo("door_burst", PropertyInfo(Variant::OBJECT, "door"), pos, PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("lock_broken", PropertyInfo(Variant::OBJECT, "door"), pos, PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("board_broke", panel, pos, PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("bullet_fired", id, pos, PropertyInfo(Variant::VECTOR3, "direction")));
    ADD_SIGNAL(MethodInfo("bullet_contact", PropertyInfo(Variant::INT, "bullet"), pos, PropertyInfo(Variant::BOOL, "stopped")));
    ADD_SIGNAL(MethodInfo("panel_hit", panel, pos, normal, PropertyInfo(Variant::INT, "hit"))); // 1 mark, 2 opened, 3 shattered
    ADD_SIGNAL(MethodInfo("panel_opened", panel));
    ADD_SIGNAL(MethodInfo("body_hit", PropertyInfo(Variant::INT, "body"), PropertyInfo(Variant::INT, "zone"), PropertyInfo(Variant::INT, "gun"), PropertyInfo(Variant::FLOAT, "damage"), pos, PropertyInfo(Variant::VECTOR3, "way"), PropertyInfo(Variant::INT, "owner"), PropertyInfo(Variant::FLOAT, "far"), PropertyInfo(Variant::INT, "shot")));
    ADD_SIGNAL(MethodInfo("door_frame_broke", panel, PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("pieces_broken", panel, PropertyInfo(Variant::PACKED_VECTOR3_ARRAY, "places"), PropertyInfo(Variant::BOOL, "blast")));
    ADD_SIGNAL(MethodInfo("panel_fragments", panel, PropertyInfo(Variant::PACKED_VECTOR3_ARRAY, "places"),
                          PropertyInfo(Variant::PACKED_VECTOR3_ARRAY, "drops"), PropertyInfo(Variant::BOOL, "blast")));
    ADD_SIGNAL(MethodInfo("exploded", panel, pos, normal, PropertyInfo(Variant::BOOL, "heavy")));
    ADD_SIGNAL(MethodInfo("door_used", panel, PropertyInfo(Variant::BOOL, "opens")));
    ADD_SIGNAL(MethodInfo("door_stopped", panel, PropertyInfo(Variant::BOOL, "open")));
    ADD_SIGNAL(MethodInfo("box_melee", pos, PropertyInfo(Variant::INT, "box"), PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("box_hit", pos, normal, PropertyInfo(Variant::INT, "box"), PropertyInfo(Variant::FLOAT, "damage"), PropertyInfo(Variant::VECTOR3, "way")));
    ADD_SIGNAL(MethodInfo("bullet_ended", id, pos));
}
