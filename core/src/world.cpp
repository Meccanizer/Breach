#include "core/world.h"

#include "core/noise.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace core {
namespace {

constexpr float EDGE = 1e-4f; // panels reach this far past their edge, so neighbors leave no gap

// Narrows [t0, t1] to where p + d * t lies within [low, high]. False when nothing is left.
bool clip(float p, float d, float low, float high, float &t0, float &t1) {
    if (d == 0) return p >= low && p <= high;
    float a = (low - p) / d, b = (high - p) / d;
    if (a > b) std::swap(a, b);
    t0 = std::max(t0, a);
    t1 = std::min(t1, b);
    return t0 <= t1;
}

Vec3 to_local(const Pose &pose, Vec3 v) {
    return {v.dot(pose.right), v.dot(pose.up), v.dot(pose.normal)};
}

float box_width(const PanelGrid &g) { return g.cols() * g.piece(); }
float box_height(const PanelGrid &g) { return g.rows() * g.piece(); }

// Follows the segment from piece to piece and reports the first solid one. axis: what it crossed last, 0 for x and 1 for y.
bool first_solid(const PanelGrid &g, Vec3 p, Vec3 d, float t0, float t1, float &t_hit, Cell &cell, int &axis) {
    const float size = g.piece();
    const float x = (p.x + d.x * t0) / size, y = (p.y + d.y * t0) / size;
    int c = std::clamp(int(std::floor(x)), 0, g.cols() - 1);
    int r = std::clamp(int(std::floor(y)), 0, g.rows() - 1);
    const float dx = d.x / size, dy = d.y / size;
    const int step_c = dx > 0 ? 1 : -1, step_r = dy > 0 ? 1 : -1;
    constexpr float NEVER = 1e9f;
    float next_c = dx != 0 ? t0 + (c + (dx > 0 ? 1 : 0) - x) / dx : NEVER;
    float next_r = dy != 0 ? t0 + (r + (dy > 0 ? 1 : 0) - y) / dy : NEVER;
    const float every_c = dx != 0 ? std::abs(1 / dx) : NEVER, every_r = dy != 0 ? std::abs(1 / dy) : NEVER;
    float t = t0;
    while (true) {
        if (g.solid(c, r)) {
            t_hit = t;
            cell = {c, r};
            return true;
        }
        if (next_c < next_r) {
            t = next_c;
            next_c += every_c;
            c += step_c;
            axis = 0;
        } else {
            t = next_r;
            next_r += every_r;
            r += step_r;
            axis = 1;
        }
        if (t > t1 || c < 0 || r < 0 || c >= g.cols() || r >= g.rows()) return false;
    }
}

} // namespace

float damage_at(const BulletDef &def, float travelled) {
    const float fade = std::clamp((travelled - def.full_to) / (def.half_at - def.full_to), 0.0f, 1.0f);
    return def.damage * (1 - 0.5f * fade);
}

uint32_t World::add_panel(const Pose &pose, PanelGrid grid) {
    if (std::abs(pose.normal.y) > 0.99f && grid.material() != Material::Glass && grid.material() != Material::Blind)
        grid.lay_flat();
    panels_.push_back({pose, std::move(grid)});
    sorted_ = false;
    return uint32_t(panels_.size());
}

const Door *World::door(uint32_t panel) const {
    for (const Door &one : doors_)
        if (one.panel == panel) return &one;
    return nullptr;
}

void World::hang(uint32_t panel, bool right_hinge) {
    Door one;
    one.panel = panel;
    one.right_hinge = right_hinge;
    one.closed = panels_[panel - 1].pose;
    this->panel(panel).hang(right_hinge);
    doors_.push_back(one);
    sorted_ = false;
}

void World::set_door(uint32_t panel, float angle) {
    if (Door *one = door(panel)) {
        one->target = angle;
        swing(*one, angle);
    }
}

void World::set_door(uint32_t panel, float angle, float target) {
    if (Door *one = door(panel)) {
        one->target = target;
        swing(*one, angle);
    }
}

void World::use_door(uint32_t panel, Vec3 user) {
    Door *one = door(panel);
    if (!one || !this->panel(panel).solid_count() || is_barred(panel)) return;
    const bool in_front = (user - one->closed.origin).dot(one->closed.normal) > 0;
    one->target = one->target != 0 ? 0 : in_front ? -tuning::DOOR_OPEN : tuning::DOOR_OPEN;
}

void World::bar_doors(std::vector<uint32_t> doors, std::vector<uint32_t> boards, bool locked, Vec3 lock) {
    sorted_ = false;
    for (const auto *all : {&doors, &boards})
        for (uint32_t id : *all) panels_[id - 1].bar = int(bars_.size());
    bars_.push_back({std::move(doors), std::move(boards), locked, lock});
}

bool World::is_barred(uint32_t id) const {
    const Bar *bar = bar_of(id);
    return bar && (bar->locked || std::any_of(bar->boards.begin(), bar->boards.end(), [&](uint32_t board) { return panels_[board - 1].grid.solid_count() > 0; }));
}

void World::break_lock(Bar &bar, Vec3 way) {
    if (!bar.locked) return;
    bar.locked = false;
    const bool from_back = way.dot(panels_[bar.doors[0] - 1].pose.normal) > 0;
    note({Change::Unlocked, 0, from_back, 0, bar.doors[0]});
    Event e;
    e.type = Event::LockBroken;
    e.panel = bar.doors[0];
    e.pos = bar.lock;
    e.way = way;
    events_.push_back(e);
}

void World::snap(uint32_t id, Vec3 pos, Vec3 way) {
    PanelGrid &grid = panel(id);
    if (!grid.solid_count()) return;
    const Pose &pose = panels_[id - 1].pose;
    const Vec3 at = to_local(pose, pos - pose.origin);
    note({Change::Snapped, 0, way.dot(pose.normal) > 0, 0, id, 0, {at.x, at.y}});
    grid.remove_all();
    grid.take_removed(); // it falls as it is, not in crumbs
    Event e;
    e.type = Event::BoardBroke;
    e.panel = id;
    e.pos = pos;
    e.way = way;
    events_.push_back(e);
}

void World::check_board(uint32_t id, Vec3 pos, Vec3 way) {
    if (follows_ || !is_board(id)) return;
    const PanelGrid &grid = panel(id);
    for (int c = 0; c < grid.cols(); c++) {
        int left = 0;
        for (int r = 0; r < grid.rows(); r++) left += grid.solid(c, r);
        if (left <= grid.rows() * tuning::BOARD_HOLDS) return snap(id, pos, way);
    }
}

void World::release(uint32_t id, Vec3 way) {
    Bar *bar = bar_of(id);
    if (!bar) return;
    break_lock(*bar, way);
    for (uint32_t board : bar->boards) {
        const Pose &pose = panels_[board - 1].pose;
        snap(board, pose.origin + pose.right * (box_width(panel(board)) / 2) + pose.up * (box_height(panel(board)) / 2), way);
    }
}

void World::shoot_locks(Vec3 from, Vec3 to) {
    if (follows_) return;
    const Vec3 way = to - from;
    const float length = way.dot(way);
    for (Bar &bar : bars_) {
        if (!bar.locked) continue;
        const float t = length > 0 ? std::clamp((bar.lock - from).dot(way) / length, 0.0f, 1.0f) : 0;
        if ((from + way * t - bar.lock).length() < tuning::LOCK_SHOT) break_lock(bar, way.normalized());
    }
}

bool World::hurt_door(uint32_t id, float share, Vec3 pos, Vec3 way) {
    Door *one = door(id);
    if (!one || follows_ || !panel(id).solid_count() || share <= 0 || one->angle != 0 || one->target != 0) return false;
    one->hurt += share;
    if (one->hurt < 0.999f) return false;
    one->hurt = 0;
    one->target = way.dot(one->closed.normal) > 0 ? tuning::DOOR_OPEN : -tuning::DOOR_OPEN;
    one->flung = true;
    Event e;
    e.type = Event::DoorBurst;
    e.panel = id;
    e.pos = pos;
    e.way = way;
    e.normal = way * -1;
    events_.push_back(e);
    release(id, way);
    strike(id, pos, way, tuning::DOOR_BURST);
    return true;
}

World::Landed World::blow(Vec3 eye, Vec3 way, const BlowDef &def, uint32_t owner, bool hit_people) {
    way = way.normalized();
    const Vec3 side = (std::abs(way.y) < 0.9f ? Vec3{-way.z, 0, way.x} : Vec3{0, way.z, -way.y}).normalized();
    const Vec3 up{side.y * way.z - side.z * way.y, side.z * way.x - side.x * way.z, side.x * way.y - side.y * way.x};
    constexpr float WIDE = 0.12f; // what is struck needn't be right in the middle
    const Vec3 around[] = {{}, side * WIDE, side * -WIDE, up * WIDE, up * -WIDE};
    Landed out;
    for (const Vec3 &off : around) {
        const Vec3 delta = (way + off).normalized() * BLOW_REACH;
        const Contact hit = first_contact(eye, delta);
        Bullet hand;
        hand.owner = owner;
        hand.pos = eye;
        float t = std::min(hit.t, 1.001f);
        uint32_t body = 0;
        const BodyPart *part = first_body(hand, delta, t, body);
        // A player blocks a preparation swing, but must not queue a hit for the first combat step.
        if (part && !hit_people) return {};
        if (!part && hit.t > 1) continue;
        out.landed = true;
        out.pos = eye + delta * t;
        Event e;
        e.pos = out.pos;
        e.way = way;
        e.normal = part ? way * -1 : hit.normal;
        e.owner = owner;
        e.gun = def.kind;
        e.damage = def.damage;
        if (part) {
            out.body = e.body = body;
            e.type = Event::BodyHit;
            e.zone = part->zone;
            e.far = CLOSE_UNTIL; // no shot from right in front, which would count more for the head
            events_.push_back(e);
        } else if (hit.panel) {
            out.panel = hit.panel;
            Bar *bar = bar_of(hit.panel);
            if (is_board(hit.panel) && def.energy >= tuning::BOARD_SNAPS) {
                if (!follows_) snap(hit.panel, out.pos, way);
            } else if (bar && bar->locked && door(hit.panel) && (out.pos - bar->lock).length() < tuning::LOCK_NEAR) {
                bar->hurt += def.door * tuning::LOCK_HARD;
                if (!follows_ && bar->hurt >= 1) break_lock(*bar, way);
            } else if (door(hit.panel)) {
                if (!hurt_door(hit.panel, def.door, out.pos, way)) strike(hit.panel, out.pos, way, def.energy);
            } else {
                strike(hit.panel, out.pos, way, def.energy, true);
                strike_beside(hit.panel, out.pos, way, def.energy);
            }
        } else {
            e.type = Event::BoxHit;
            e.box = hit.box;
            e.box_serial = boxes_[hit.box].serial;
            events_.push_back(e);
            hurt_frame(hit.box, def.damage, out.pos, way);
        }
        return out;
    }
    return out;
}

// The glass and the frame of a window lie so close together that one blow meets both.
void World::strike_beside(uint32_t id, Vec3 pos, Vec3 way, float energy) {
    constexpr float NEAR = 0.08f, ASIDE = 0.14f;
    auto thin = [&](uint32_t one) {
        const PanelGrid &grid = panel(one);
        return grid.material() == Material::Glass || (grid.material() == Material::Wood && grid.is_frame());
    };
    if (!thin(id)) return;
    for (uint32_t other = 1; other <= panels_.size(); other++) {
        const Pose &pose = panels_[other - 1].pose;
        if (other == id || !thin(other) || door(other) || panel(other).material() == panel(id).material() || std::abs(pose.normal.dot(panels_[id - 1].pose.normal)) < 0.99f) continue;
        const PanelGrid &grid = panel(other);
        const Vec3 local = to_local(pose, pos - pose.origin);
        if (std::abs(local.z) > NEAR) continue;
        const float p = grid.piece();
        float best = ASIDE * ASIDE;
        Vec2 at{-1, 0};
        for (int r = int(std::floor((local.y - ASIDE) / p)); r <= int((local.y + ASIDE) / p); r++) {
            for (int c = int(std::floor((local.x - ASIDE) / p)); c <= int((local.x + ASIDE) / p); c++) {
                const Vec2 middle{(c + 0.5f) * p, (r + 0.5f) * p};
                const float x = middle.x - local.x, y = middle.y - local.y;
                if (!grid.solid(c, r) || x * x + y * y >= best) continue;
                best = x * x + y * y;
                at = middle;
            }
        }
        if (at.x >= 0) strike(other, pose.origin + pose.right * at.x + pose.up * at.y, way, energy, true);
    }
}

void World::hold_door(uint32_t panel, bool held) {
    if (Door *one = door(panel)) one->held = held;
}

// Turns the leaf around the middle of its hinge edge.
void World::swing(Door &door, float angle) {
    door.angle = angle;
    Pose &now = panels_[door.panel - 1].pose;
    if (angle == 0) {
        now = door.closed; // exactly
        return;
    }
    const PanelGrid &grid = panel(door.panel);
    const float hinge = door.right_hinge ? box_width(grid) : 0, half = grid.thickness() / 2;
    const float c = std::cos(angle), s = std::sin(angle) * (door.right_hinge ? -1.0f : 1.0f);
    const Pose &closed = door.closed;
    const Vec3 post = closed.origin + closed.right * hinge - closed.normal * half;
    now.right = closed.right * c + closed.normal * s;
    now.normal = closed.normal * c - closed.right * s;
    now.origin = post - now.right * hinge + now.normal * half;
}

int World::put_box(const Pose &middle, Vec3 half, float keeps) {
    int id = int(boxes_.size());
    if (free_boxes_.empty()) boxes_.emplace_back();
    else {
        id = free_boxes_.back();
        free_boxes_.pop_back();
        boxes_[id] = {};
    }
    Box &box = boxes_[id];
    box.pose = middle;
    box.half = half;
    box.radius = half.length();
    box.keeps = std::clamp(keeps, 0.0f, 1.0f);
    box.serial = next_box_++;
    if (sorted_) list_box(id);
    return id;
}

int World::add_box(Vec3 min, Vec3 max) {
    return put_box({(min + max) * 0.5f, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, (max - min) * 0.5f, 0);
}

int World::add_solid(const Pose &middle, Vec3 size, float keeps) {
    const int id = put_box(middle, size * 0.5f, keeps);
    boxes_[id].thing = true;
    return id;
}

void World::frame_doors(std::vector<uint32_t> leaves, std::vector<int> solids) {
    if (leaves.empty() || solids.empty()) return;
    const uint32_t frame = uint32_t(frames_.size()) + 1;
    for (int box : solids) boxes_[box].frame = frame;
    frames_.push_back({std::move(leaves), std::move(solids)});
}

void World::hurt_frame(int box, float damage, Vec3 pos, Vec3 way) {
    const uint32_t number = boxes_[box].frame;
    if (follows_ || !number || damage <= 0) return;
    Frame &frame = frames_[number - 1];
    frame.health -= damage;
    if (frame.health <= 0) wreck_frame(frame.doors.front(), pos, way);
}

void World::wreck_frame(uint32_t anchor, Vec3 pos, Vec3 way) {
    for (Frame &frame : frames_) {
        if (frame.doors.front() != anchor || frame.boxes.empty()) continue;
        note({Change::FrameWrecked, 0, 0, 0, anchor});
        for (int box : std::exchange(frame.boxes, {})) remove_box(box);
        Event e;
        e.type = Event::FrameBroke;
        e.panel = anchor;
        e.pos = pos;
        e.way = way;
        events_.push_back(e);
        if (!follows_) for (uint32_t leaf : frame.doors) wreck(leaf);
        return;
    }
}

void World::blast_frames(Vec3 charge, Vec3 normal, uint32_t source, Blast kind) {
    const float reach = kind == Blast::Heavy ? 1.55f : 1.1f;
    for (Frame &frame : frames_) {
        if (frame.boxes.empty()) continue;
        if (std::find(frame.doors.begin(), frame.doors.end(), source) != frame.doors.end()) {
            wreck_frame(frame.doors.front(), charge, normal);
            continue;
        }
        for (int id : frame.boxes) {
            const Box &box = boxes_[id];
            const Vec3 center = box.pose.origin;
            const Vec3 local = to_local(box.pose, charge - center);
            const Vec3 mid = center + box.pose.right * std::clamp(local.x, -box.half.x, box.half.x) +
                box.pose.up * std::clamp(local.y, -box.half.y, box.half.y) +
                box.pose.normal * std::clamp(local.z, -box.half.z, box.half.z);
            if ((mid - charge).length() >= reach) continue;
            if (!lets_light(charge + normal * 0.06f, mid) && !lets_light(charge - normal * 0.06f, mid)) continue;
            wreck_frame(frame.doors.front(), mid, (mid - charge).normalized());
            break;
        }
    }
}

void World::move_box(int id, Vec3 min, Vec3 max) {
    Box &box = boxes_[id];
    box.half = (max - min) * 0.5f;
    box.radius = box.half.length();
    move_solid(id, {(min + max) * 0.5f, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}});
}

void World::move_solid(int id, const Pose &middle) {
    if (sorted_) unlist_box(id);
    boxes_[id].pose = middle;
    if (sorted_) list_box(id);
}

void World::remove_box(int id) {
    if (!boxes_[id].there) return;
    if (sorted_) unlist_box(id);
    boxes_[id].there = false;
    free_boxes_.push_back(id);
}

uint32_t World::fire(const BulletDef &def, Vec3 pos, Vec3 dir, float stray, uint32_t seed, uint32_t owner, int kind, int rewind) {
    const uint32_t first = next_bullet_;
    rewind = std::clamp(rewind, 0, HISTORY);
    muzzle_smoke(def, pos, dir.normalized(), seed ? seed : first);
    if (def.pellets < 2) return send(def, pos, dir, stray, seed, owner, kind, first, rewind);
    if (!seed) seed = first;
    const Vec3 ahead = dir.normalized();
    const Vec3 side = (std::abs(ahead.y) < 0.9f ? Vec3{-ahead.z, 0, ahead.x} : Vec3{0, ahead.z, -ahead.y}).normalized();
    const Vec3 up{side.y * ahead.z - side.z * ahead.y, side.z * ahead.x - side.x * ahead.z, side.x * ahead.y - side.y * ahead.x};
    for (int i = 0; i < def.pellets; i++) {
        // spread evenly around, so no shell is much luckier than another
        const float angle = (i + chance(seed, i, 7)) * 6.2831853f / def.pellets * 3;
        const float off = def.spread / 10 * std::sqrt((i + chance(seed, i, 8)) / def.pellets);
        const Vec3 way = (ahead + (side * std::cos(angle) + up * std::sin(angle)) * off).normalized();
        send(def, pos, way, stray, seed * 16 + i + 1, owner, kind, first, rewind);
        if (def.door > 0) batter_door(pos, way, def.door);
    }
    return first;
}

// A pellet that flies through the hole of the one before it still shakes the lock, so holes don't count here.
void World::batter_door(Vec3 pos, Vec3 way, float share) {
    for (const Door &one : doors_) {
        if (one.angle != 0 || one.target != 0 || !panel(one.panel).solid_count()) continue;
        const float down = way.dot(one.closed.normal);
        if (std::abs(down) < 0.05f) continue;
        const float far = (one.closed.origin - pos).dot(one.closed.normal) / down;
        if (far < 0 || far > tuning::DOOR_FAR) continue;
        const Vec3 at = pos + way * far, on = to_local(one.closed, at - one.closed.origin);
        const PanelGrid &grid = panel(one.panel);
        if (on.x < 0 || on.y < 0 || on.x > box_width(grid) || on.y > box_height(grid)) continue;
        const Contact first = first_contact(pos, at - pos);
        const bool on_board = first.t < 1 && first.panel && bar_of(first.panel) && bar_of(first.panel) == bar_of(one.panel);
        if (first.t < 1 && first.panel != one.panel && !on_board) continue; // something is in between
        hurt_door(one.panel, share * std::clamp((tuning::DOOR_FAR - far) / (tuning::DOOR_FAR - tuning::DOOR_CLOSE_UP), 0.0f, 1.0f), at, way);
        return;
    }
}

uint32_t World::send(const BulletDef &def, Vec3 pos, Vec3 dir, float stray, uint32_t seed, uint32_t owner, int kind, uint32_t shot, int rewind) {
    Bullet b;
    b.shot = shot;
    b.rewind = rewind;
    b.id = next_bullet_++;
    b.seed = seed ? seed : b.id;
    b.owner = owner;
    b.kind = kind;
    b.pos = pos;
    b.vel = dir.normalized() * def.speed;
    b.gun = def;
    if (stray > 0) {
        const Vec3 ahead = dir.normalized();
        const Vec3 side = (std::abs(ahead.y) < 0.9f ? Vec3{-ahead.z, 0, ahead.x} : Vec3{0, ahead.z, -ahead.y}).normalized();
        const Vec3 up{side.y * ahead.z - side.z * ahead.y, side.z * ahead.x - side.x * ahead.z, side.x * ahead.y - side.y * ahead.x};
        const float angle = chance(b.seed, 1, 0) * 6.2831853f;
        // being off by k * distance^2 / 2 means turning by k per meter
        const float most = stray / 50 * std::sqrt(chance(b.seed, 2, 0));
        b.turn = (side * std::cos(angle) + up * std::sin(angle)) * most;
    }
    bullets_.push_back(b);
    Event e;
    e.type = Event::Fired;
    e.bullet = b.id;
    e.pos = pos;
    e.normal = dir.normalized();
    events_.push_back(e);
    return b.id;
}

// A jet out of the barrel that stops a few steps ahead of the shooter and hangs there.
void World::muzzle_smoke(const BulletDef &def, Vec3 pos, Vec3 ahead, uint32_t seed) {
    using namespace tuning;
    if (def.smoke <= 0) return;
    const Vec3 side = (std::abs(ahead.y) < 0.9f ? Vec3{-ahead.z, 0, ahead.x} : Vec3{0, ahead.z, -ahead.y}).normalized();
    const Vec3 up = side.cross(ahead);
    const int count = int(std::ceil(def.smoke));
    for (int i = 0; i < count; i++) {
        const Vec3 way = (ahead + side * (chance(seed, i, 21) * 0.36f - 0.18f) + up * (chance(seed, i, 22) * 0.3f - 0.17f)).normalized();
        const float far = GUN_SMOKE_NEAR + (GUN_SMOKE_FAR - GUN_SMOKE_NEAR) * (i + chance(seed, i, 23)) / count;
        puff(pos + ahead * 0.05f, way * (far * GUN_SMOKE_DRAG), Cloud::Gun, GUN_SMOKE_SIZE + 0.05f * def.smoke + 0.1f * chance(seed, i, 24),
                std::min(1.0f, GUN_SMOKE_THICK * def.smoke / count), GUN_SMOKE_LIFE + 2 * chance(seed, i, 25));
    }
}

std::vector<std::pair<uint32_t, Vec2>> World::in_line_with(uint32_t id) const {
    const Panel &from = panels_[id - 1];
    std::vector<std::pair<uint32_t, Vec2>> found{{id, {}}};
    constexpr float NEAR = 0.02f;
    std::vector<uint8_t> known(panels_.size(), 0);
    known[id - 1] = 1;
    for (size_t i = 0; i < found.size(); i++) {
        const Vec2 low = found[i].second;
        const PanelGrid &grid = panels_[found[i].first - 1].grid;
        const Vec2 high{low.x + box_width(grid), low.y + box_height(grid)};
        for (size_t k = 0; k < panels_.size(); k++) {
            const Panel &other = panels_[k];
            if (known[k] || other.pose.normal.dot(from.pose.normal) < 0.999f || other.pose.up.dot(from.pose.up) < 0.999f) continue;
            const Vec3 at = to_local(from.pose, other.pose.origin - from.pose.origin);
            if (std::abs(at.z) > NEAR || at.x > high.x + NEAR || at.y > high.y + NEAR || at.x + box_width(other.grid) < low.x - NEAR || at.y + box_height(other.grid) < low.y - NEAR) continue;
            known[k] = 1;
            found.push_back({uint32_t(k + 1), {at.x, at.y}});
        }
    }
    found.erase(found.begin());
    return found;
}

std::vector<uint32_t> World::apply(const Change &change) {
    if (change.type == Change::Burst) {
        if (change.panel > panels_.size()) return {};
        explode(change);
        return bursts_.back().walls;
    }
    if (change.panel == 0 || change.panel > panels_.size()) return {};
    PanelGrid &grid = panel(change.panel);
    switch (change.type) {
        case Change::Blasted: return blast(change.panel, change.at, change.heavy ? Blast::Heavy : Blast::Strip, change.seed, change.from_back);
        case Change::Wrecked: wreck(change.panel); break;
        case Change::FrameWrecked: wreck_frame(change.panel, {}, {}); return {};
        case Change::Cleared: clear_out(change.panel); break;
        case Change::Unlocked:
            if (Bar *bar = bar_of(change.panel)) break_lock(*bar, panels_[change.panel - 1].pose.normal * (change.from_back ? 1.0f : -1.0f));
            break;
        case Change::Snapped: {
            const Pose &pose = panels_[change.panel - 1].pose;
            if (is_board(change.panel)) snap(change.panel, pose.origin + pose.right * change.at.x + pose.up * change.at.y, pose.normal * (change.from_back ? 1.0f : -1.0f));
            break;
        }
        case Change::Struck: {
            BulletDef blow{};
            blow.hole = change.hole;
            blow.wall_wear = change.wear;
            blow.through_brick = change.through_brick;
            const int whole = grid.solid_count();
            const Pose &pose = panels_[change.panel - 1].pose;
            grid.hit(change.at, blow, change.from_back, change.seed);
            const float gone = (whole - grid.solid_count()) * grid.piece() * grid.piece();
            const Vec3 at = pose.origin + pose.right * change.at.x + pose.up * change.at.y - pose.normal * (change.from_back ? grid.thickness() : 0);
            if (gone > 0) dust(at, change.from_back ? pose.normal * -1 : pose.normal, grid.material(), gone);
            break;
        }
        case Change::Burst: break;
    }
    return {change.panel};
}

void World::set_body(uint32_t id, std::vector<BodyPart> parts) {
    Body *body = nullptr;
    for (Body &one : bodies_)
        if (one.id == id) body = &one;
    if (!body) body = &bodies_.emplace_back();
    body->id = id;
    BodyPose &pose = body->now;
    pose.parts = std::move(parts);
    pose.middle = {};
    for (const BodyPart &part : pose.parts) pose.middle = pose.middle + (part.a + part.b) * (0.5f / pose.parts.size());
    pose.radius = 0;
    for (const BodyPart &part : pose.parts)
        for (const Vec3 &end : {part.a, part.b}) pose.radius = std::max(pose.radius, (end - pose.middle).length() + part.radius);
}

void World::remove_body(uint32_t id) {
    bodies_.erase(std::remove_if(bodies_.begin(), bodies_.end(), [&](const Body &b) { return b.id == id; }), bodies_.end());
}

const BodyPart *World::first_body(const Bullet &b, Vec3 delta, float &t, uint32_t &body) const {
    const BodyPart *found = nullptr;
    const BodyPose *target = nullptr;
    for (const Body &player : bodies_) {
        if (player.id == b.owner || std::find(b.struck.begin(), b.struck.end(), player.id) != b.struck.end()) continue;
        const BodyPose &one = player.pose(b.rewind);
        if (meet({one.middle, one.middle, one.radius}, b.pos, delta) > 1) continue;
        for (const BodyPart &part : one.parts) {
            const float at = meet(part, b.pos, delta);
            if (at > 1 || at >= t) continue;
            t = at;
            body = player.id;
            target = &one;
            found = &part;
        }
    }
    // A raised forearm can screen the entire chest. Keep the first contact and
    // charge one wound, using the underlying torso only on a clear continuation.
    // Check beyond this substep so the result doesn't depend on segment boundaries.
    if (b.id && found && found->zone == Zone::Arm) {
        const Vec3 at = b.pos + delta * t;
        const Vec3 ahead = delta.normalized() * 0.8f;
        float nearest = 1;
        for (const BodyPart &part : target->parts) {
            if (part.zone != Zone::Chest && part.zone != Zone::Belly) continue;
            const float next = meet(part, at, ahead);
            if (next < nearest && first_contact(at, ahead * next, &b).t > 1) {
                nearest = next;
                found = &part;
            }
        }
    }
    return found;
}

// Where another upright wall touches this one: a part of its face, in meters from its lower-left corner.
bool World::meets(uint32_t id, uint32_t other, Area &where) const {
    constexpr float NEAR = 0.08f; // corners don't always close exactly
    const Panel &wall = panels_[id - 1], &next = panels_[other - 1];
    if (wall.away || next.away || std::abs(wall.pose.normal.y) >= 0.1f || std::abs(next.pose.normal.y) >= 0.1f) return false;
    const Vec3 from = to_local(wall.pose, next.pose.origin - wall.pose.origin);
    const float low = from.y, high = from.y + box_height(next.grid), thick = next.grid.thickness();
    where.low.y = std::max(0.0f, low);
    where.high.y = std::min(box_height(wall.grid), high);
    const Vec3 along = to_local(wall.pose, next.pose.right), out = to_local(wall.pose, next.pose.normal);
    if (std::abs(out.z) > 0.99f) { // side by side in one line, not one in front of the other
        const float front = out.z > 0 ? from.z : from.z + thick, left = std::min(from.x, from.x + along.x * box_width(next.grid));
        const float in_both = std::min(left + box_width(next.grid), box_width(wall.grid)) - std::max(left, 0.0f);
        if (where.high.y < where.low.y - NEAR || (in_both > NEAR && where.high.y - where.low.y > NEAR) || front < 0.03f - wall.grid.thickness() || front - thick > -0.03f) return false;
        for (uint32_t one : {id, other}) {
            const Material m = panels_[one - 1].grid.material();
            if (door(one) || panels_[one - 1].grid.is_frame() || m == Material::Glass || m == Material::Blind) return false;
        }
        if (where.high.y < where.low.y) where.high.y = where.low.y;
    } else if (where.high.y - where.low.y < wall.grid.piece()) {
        return false;
    }
    // Seen from above, the outline of the other one is cut down to what lies within this one.
    const float wide = box_width(next.grid);
    std::vector<Vec2> shape{{from.x, from.z}, {from.x + along.x * wide, from.z + along.z * wide}};
    shape.push_back({shape[1].x - out.x * thick, shape[1].y - out.z * thick});
    shape.push_back({shape[0].x - out.x * thick, shape[0].y - out.z * thick});
    const auto cut = [&shape](auto &&depth) { // keeps what is above 0
        std::vector<Vec2> kept;
        for (size_t i = 0; i < shape.size(); i++) {
            const Vec2 a = shape[i], b = shape[(i + 1) % shape.size()];
            const float in = depth(a), then = depth(b);
            if (in >= 0) kept.push_back(a);
            if ((in >= 0) != (then >= 0)) kept.push_back(a + (b - a) * (in / (in - then)));
        }
        shape = std::move(kept);
    };
    cut([&](Vec2 p) { return p.x + NEAR; });
    cut([&](Vec2 p) { return box_width(wall.grid) + NEAR - p.x; });
    cut([&](Vec2 p) { return p.y + wall.grid.thickness() + NEAR; });
    cut([&](Vec2 p) { return NEAR - p.y; });
    if (shape.empty()) return false;
    where.low.x = where.high.x = shape[0].x;
    for (const Vec2 &p : shape) {
        where.low.x = std::min(where.low.x, p.x);
        where.high.x = std::max(where.high.x, p.x);
    }
    return true;
}

// A surviving wall shields an adjoining wall on its far side.
bool World::exposed_seam(uint32_t id, uint32_t other, Area seam, bool back) const {
    const Panel &wall = panels_[id - 1], &next = panels_[other - 1];
    if (wall.grid.any_torn(seam)) return true;
    if (std::abs(wall.pose.normal.dot(next.pose.normal)) > 0.99f) return false;
    const Vec3 corner = to_local(wall.pose, next.pose.origin - wall.pose.origin);
    const Vec3 along = to_local(wall.pose, next.pose.right) * box_width(next.grid);
    const Vec3 out = to_local(wall.pose, next.pose.normal) * next.grid.thickness();
    const float ends[] = {corner.z, corner.z + along.z, corner.z - out.z, corner.z + along.z - out.z};
    return back ? *std::min_element(ends, ends + 4) <= -wall.grid.thickness() - 0.06f
                : *std::max_element(ends, ends + 4) >= 0.06f;
}

std::vector<uint32_t> World::blast(uint32_t id, Vec2 center, Blast kind, uint32_t seed, bool from_back, bool tell) {
    if (is_board(id)) { // what it is nailed across takes the blast
        const Pose &from = panels_[id - 1].pose;
        const Vec3 at = from.origin + from.right * center.x + from.up * center.y;
        uint32_t nearest = 0;
        float best = 1e9f;
        for (uint32_t leaf : bar_of(id)->doors) {
            const Vec3 on = to_local(pose(leaf), at - pose(leaf).origin);
            const float off = std::abs(on.x - box_width(panel(leaf)) / 2);
            if (off >= best) continue;
            best = off;
            nearest = leaf;
            center = {std::clamp(on.x, 0.001f, box_width(panel(leaf)) - 0.001f), std::clamp(on.y, 0.001f, box_height(panel(leaf)) - 0.001f)};
        }
        id = nearest;
    }
    Change change;
    change.type = Change::Blasted;
    change.from_back = from_back;
    change.heavy = kind == Blast::Heavy;
    change.panel = id;
    change.seed = seed;
    change.at = center;
    if (tell) note(change);

    // The walls that were reached, each with the middle of its opening and how far that goes, in its own measures.
    struct Reached {
        uint32_t id;
        Vec2 middle, reach;
        float through; // meters of wall between the charge and its openings
        Vec2 half;     // of the opening a post beside it tears on; {0, 0} for a post, and where there is none
        int like;      // for a post, whose opening it took, in this list; -1: its own
    };
    std::vector<Reached> reached;
    std::vector<uint8_t> known(panels_.size(), 0);
    const auto area_with = [&](uint32_t wall, const std::vector<std::pair<uint32_t, Vec2>> &beside) {
        Area all{{0, 0}, {box_width(panel(wall)), box_height(panel(wall))}};
        for (const auto &[other, low] : beside) {
            all.low = {std::min(all.low.x, low.x), std::min(all.low.y, low.y)};
            all.high = {std::max(all.high.x, low.x + box_width(panel(other))), std::max(all.high.y, low.y + box_height(panel(other)))};
        }
        return all;
    };
    const auto half_of = [&](uint32_t wall) {
        const Vec2 half = panel(wall).blast_half(kind);
        return half.x > 0 ? half : tuning::CRAWL_HOLE * 0.5f;
    };
    // A post breaks as part of the wall's hole: each of its pieces by where it lies along that wall and how high. Past the
    // wall's end, up to a post's width counts as the end itself, so all its faces meet the hole's edge at the same heights.
    // Returns the middle of the opening as seen on the post.
    const auto tear_on = [&](uint32_t post, const Reached &wall) {
        PanelGrid &next = panel(post);
        const Pose on = pose(post), of = pose(wall.id);
        const float width = box_width(panel(wall.id));
        const Vec3 spot = to_local(on, of.origin + of.right * wall.middle.x + of.up * wall.middle.y - on.origin);
        const Vec2 mark{std::clamp(spot.x, 0.0f, box_width(next)), spot.y};
        next.blast_on(mark, {wall.middle, wall.half, panel(wall.id).blast_rim(), panel(wall.id).piece()}, seed, [&](Vec2 at) {
            const Vec3 l = to_local(of, on.origin + on.right * at.x + on.up * at.y - on.normal * (next.thickness() / 2) - of.origin);
            const float past = l.x - std::clamp(l.x, 0.0f, width);
            return Vec2{l.x - std::clamp(past, -0.25f, 0.25f), l.y};
        });
        return mark;
    };
    // The opening whose edge a post takes over: the struck wall's where it touches that one, else that of the wall before it.
    const auto like = [&](uint32_t post, size_t from) {
        Area where;
        if (!panel(post).is_post()) return -1;
        if (reached[0].half.x > 0 && meets(id, post, where)) return 0;
        return reached[from].half.x > 0 ? int(from) : reached[from].like;
    };
    // The opening goes on over the seam to the walls that stand in line.
    const auto go_on = [&](const size_t start, const std::vector<std::pair<uint32_t, Vec2>> &beside) {
        const Reached from = reached[start];
        for (const auto &[other, low] : beside) {
            PanelGrid &next = panel(other);
            const Vec2 middle = from.middle, reach = from.reach;
            if (known[other - 1] || middle.x + reach.x < low.x || middle.y + reach.y < low.y || middle.x - reach.x > low.x + box_width(next) || middle.y - reach.y > low.y + box_height(next)) continue;
            known[other - 1] = 1;
            const int before = next.solid_count();
            const int taken = like(other, start);
            if (taken >= 0) tear_on(other, reached[taken]);
            else next.blast_beside(middle - low, kind, seed);
            const Vec2 at{std::clamp(middle.x - low.x, 0.0f, box_width(next)), std::clamp(middle.y - low.y, 0.0f, box_height(next))};
            blast_dust(other, at, (before - next.solid_count()) * next.piece() * next.piece());
            if (next.solid_count() < before) release(other, pose(other).normal * -1);
            reached.push_back({other, middle - low, reach, from.through, next.is_post() ? Vec2{} : next.beside_half(kind), taken});
        }
    };

    PanelGrid &grid = panel(id);
    const auto beside = in_line_with(id);
    const Area all = area_with(id, beside);
    const int whole = grid.solid_count();
    known[id - 1] = 1;
    grid.blast(center, kind, seed, all);
    release(id, pose(id).normal * -1);
    blast_dust(id, center, (whole - grid.solid_count()) * grid.piece() * grid.piece());
    const Vec2 half = grid.blast_half(kind), rim{grid.blast_rim(), grid.blast_rim()};
    reached.push_back({id, half.x > 0 ? grid.blast_middle(center, half, all) : center, half_of(id) + rim, 0, grid.is_post() ? Vec2{} : half, -1});
    go_on(0, beside);

    // Any number of walls can come together at a corner or a junction, each at its end or somewhere along it. From every
    // wall that was opened the blast goes on into those that touch it at the opening, and so on around the junction.
    // Slabs stay out of it. The order only depends on the walls' numbers, so it is the same on every computer.
    const Pose source = pose(id);
    const Vec3 charge = source.origin + source.right * center.x + source.up * center.y - source.normal * (from_back ? grid.thickness() : 0.0f);
    for (size_t i = 0; i < reached.size(); i++) {
        const Reached from = reached[i];
        const PanelGrid &open = panel(from.id);
        for (uint32_t other = 1; other <= panels_.size(); other++) {
            Area where;
            if (known[other - 1] || is_board(other) || !meets(from.id, other, where)) continue;
            const Vec2 low = from.middle - from.reach, high = from.middle + from.reach;
            where = {{std::max(where.low.x, low.x), std::max(where.low.y, low.y)}, {std::min(where.high.x, high.x), std::min(where.high.y, high.y)}};
            if (where.low.x > where.high.x || where.low.y > where.high.y) continue;
            if (i == 0 ? !exposed_seam(id, other, where, from_back) : !open.any_torn(where)) continue;
            const Pose face = pose(other);
            const Vec3 touch = pose(from.id).origin + pose(from.id).right * ((where.low.x + where.high.x) / 2);
            const Vec3 off = touch - charge;
            const float through = from.through + (i > 0 ? open.thickness() : grid.thickness());
            if (std::hypot(off.x, off.z) > from.reach.x + through) continue;
            // The opening lies around the spot where they touch, as high as the charge.
            PanelGrid &next = panel(other);
            const auto further = in_line_with(other);
            const Area wide = area_with(other, further);
            const Vec3 on = to_local(face, charge - face.origin);
            Area seam;
            if (!meets(other, from.id, seam)) continue;
            const int taken = like(other, i);
            const Vec2 size = taken >= 0 ? reached[taken].half : half_of(other);
            Vec2 middle{std::clamp(on.x, seam.low.x, seam.high.x), next.blast_middle({on.x, on.y}, size, wide).y};
            known[other - 1] = 1;
            const int before = next.solid_count();
            if (taken >= 0) middle = tear_on(other, reached[taken]);
            else next.blast_beside(middle, kind, seed);
            blast_dust(other, {std::clamp(middle.x, 0.0f, box_width(next)), std::clamp(middle.y, 0.0f, box_height(next))},
                (before - next.solid_count()) * next.piece() * next.piece());
            if (next.solid_count() < before) release(other, face.normal * -1);
            reached.push_back({other, middle, size + Vec2{next.blast_rim(), next.blast_rim()}, through, next.is_post() ? Vec2{} : next.beside_half(kind), taken});
            go_on(reached.size() - 1, further);
        }
    }
    // A charge on a post itself: the posts there open as far as the walls around them did.
    if (grid.is_post())
        for (const Reached &post : reached) {
            if (!panel(post.id).is_post()) continue;
            const int before = panel(post.id).solid_count();
            for (const Reached &wall : reached)
                if (wall.half.x > 0) tear_on(post.id, wall);
            if (panel(post.id).solid_count() < before) release(post.id, pose(post.id).normal * -1);
        }
    // Crumbs at a wall's end lean on the post there. Where it has opened they fall.
    for (const Reached &wall : reached) {
        PanelGrid &end = panel(wall.id);
        if (end.is_post() || door(wall.id) || end.is_frame() || end.material() == Material::Glass || end.material() == Material::Blind) continue;
        for (const Reached &post : reached) {
            Area where;
            if (!panel(post.id).is_post() || !panel(post.id).missing() || !meets(wall.id, post.id, where)) continue;
            const float x = (where.low.x + where.high.x) / 2;
            if (x < 0.25f) end.drop_end(false);
            else if (x > box_width(end) - 0.25f) end.drop_end(true);
        }
    }
    if (!follows_) blast_frames(charge, source.normal, id, kind);
    std::vector<uint32_t> changed;
    for (const Reached &one : reached) changed.push_back(one.id);
    return changed;
}

void World::wreck(uint32_t id) {
    PanelGrid &grid = panel(id);
    const float gone = grid.solid_count() * grid.piece() * grid.piece();
    if (gone == 0) return;
    if (Door *leaf = door(id)) leaf->target = leaf->angle;
    Change change;
    change.type = Change::Wrecked;
    change.panel = id;
    note(change);
    grid.remove_all();
    if (door(id) && !follows_) release(id, pose(id).normal * -1);
    blast_dust(id, {box_width(grid) / 2, box_height(grid) / 2}, gone);
}

bool World::clear_out(uint32_t id) {
    PanelGrid &grid = panel(id);
    const int gone = int((grid.material() == Material::Glass ? grid.remove_all() : grid.remove_inside()).size());
    if (gone == 0) return false;
    Change change;
    change.type = Change::Cleared;
    change.panel = id;
    note(change);
    return true;
}

bool World::strike(uint32_t id, Vec3 pos, Vec3 way, float energy, bool melee) {
    PanelGrid &grid = panel(id);
    float needed = 0;
    switch (grid.material()) {
        case Material::Glass: needed = STRIKE_GLASS; break;
        case Material::Drywall: needed = STRIKE_DRYWALL; break;
        case Material::Wood: needed = STRIKE_WOOD; break;
        default: return false;
    }
    if (follows_ || energy < needed) return false;
    const Pose &pose = panels_[id - 1].pose;
    const Vec3 local = to_local(pose, pos - pose.origin);
    const Vec2 at{std::clamp(local.x, 0.001f, box_width(grid) - 0.001f), std::clamp(local.y, 0.001f, box_height(grid) - 0.001f)};
    const bool from_back = to_local(pose, way).z > 0;
    BulletDef blow{};
    // thin bars snap where a board only gets a hole
    const float base_hole = (grid.is_frame() ? 0.13f : 0.05f) * std::sqrt(energy / needed);
    const float max_hole = grid.material() == Material::Glass ? 0.3f : grid.is_frame() ? 0.2f : 0.14f;
    blow.hole = std::min(base_hole, max_hole) * (melee ? BLOW_HOLE_SCALE : 1.0f);
    const int whole = grid.solid_count();
    Event e;
    e.type = Event::PanelHit;
    e.pos = pos;
    e.normal = from_back ? pose.normal * -1 : pose.normal;
    e.panel = id;
    if (melee && grid.material() == Material::Glass && std::abs(pose.up.y) > 0.9f && !is_door(id)) {
        // Same pane definition as Windows. Replicate the whole clear, including on a glancing hit.
        if (!clear_out(id)) return false;
        e.hit = Hit::Shattered;
    } else {
        const uint32_t seed = id * 31 + uint32_t(whole);
        e.hit = hit_wall(id, at, blow, from_back, seed);
        hit_wall_edges(id, at, pos, way, blow, from_back, seed, energy);
    }
    if (grid.solid_count() == whole) return false;
    dust(pos, e.normal, grid.material(), (whole - grid.solid_count()) * grid.piece() * grid.piece());
    events_.push_back(e);
    check_board(id, pos, way);
    if (door(id) && !grid.solid_count()) release(id, way);
    return true;
}

Hit World::hit_wall(uint32_t id, Vec2 at, const BulletDef &blow, bool back, uint32_t seed) {
    note({Change::Struck, 0, back, blow.through_brick, id, seed, at, blow.hole, blow.wall_wear});
    return panel(id).hit(at, blow, back, seed);
}

bool World::is_wall(uint32_t id) const {
    const Panel &wall = panels_[id - 1];
    const Material m = wall.grid.material();
    return !door(id) && !is_board(id) && !wall.grid.is_frame() &&
        m != Material::Glass && m != Material::Blind && std::abs(wall.pose.normal.y) < 0.1f;
}

const std::vector<World::Seam> &World::impact_seams(uint32_t id) const {
    if (!sorted_) sort_panels();
    auto &seams = impact_seams_[id - 1];
    if (seams_known_[id - 1]) return seams;
    seams_known_[id - 1] = true;
    const Bounds &a = panel_bounds_[id - 1];
    constexpr float NEAR = 0.12f; // conservative world bound for the seam tolerance
    for (uint32_t other = 1; other <= panels_.size(); ++other) {
        const Bounds &b = panel_bounds_[other - 1];
        if (other == id || a.max.x + NEAR < b.min.x || b.max.x + NEAR < a.min.x ||
            a.max.y + NEAR < b.min.y || b.max.y + NEAR < a.min.y ||
            a.max.z + NEAR < b.min.z || b.max.z + NEAR < a.min.z || !is_wall(other)) continue;
        Area here, there;
        if (meets(id, other, here) && meets(other, id, there)) seams.push_back({other, here, there});
    }
    return seams;
}

void World::hit_wall_edges(uint32_t id, Vec2 at, Vec3 pos, Vec3 way, const BulletDef &blow, bool back,
                           uint32_t seed, float energy, float dust_share) {
    if (!is_wall(id)) return;
    // Match the spread of a hit on one grid. Masonry accumulates wear a cell at a time.
    const float reach = std::max(blow.hole * 1.4f, blow.wall_wear > 0 ? panel(id).piece() * 0.6f : 0.0f);
    for (const auto &[other, seam, far_seam] : impact_seams(id)) {
        const Vec2 low{std::max(seam.low.x, at.x - reach), std::max(seam.low.y, at.y - reach)};
        const Vec2 high{std::min(seam.high.x, at.x + reach), std::min(seam.high.y, at.y + reach)};
        if (low.x > high.x || low.y > high.y || !exposed_seam(id, other, {low, high}, back)) continue;
        const Vec2 nearest{std::clamp(at.x, low.x, high.x), std::clamp(at.y, low.y, high.y)};
        const float distance = std::hypot(at.x - nearest.x, at.y - nearest.y);
        if (distance >= reach) continue;
        PanelGrid &grid = panel(other);
        if (energy > 0 && (grid.material() == Material::Drywall ? energy < STRIKE_DRYWALL :
                          grid.material() == Material::Wood ? energy < STRIKE_WOOD : true)) continue;
        const Pose &face = pose(other);
        const Vec3 local = to_local(face, pos - face.origin);
        const Vec2 on{std::clamp(std::clamp(local.x, far_seam.low.x, far_seam.high.x), 0.001f, box_width(grid) - 0.001f),
                      std::clamp(std::clamp(local.y, far_seam.low.y, far_seam.high.y), 0.001f, box_height(grid) - 0.001f)};
        BulletDef edge = blow;
        const float share = 1 - distance / reach;
        edge.hole *= share;
        edge.wall_wear = int(edge.wall_wear * share * 0.5f);
        if (edge.hole < grid.piece() * 0.15f && edge.wall_wear == 0) continue;
        const bool other_back = std::abs(way.dot(face.normal)) > 0.01f ? way.dot(face.normal) > 0 : local.z < -grid.thickness() * 0.5f;
        const int before = grid.solid_count();
        Event e;
        e.type = Event::PanelHit;
        e.panel = other;
        e.normal = face.normal * (other_back ? -1.0f : 1.0f);
        e.pos = face.origin + face.right * on.x + face.up * on.y - face.normal * (other_back ? grid.thickness() : 0);
        e.hit = hit_wall(other, on, edge, other_back, seed + other);
        if (e.hit == Hit::None) continue;
        dust(e.pos, e.normal, grid.material(), (before - grid.solid_count()) * grid.piece() * grid.piece(), dust_share);
        events_.push_back(e);
    }
}

std::vector<Event> World::take_events() { return std::exchange(events_, {}); }

void World::step() {
    for (Door &door : doors_) {
        const float left = door.target - door.angle;
        if (door.held || left == 0) continue;
        const float speed = door.flung ? tuning::DOOR_FLUNG : std::min(tuning::DOOR_SPEED, 0.15f + std::abs(left) * tuning::DOOR_EASE);
        swing(door, std::abs(left) <= speed * TICK ? door.target : door.angle + std::copysign(speed * TICK, left));
        if (door.angle == door.target) door.flung = false;
    }
    size_t kept = 0;
    for (size_t i = 0; i < bullets_.size(); i++) {
        if (fly(bullets_[i])) bullets_[kept++] = bullets_[i];
    }
    bullets_.resize(kept);
    // Only body geometry is buffered. Cover, deaths, inventory and HP stay live.
    for (Body &body : bodies_) {
        body.past[body.cursor] = body.now;
        body.cursor = (body.cursor + 1) % HISTORY;
        body.count = std::min(HISTORY, body.count + 1);
    }
    for (Can &can : cans_) roll(can);
    cans_.erase(std::remove_if(cans_.begin(), cans_.end(), [](const Can &c) { return c.age > tuning::CAN_STAYS; }), cans_.end());
    if (!sorted_) sort_panels(); // not by several workers at once
    smoke_.step(*this, workers_);
    bits_.step(*this, workers_);
}

Touch World::touch(Vec3 from, Vec3 delta) const {
    const Contact hit = first_contact(from, delta);
    Touch touch{hit.t, hit.face};
    touch.within = hit.within;
    if (!hit.within) return touch;
    const bool wall = hit.panel > 0;
    const Pose &at = wall ? panels_[hit.panel - 1].pose : boxes_[hit.box].pose;
    const Vec3 local = to_local(at, from - at.origin);
    const auto shorter = [&](Vec3 way, float deep) {
        if (touch.out.dot(touch.out) > 0 && deep >= touch.deep) return;
        touch.out = way;
        touch.deep = deep;
    };
    if (wall) {
        shorter(at.normal, -local.z);
        shorter(at.normal * -1, local.z + panels_[hit.panel - 1].grid.thickness());
    } else {
        const Vec3 half = boxes_[hit.box].half;
        shorter(at.right * (local.x < 0 ? -1.0f : 1.0f), half.x - std::abs(local.x));
        shorter(at.up * (local.y < 0 ? -1.0f : 1.0f), half.y - std::abs(local.y));
        shorter(at.normal * (local.z < 0 ? -1.0f : 1.0f), half.z - std::abs(local.z));
    }
    return touch;
}

bool World::opens(uint32_t id) const {
    const Material m = panels_[id - 1].grid.material();
    return m == Material::Glass || m == Material::Blind || door(id) || is_board(id);
}

bool World::lets_light(Vec3 a, Vec3 b) const { return first_contact(a, b - a, nullptr, Meets::Opaque).t > 1; }

bool World::sun_reaches(Vec3 low, Vec3 high, Vec3 to_sun, float apart) const {
    constexpr float FAR = 80;
    const float lo[3] = {low.x, low.y, low.z}, hi[3] = {high.x, high.y, high.z}, sun[3] = {to_sun.x, to_sun.y, to_sun.z};
    for (int axis = 0; axis < 3; axis++) {
        if (std::abs(sun[axis]) < 0.01f) continue;
        const int u = (axis + 1) % 3, v = (axis + 2) % 3;
        const int across = int(std::ceil((hi[u] - lo[u]) / apart)), up = int(std::ceil((hi[v] - lo[v]) / apart));
        for (int i = 0; i <= across; i++)
            for (int j = 0; j <= up; j++) {
                float at[3];
                at[axis] = sun[axis] > 0 ? hi[axis] : lo[axis];
                at[u] = across ? lo[u] + (hi[u] - lo[u]) * i / across : lo[u];
                at[v] = up ? lo[v] + (hi[v] - lo[v]) * j / up : lo[v];
                if (first_contact({at[0], at[1], at[2]}, to_sun * FAR, nullptr, Meets::Fixed).t > 1) return true;
            }
    }
    return false;
}

std::vector<uint8_t> World::sun_reaches(const std::vector<Vec3> &corners, Vec3 to_sun, float apart) const {
    if (!sorted_) sort_panels(); // not by several workers at once
    std::vector<uint8_t> reached(corners.size() / 2);
    for_each(workers_, int(reached.size()), [&](int i) { reached[i] = sun_reaches(corners[i * 2], corners[i * 2 + 1], to_sun, apart); });
    return reached;
}

float World::openness(Vec3 a, Vec3 b) const {
    const Vec3 delta = b - a;
    const float length = delta.length();
    if (length < 0.01f) return 1;
    const Contact hit = first_contact(a, delta, nullptr, Meets::Building);
    if (hit.t > 1) return 1;
    if (hit.panel && panels_[hit.panel - 1].grid.material() == Material::Glass && lets_light(a, b)) return tuning::SOUND_PANE;
    const Vec3 way = delta * (1 / length);
    Vec3 side = way.cross({0, 1, 0});
    side = side.dot(side) > 0.01f ? side.normalized() : Vec3{1, 0, 0};
    // Bend the path near the wall. A midpoint alone can miss openings close to either endpoint.
    const Vec3 center = a + delta * hit.t;
    const float limit = length * 0.4f;
    auto past = [&](Vec3 off) { return lets_light(a, center + off) && lets_light(center + off, b); };
    for (float off : {tuning::SOUND_NEAR, tuning::SOUND_WIDE}) {
        const Vec3 by = side * std::min(off, limit);
        if (past(by) || past(by * -1)) return off == tuning::SOUND_NEAR ? tuning::SOUND_BENT : tuning::SOUND_BENT_FAR;
    }
    return past(side.cross(way) * std::min(tuning::SOUND_OVER, limit)) ? tuning::SOUND_BENT_FAR : 0;
}

void World::puff(Vec3 pos, Vec3 vel, Cloud kind, float radius, float strength, float life) {
    Puff p;
    p.pos = pos;
    p.vel = vel;
    p.kind = kind;
    p.full = radius;
    p.strength = strength;
    p.life = life;
    p.seed = next_puff_++;
    smoke_.add(p, *this);
}

// What lingers first, then a quick jet straight out of the hole and a few clouds, as large as what was knocked out (in
// square meters).
void World::dust(Vec3 at, Vec3 normal, Material m, float gone, float share) {
    const uint32_t seed = next_puff_;
    const Vec3 from = at + normal * 0.05f;
    const float thick = share * (m == Material::Glass ? 0.4f : m == Material::Blind ? 0.2f : 1.0f);
    const float heap = std::min(1.0f, smoke_.dust_near(at + normal * 0.3f, 0.9f) / tuning::DUST_HEAP);
    Puff first;
    const auto raise = [&](Vec3 vel, float radius, float strength, float life) {
        Puff p;
        p.pos = from;
        p.vel = vel;
        p.kind = dust_of(m);
        p.full = radius;
        p.strength = strength;
        p.life = life;
        p.seed = next_puff_++;
        const Puff &added = smoke_.add(p, *this, first.seed ? &first : nullptr);
        if (!first.seed) first = added;
    };
    const int lingering = 1 + (gone > 0) + (heap > 0.6f); // the second comes out of the back of a hole
    for (int i = 0; i < lingering; i++) {
        const Vec3 way = normal * (i == 1 && gone > 0 ? -1.6f : 0.7f) + Vec3{chance(seed, i, 7) - 0.5f, chance(seed, i, 8) * 0.8f - 0.2f, chance(seed, i, 9) - 0.5f} * (0.8f + 0.3f * heap);
        raise(way, tuning::SHOT_DUST_SIZE + tuning::HOLE_DUST_SIZE * std::sqrt(std::min(gone, 0.2f)) + tuning::HEAP_DUST_SIZE * heap,
                std::min(1.0f, tuning::SHOT_DUST_THICK + tuning::HOLE_DUST_THICK * std::min(gone, 0.1f) + tuning::HEAP_DUST_THICK * heap) * thick,
                tuning::SHOT_DUST_LIFE + 0.5f * chance(seed, i, 10) + tuning::HEAP_DUST_LIFE * heap);
    }
    const float size = std::min(0.8f, 0.13f + 1.15f * std::sqrt(gone));
    const int count = int((2 + std::min(6, int(gone * 60))) * (1 - 0.7f * heap) + 0.5f); // in thick dust nobody sees them
    raise(normal * 3.6f, 0.13f + 0.3f * std::sqrt(gone), tuning::SHOT_DUST_PUFFS * 1.2f * thick, 0.4f);
    for (int i = 0; i < count; i++) {
        const Vec3 way = (normal * (i % 3 == 2 && gone > 0 ? -1.0f : 1.0f) + Vec3{chance(seed, i, 1) * 1.8f - 0.9f, chance(seed, i, 2) * 1.4f - 0.5f, chance(seed, i, 3) * 1.8f - 0.9f}).normalized();
        raise(way * (0.5f + chance(seed, i, 4)), size * (0.8f + 0.5f * chance(seed, i, 5)), tuning::SHOT_DUST_PUFFS * thick, (0.7f + 0.5f * chance(seed, i, 6)) * (1 + 3 * size));
    }
}

void World::blast_dust(uint32_t id, Vec2 center, float gone) {
    const Pose &pose = panels_[id - 1].pose;
    const PanelGrid &grid = panel(id);
    const Vec3 middle = pose.origin + pose.right * center.x + pose.up * center.y - pose.normal * (grid.thickness() / 2);
    const int count = std::clamp(int((grid.material() == Material::Glass || grid.material() == Material::Blind ? 2 : 17) * gone), 2, 100); // on each side
    const float wide = 0.5f * std::sqrt(gone);
    for (float side : {1.0f, -1.0f}) {
        const Vec3 out = pose.normal * side;
        smoke_.push(middle + out * (grid.thickness() / 2 + 0.05f), tuning::BLAST_REACH, *this);
        const uint32_t seed = next_puff_;
        for (int i = 0; i < count; i++) {
            const Vec3 spread = pose.right * (chance(seed, i, 1) * 2 - 1) + pose.up * (chance(seed, i, 2) * 2 - 1);
            puff(middle + out * (grid.thickness() / 2 + 0.08f) + spread * (wide * 0.6f), out * (0.6f + 3.4f * chance(seed, i, 3)) + spread * 1.6f, dust_of(grid.material()), 0.55f + 0.4f * chance(seed, i, 4), 1.0f, 4.2f + 2.4f * chance(seed, i, 5));
        }
    }
}

// Only the world that leads decides; the others hear of it as a change. Too close to the shooter it is a dud.
void World::burst(const Bullet &b, Vec3 normal, const Contact *wall) {
    if (follows_ || b.travelled < tuning::GRENADE_ARMS) return;
    Change change;
    change.type = Change::Burst;
    change.seed = b.seed;
    change.owner = b.owner;
    change.spot = b.pos;
    change.normal = normal;
    bool from_back = false;
    if (wall) {
        change.panel = wall->panel;
        change.at = wall->at;
        from_back = wall->from_back;
        const PanelGrid &grid = panel(wall->panel);
        // plasterboard and floors get a hole to walk or fall through, not the whole piece
        change.heavy = grid.material() != Material::Drywall && std::abs(pose(wall->panel).normal.y) < 0.5f;
    } else {
        change.panel = wall_near(b.pos + normal * 0.05f, tuning::GRENADE_NEAR, change.at, from_back);
    }
    change.from_back = from_back;
    note(change);
    explode(change);
}

void World::explode(const Change &change) {
    Burst done{change.spot, change.normal, change.panel, change.owner, {}};
    if (change.panel) done.walls = blast(change.panel, change.at, change.heavy ? Blast::Heavy : Blast::Strip, change.seed, change.from_back, false);
    const Vec3 from = change.spot + change.normal * 0.15f;
    smoke_.push(from, tuning::BLAST_REACH, *this);
    for (int i = 0; i < tuning::GRENADE_PUFFS; i++) {
        const Vec3 way = Vec3{chance(change.seed, i, 31) - 0.5f, chance(change.seed, i, 32) * 0.8f - 0.25f, chance(change.seed, i, 33) - 0.5f}.normalized() + change.normal * 0.5f;
        puff(from, way * (3 + 6 * chance(change.seed, i, 34)), Cloud::Gun, 0.7f + 0.3f * chance(change.seed, i, 35), 0.7f, 4 + 3 * chance(change.seed, i, 36));
    }
    bursts_.push_back(std::move(done));
}

// The nearest upright wall, pane or door around something else that was hit.
uint32_t World::wall_near(Vec3 at, float reach, Vec2 &center, bool &from_back) const {
    uint32_t found = 0;
    for (uint32_t id = 1; id <= panels_.size(); id++) {
        const Panel &one = panels_[id - 1];
        if (one.away || is_board(id) || !one.grid.solid_count() || std::abs(one.pose.normal.y) > 0.5f) continue;
        const Vec3 on = to_local(one.pose, at - one.pose.origin);
        const Vec2 near{std::clamp(on.x, 0.001f, box_width(one.grid) - 0.001f), std::clamp(on.y, 0.001f, box_height(one.grid) - 0.001f)};
        const float z = std::clamp(on.z, -one.grid.thickness(), 0.0f);
        const float away = Vec3{on.x - near.x, on.y - near.y, on.z - z}.length();
        if (away >= reach) continue;
        const Vec3 spot = one.pose.origin + one.pose.right * near.x + one.pose.up * near.y + one.pose.normal * z;
        const Contact first = first_contact(at, (spot - at) * 1.05f, nullptr, Meets::Building);
        if (first.t <= 1 && first.panel != id) continue; // something else is in between
        reach = away;
        found = id;
        center = near;
        from_back = on.z < -one.grid.thickness() / 2;
    }
    return found;
}

uint32_t World::throw_can(Vec3 pos, Vec3 vel) {
    Can can;
    can.id = next_can_++;
    can.pos = pos;
    can.vel = vel;
    cans_.push_back(can);
    return can.id;
}

void World::pour_smoke(Vec3 pos) {
    throw_can(pos, {});
    cans_.back().age = tuning::CAN_FUSE;
}

void World::roll(Can &can) {
    can.age += TICK;
    can.vel.y -= 9.8f * TICK;
    float left = TICK;
    for (int i = 0; i < 4 && left > 1e-5f; i++) {
        const Vec3 step = can.vel * left;
        const float length = step.length();
        if (length < 1e-6f) break;
        const Touch hit = touch(can.pos, step * ((length + CAN_RADIUS) / length));
        if (hit.share > 1) {
            can.pos = can.pos + step;
            break;
        }
        const float went = std::max(0.0f, hit.share * (length + CAN_RADIUS) - CAN_RADIUS);
        can.pos = can.pos + step * (went / length);
        left *= 1 - went / length;
        const float into = can.vel.dot(hit.normal);
        if (into >= 0) break;
        const Vec3 along = can.vel - hit.normal * into;
        // it bounces while it is fast and rolls to a stop
        can.vel = along * (into < -0.6f ? 0.72f : 0.95f) + hit.normal * (into < -0.6f ? -into * 0.35f : 0.0f);
        if (can.vel.length() < 0.12f) can.vel = {};
    }
    if (can.age < tuning::CAN_FUSE || can.poured >= tuning::CAN_PUFFS) return;
    can.owed += tuning::CAN_PUFFS * TICK / tuning::CAN_POURS;
    for (; can.owed >= 1 && can.poured < tuning::CAN_PUFFS; can.owed -= 1, can.poured++) {
        auto dice = [&](int k) { return chance(can.id * 131 + can.poured, k, 9); };
        const Vec3 way{dice(1) * 2 - 1, 0.4f + dice(2), dice(3) * 2 - 1};
        puff(can.pos + Vec3{0, 0.06f, 0}, way.normalized() * (1.5f + 2 * dice(4)), Cloud::Smoke, 0.95f + 0.3f * dice(5), 1, 12 + 5 * dice(6));
    }
}

bool World::fly(Bullet &b) {
    b.vel.y -= b.gun.drop * TICK;
    // Air resistance grows with the square of the speed, which makes the speed fall off exponentially with distance.
    const float push = b.gun.drag * b.vel.length() * TICK;
    const float covered = push > 1e-6f ? std::log1p(push) / push : 1; // of the way it would go without slowing down
    // A bullet that strays flies in short straight pieces, so its curve is right within a single step too.
    const bool strays = b.turn.dot(b.turn) > 0;
    const int pieces = strays ? int(std::ceil(b.vel.length() * TICK / tuning::CURVE_PIECE)) : 1;
    for (int i = 0; i < pieces; i++) {
        const float time = TICK * covered / pieces;
        const auto curve = [&] {
            const Vec3 ahead = b.vel.normalized();
            const Vec3 lateral = b.turn - ahead * b.turn.dot(ahead);
            b.vel = b.vel + lateral * (b.vel.dot(b.vel) * time * 0.5f);
        };
        if (strays) curve();
        if (!fly_straight(b, time)) return false;
        if (strays) curve();
    }
    forget_passed(b);
    b.vel = b.vel * (1 / (1 + push));
    b.age += TICK;
    if (b.age < (b.gun.bursts ? tuning::GRENADE_MAX_AGE : tuning::BULLET_MAX_AGE) && b.vel.length() > b.gun.speed * tuning::SPENT) return true;
    Event e;
    e.type = Event::Expired;
    e.bullet = b.id;
    e.pos = b.pos;
    events_.push_back(e);
    return false;
}

bool World::fly_straight(Bullet &b, float time) {
    while (true) {
        const Vec3 delta = b.vel * time;
        const Contact hit = first_contact(b.pos, delta, &b);
        float t = std::min(hit.t, 1.0f);
        uint32_t body = 0;
        float nearest = std::min(hit.t, 1.001f);
        const BodyPart *part = first_body(b, delta, nearest, body);
        if (part) t = nearest;
        smoke_.cut(b.pos, b.pos + delta * t);
        shoot_locks(b.pos, b.pos + delta * t);
        b.pos = b.pos + delta * t;
        b.travelled += delta.length() * t;
        if (part) {
            Event e;
            e.type = Event::BodyHit;
            e.bullet = b.id;
            e.shot = b.shot;
            e.body = body;
            e.owner = b.owner;
            e.gun = b.kind;
            e.zone = part->zone;
            e.far = b.travelled;
            e.damage = damage_at(b.gun, b.travelled) * b.power;
            e.pos = b.pos;
            e.way = b.vel.normalized();
            e.normal = e.way * -1;
            e.ended = !b.gun.through_brick;
            events_.push_back(e);
            if (b.gun.bursts) burst(b, e.normal, nullptr);
            if (e.ended) return false;
            b.struck.push_back(body);
            b.power *= tuning::PASS_BODY;
            b.vel = b.vel * tuning::PASS_BODY;
            time *= 1 - t;
            continue;
        }
        if (hit.t > 1) return true;

        Event e;
        e.bullet = b.id;
        e.pos = b.pos;
        e.normal = hit.normal;
        if (hit.panel == 0) {
            const Box &box = boxes_[hit.box];
            e.type = Event::BoxHit;
            e.box = hit.box;
            e.damage = damage_at(b.gun, b.travelled) * b.power;
            e.way = b.vel.normalized();
            e.box_serial = box.serial;
            // Thin panels cost less than a long or glancing path through the same material.
            const float keep = box.keeps > 0 ? std::pow(box.keeps, std::clamp(hit.thickness / 0.30f, 0.35f, 6.0f)) : 0;
            const float speed = std::sqrt(keep); // kinetic energy follows the square of speed
            e.ended = b.gun.bursts || keep <= 0.07f || b.vel.length() * speed <= b.gun.speed * tuning::SPENT;
            if (!box.thing) dust(b.pos, hit.normal, Material::Concrete, 0, b.gun.pellets > 1 ? tuning::PELLET_DUST : 1);
            events_.push_back(e);
            hurt_frame(hit.box, e.damage, b.pos, e.way);
            if (b.gun.bursts) burst(b, hit.normal, nullptr);
            if (e.ended) return false;
            b.power *= keep;
            b.prop_energy *= keep;
            b.vel = b.vel * speed;
            b.passing_boxes.emplace_back(hit.box, e.box_serial);
            time *= 1 - t;
            continue;
        }
        if (b.gun.bursts && b.travelled >= tuning::GRENADE_ARMS) { // the explosion does the rest
            e.type = Event::Expired;
            events_.push_back(e);
            burst(b, hit.normal, &hit);
            return false;
        }
        e.type = Event::PanelHit;
        PanelGrid &grid = panel(hit.panel);
        const int whole = grid.solid_count();
        e.panel = hit.panel;
        e.cell = hit.cell;
        const uint32_t seed = b.seed * 31 + hit.panel;
        if (!follows_) {
            BulletDef impact = b.gun;
            const Material material = grid.material();
            if (b.gun.pellets > 1 && (material == Material::Drywall || material == Material::Wood) && is_wall(hit.panel)) {
                const float close = std::clamp((tuning::BUCKSHOT_BREACH_END - b.travelled) /
                    (tuning::BUCKSHOT_BREACH_END - tuning::BUCKSHOT_BREACH_FULL), 0.0f, 1.0f);
                impact.hole += (tuning::BUCKSHOT_BREACH_RADIUS - impact.hole) * close;
            }
            if (b.prop_energy < 1) {
                impact.hole *= std::sqrt(b.prop_energy);
                impact.wall_wear = int(impact.wall_wear * b.prop_energy);
            }
            e.hit = hit_wall(hit.panel, hit.at, impact, hit.from_back, seed);
            if (e.hit != Hit::None)
                hit_wall_edges(hit.panel, hit.at, b.pos, b.vel.normalized(), impact, hit.from_back, seed, 0,
                               b.gun.pellets > 1 ? tuning::PELLET_DUST : 1);
        }
        e.ended = b.gun.bursts || grid.stops(b.gun);
        dust(b.pos, hit.normal, grid.material(), (whole - grid.solid_count()) * grid.piece() * grid.piece(), b.gun.pellets > 1 ? tuning::PELLET_DUST : 1);
        events_.push_back(e);
        check_board(hit.panel, b.pos, b.vel.normalized());
        if (!follows_ && door(hit.panel) && !grid.solid_count()) release(hit.panel, b.vel.normalized());
        if (e.ended) return false;
        const bool blind = grid.material() == Material::Blind;
        b.power *= blind ? tuning::PASS_BLIND : tuning::PASS_DAMAGE;
        b.vel = b.vel * (blind ? tuning::PASS_BLIND : tuning::PASS_SPEED);
        auto place = std::find(b.passing.begin(), b.passing.end(), 0u);
        if (place == b.passing.end()) {
            forget_passed(b);
            place = std::find(b.passing.begin(), b.passing.end(), 0u);
        }
        if (place == b.passing.end()) return true; // in more at once than any house has: it goes on in the next step
        *place = hit.panel;
        time *= 1 - t;
    }
}

World::Contact World::first_contact(Vec3 pos, Vec3 delta, const Bullet *by, Meets meets) const {
    if (!sorted_) sort_panels();
    Contact best;
    for (int id : wide_boxes_)
        if (!(meets != Meets::All && boxes_[id].thing)) check_box(id, pos, delta, best, by);
    if (cubes_.empty()) return best;

    // Walk through the cubes of space along the way, nearest first.
    const float p[3] = {pos.x - low_.x, pos.y - low_.y, pos.z - low_.z}, d[3] = {delta.x, delta.y, delta.z};
    const int n[3] = {nx_, ny_, nz_};
    float t0 = 0, t1 = 1;
    for (int axis = 0; axis < 3; axis++)
        if (!clip(p[axis], d[axis], 0, n[axis] * cube_, t0, t1)) return best;
    int cell[3], way[3];
    float next[3], every[3];
    for (int axis = 0; axis < 3; axis++) {
        cell[axis] = std::clamp(int((p[axis] + d[axis] * t0) / cube_), 0, n[axis] - 1);
        way[axis] = d[axis] > 0 ? 1 : -1;
        next[axis] = d[axis] != 0 ? ((cell[axis] + (d[axis] > 0 ? 1 : 0)) * cube_ - p[axis]) / d[axis] : 1e9f;
        every[axis] = d[axis] != 0 ? cube_ / std::abs(d[axis]) : 1e9f;
    }
    while (true) {
        const size_t here = (size_t(cell[2]) * ny_ + cell[1]) * nx_ + cell[0];
        for (int id : box_cubes_[here])
            if (!(meets != Meets::All && boxes_[id].thing)) check_box(id, pos, delta, best, by);
        for (uint32_t id : cubes_[here])
            if (!(by && std::find(by->passing.begin(), by->passing.end(), id) != by->passing.end()) && !(meets == Meets::Opaque && panels_[id - 1].grid.material() == Material::Glass) && !(meets == Meets::Fixed && opens(id))) check_panel(id, pos, delta, best);
        const int axis = next[0] < next[1] ? (next[0] < next[2] ? 0 : 2) : (next[1] < next[2] ? 1 : 2);
        if (next[axis] > t1 || best.t < next[axis]) return best;
        cell[axis] += way[axis];
        if (cell[axis] < 0 || cell[axis] >= n[axis]) return best;
        next[axis] += every[axis];
    }
}

void World::check_box(int id, Vec3 pos, Vec3 delta, Contact &best, const Bullet *by) const {
    const Box &box = boxes_[id];
    if (by && std::find(by->passing_boxes.begin(), by->passing_boxes.end(), std::make_pair(id, box.serial)) != by->passing_boxes.end()) return;
    const Vec3 off = pos - box.pose.origin;
    // most are nowhere near: how close does the way come to the middle?
    const float length = delta.dot(delta), share = length > 0 ? std::clamp(-off.dot(delta) / length, 0.0f, 1.0f) : 0;
    const Vec3 nearest = off + delta * share;
    if (nearest.dot(nearest) > box.radius * box.radius) return;
    const Vec3 lp = to_local(box.pose, off), ld = to_local(box.pose, delta);
    const float p[3] = {lp.x, lp.y, lp.z}, d[3] = {ld.x, ld.y, ld.z}, half[3] = {box.half.x, box.half.y, box.half.z};
    float t0 = 0, t1 = 1e9f;
    int face = -1;
    for (int axis = 0; axis < 3; axis++) {
        const float before = t0;
        if (!clip(p[axis], d[axis], -half[axis], half[axis], t0, t1)) return;
        if (t0 > before) face = axis;
    }
    if (t0 > 1 || t0 >= best.t) return;
    if (!by && face < 0 && box.keeps > 0) return; // debris can emerge from a penetrable prop
    // A bullet can start exactly on the face, or inside a moved prop. Count the
    // contact once and keep tracing from the true entry point.
    best.thickness = std::min(length > 0 ? (t1 - t0) * std::sqrt(length) : 0.0f, box.radius * 2);
    best.t = t0;
    best.panel = 0;
    best.box = id;
    const Vec3 sides[3] = {box.pose.right, box.pose.up, box.pose.normal};
    best.normal = face >= 0 ? sides[face] * (d[face] > 0 ? -1.0f : 1.0f) : delta.normalized() * -1;
    best.face = best.normal;
    best.within = face < 0;
}

void World::list_box(int id) const {
    Box &box = boxes_[id];
    const Vec3 r{std::abs(box.pose.right.x) * box.half.x + std::abs(box.pose.up.x) * box.half.y + std::abs(box.pose.normal.x) * box.half.z,
            std::abs(box.pose.right.y) * box.half.x + std::abs(box.pose.up.y) * box.half.y + std::abs(box.pose.normal.y) * box.half.z,
            std::abs(box.pose.right.z) * box.half.x + std::abs(box.pose.up.z) * box.half.y + std::abs(box.pose.normal.z) * box.half.z};
    const Vec3 a = (box.pose.origin - r - low_) * (1 / cube_), b = (box.pose.origin + r - low_) * (1 / cube_);
    const float low[3] = {a.x, a.y, a.z}, high[3] = {b.x, b.y, b.z};
    const int n[3] = {nx_, ny_, nz_};
    box.wide = cubes_.empty();
    for (int axis = 0; axis < 3 && !box.wide; axis++) {
        box.wide = low[axis] < 0 || high[axis] >= n[axis];
        box.from[axis] = int(low[axis]);
        box.to[axis] = int(high[axis]);
    }
    if (!box.wide) box.wide = (box.to[0] - box.from[0] + 1) * (box.to[1] - box.from[1] + 1) * (box.to[2] - box.from[2] + 1) > 32;
    if (box.wide) {
        wide_boxes_.push_back(id);
        return;
    }
    for (int z = box.from[2]; z <= box.to[2]; z++)
        for (int y = box.from[1]; y <= box.to[1]; y++)
            for (int x = box.from[0]; x <= box.to[0]; x++) box_cubes_[(size_t(z) * ny_ + y) * nx_ + x].push_back(id);
}

void World::unlist_box(int id) const {
    const Box &box = boxes_[id];
    auto strike = [&](std::vector<int> &list) { list.erase(std::remove(list.begin(), list.end(), id), list.end()); };
    if (box.wide) {
        strike(wide_boxes_);
        return;
    }
    for (int z = box.from[2]; z <= box.to[2]; z++)
        for (int y = box.from[1]; y <= box.to[1]; y++)
            for (int x = box.from[0]; x <= box.to[0]; x++) strike(box_cubes_[(size_t(z) * ny_ + y) * nx_ + x]);
}

void World::check_panel(uint32_t id, Vec3 pos, Vec3 delta, Contact &best) const {
    const Panel &panel = panels_[id - 1];
    if (panel.away) return;
    const Vec3 p = to_local(panel.pose, pos - panel.pose.origin), d = to_local(panel.pose, delta);
    float t0 = 0, t1 = 1;
    int axis = -1;
    if (!clip(p.z, d.z, -panel.grid.thickness(), 0, t0, t1)) return;
    if (t0 > 0) axis = 2;
    float before = t0;
    if (!clip(p.x, d.x, -EDGE, box_width(panel.grid) + EDGE, t0, t1)) return;
    if (t0 > before) axis = 0;
    before = t0;
    if (!clip(p.y, d.y, -EDGE, box_height(panel.grid) + EDGE, t0, t1)) return;
    if (t0 > before) axis = 1;
    if (t0 >= best.t) return;
    float t;
    Cell cell;
    if (!first_solid(panel.grid, p, d, t0, t1, t, cell, axis) || t >= best.t) return;
    // kept inside the struck piece, whatever rounding did
    const float size = panel.grid.piece(), hair = size * 0.01f;
    const Vec2 at{std::clamp(p.x + d.x * t, cell.c * size + hair, (cell.c + 1) * size - hair), std::clamp(p.y + d.y * t, cell.r * size + hair, (cell.r + 1) * size - hair)};
    best = {t, id, -1, cell, at, d.z > 0, d.z > 0 ? panel.pose.normal * -1 : panel.pose.normal};
    best.within = axis < 0;
    best.face = axis == 0 ? panel.pose.right * (d.x > 0 ? -1.0f : 1.0f) : axis == 1 ? panel.pose.up * (d.y > 0 ? -1.0f : 1.0f) : best.normal;
}

void World::forget_passed(Bullet &b) const {
    b.passing_boxes.erase(std::remove_if(b.passing_boxes.begin(), b.passing_boxes.end(), [&](const auto &passed) {
        const Box &box = boxes_[passed.first];
        if (!box.there || box.serial != passed.second) return true;
        const Vec3 p = to_local(box.pose, b.pos - box.pose.origin);
        return std::abs(p.x) > box.half.x + EDGE || std::abs(p.y) > box.half.y + EDGE || std::abs(p.z) > box.half.z + EDGE;
    }), b.passing_boxes.end());
    for (uint32_t &one : b.passing)
        if (one && !inside_panel(one, b.pos)) one = 0;
}

bool World::inside_panel(uint32_t id, Vec3 pos) const {
    const Panel &panel = panels_[id - 1];
    const Vec3 p = to_local(panel.pose, pos - panel.pose.origin);
    return p.z <= 0 && p.z >= -panel.grid.thickness() && p.x >= -EDGE && p.x <= box_width(panel.grid) + EDGE &&
            p.y >= -EDGE && p.y <= box_height(panel.grid) + EDGE;
}

void World::sort_panels() const {
    sorted_ = true;
    cubes_.clear();
    box_cubes_.clear();
    wide_boxes_.clear();
    auto list_boxes = [&] {
        for (int i = 0; i < int(boxes_.size()); i++)
            if (boxes_[i].there) list_box(i);
    };
    if (panels_.empty()) return list_boxes();

    panel_bounds_.clear();
    panel_bounds_.reserve(panels_.size());
    impact_seams_.assign(panels_.size(), {});
    seams_known_.assign(panels_.size(), 0);
    auto &bounds = panel_bounds_;
    Bounds all{{1e9f, 1e9f, 1e9f}, {-1e9f, -1e9f, -1e9f}};
    auto grow = [](Bounds &box, Vec3 v) {
        box.min = {std::min(box.min.x, v.x), std::min(box.min.y, v.y), std::min(box.min.z, v.z)};
        box.max = {std::max(box.max.x, v.x), std::max(box.max.y, v.y), std::max(box.max.z, v.z)};
    };
    for (const Panel &panel : panels_) {
        Bounds box{{1e9f, 1e9f, 1e9f}, {-1e9f, -1e9f, -1e9f}};
        for (int i = 0; i < 8; i++) {
            const float x = i & 1 ? box_width(panel.grid) + EDGE : -EDGE, y = i & 2 ? box_height(panel.grid) + EDGE : -EDGE;
            const float z = i & 4 ? EDGE : -panel.grid.thickness() - EDGE;
            grow(box, panel.pose.origin + panel.pose.right * x + panel.pose.up * y + panel.pose.normal * z);
        }
        // a door is listed everywhere it can swing to
        if (const Door *hung = door(uint32_t(bounds.size() + 1))) {
            const float width = box_width(panel.grid), reach = width + panel.grid.thickness();
            const Vec3 post = hung->closed.origin + hung->closed.right * (hung->right_hinge ? width : 0);
            for (float side : {-reach, reach}) grow(box, post + hung->closed.right * side + hung->closed.normal * side);
            for (float side : {-reach, reach}) grow(box, post + hung->closed.right * side - hung->closed.normal * side);
        }
        grow(all, box.min);
        grow(all, box.max);
        bounds.push_back(box);
    }
    // Keep furniture near exterior walls in the spatial index. Otherwise every
    // segment of a fast bullet scans every box just outside the wall bounds.
    if (!boxes_.empty()) {
        const Vec3 margin{5, 1, 5};
        all.min = all.min - margin;
        all.max = all.max + margin;
    }
    low_ = all.min;
    const Vec3 size = all.max - all.min;
    for (cube_ = 2;; cube_ *= 2) {
        nx_ = int(size.x / cube_) + 1;
        ny_ = int(size.y / cube_) + 1;
        nz_ = int(size.z / cube_) + 1;
        if (double(nx_) * ny_ * nz_ <= 1e6) break;
    }
    cubes_.resize(size_t(nx_) * ny_ * nz_);
    for (size_t i = 0; i < bounds.size(); i++) {
        const Vec3 a = (bounds[i].min - low_) * (1 / cube_), b = (bounds[i].max - low_) * (1 / cube_);
        for (int z = int(a.z); z <= std::min(int(b.z), nz_ - 1); z++)
            for (int y = int(a.y); y <= std::min(int(b.y), ny_ - 1); y++)
                for (int x = int(a.x); x <= std::min(int(b.x), nx_ - 1); x++)
                    cubes_[(size_t(z) * ny_ + y) * nx_ + x].push_back(uint32_t(i + 1));
    }
    box_cubes_.resize(cubes_.size());
    list_boxes();
}

} // namespace core
