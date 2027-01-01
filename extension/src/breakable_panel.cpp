#include "breakable_panel.h"

#include "convert.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

static constexpr uint32_t BLIND_LAYER = 1 << 7; // rays see it, but people and things brush it aside; Windows.LAYER in windows.gd

BreakablePanel::BreakablePanel() {
    panel_mesh.instantiate();
    set_notify_transform(true);
}

BreakablePanel::~BreakablePanel() {
    PhysicsServer3D *physics = PhysicsServer3D::get_singleton();
    if (!physics) return;
    if (body.is_valid()) physics->free_rid(body);
    for (const RID &shape : shapes) physics->free_rid(shape);
}

core::PanelGrid BreakablePanel::new_grid() const {
    core::PanelGrid grid(core::Material(CLAMP(material, 0, 5)), columns, rows, thickness);
    for (int i = 0; i + 3 < gaps.size(); i += 4) grid.leave_out({gaps[i], gaps[i + 1], gaps[i + 2], gaps[i + 3]});
    if (!coats.empty()) grid.stand_as_post();
    return grid;
}

void BreakablePanel::redraw_if_ready() {
    if (is_inside_tree()) show_grid(new_grid());
}

void BreakablePanel::set_panel_material(int v) { material = v; redraw_if_ready(); }
void BreakablePanel::set_columns(int v) { columns = MAX(v, 1); redraw_if_ready(); }
void BreakablePanel::set_rows(int v) { rows = MAX(v, 1); redraw_if_ready(); }
void BreakablePanel::set_thickness(float v) { thickness = MAX(v, 0.005f); redraw_if_ready(); }
void BreakablePanel::set_face_material(const Ref<Material> &v) { face = v; redraw_if_ready(); }
void BreakablePanel::set_edge_material(const Ref<Material> &v) { edge = v; redraw_if_ready(); }
void BreakablePanel::set_texture_offset(const Vector2 &v) { texture_offset = v; redraw_if_ready(); }

void BreakablePanel::set_gaps(const PackedInt32Array &v) { gaps = v; redraw_if_ready(); }

Vector3 BreakablePanel::hole_center() const { return get_global_transform().xform(open_center); }

static void add_surface(const Ref<ArrayMesh> &mesh, const core::MeshPart &part, const Ref<Material> &material, bool opened_edge = false) {
    if (part.pos.empty()) return;
    PackedVector3Array pos, normal;
    PackedVector2Array uv, uv2;
    PackedFloat32Array tangent;
    PackedInt32Array index;
    PackedColorArray wear;
    const int n = int(part.pos.size());
    pos.resize(n);
    normal.resize(n);
    uv.resize(n);
    uv2.resize(n);
    tangent.resize(n * 4);
    index.resize(int(part.index.size()));
    wear.resize(n);
    Color *worn = wear.ptrw();
    Vector3 *p = pos.ptrw(), *nn = normal.ptrw();
    Vector2 *t = uv.ptrw(), *t2 = uv2.ptrw();
    float *tan = tangent.ptrw();
    for (int i = 0; i < n; i++) {
        p[i] = to_godot(part.pos[i]);
        nn[i] = to_godot(part.normal[i]);
        t[i] = to_godot(part.uv[i]);
        t2[i] = to_godot(part.uv2[i]);
        tan[i * 4] = part.tangent[i].x;
        tan[i * 4 + 1] = part.tangent[i].y;
        tan[i * 4 + 2] = part.tangent[i].z;
        tan[i * 4 + 3] = 1;
        worn[i] = Color(part.wear[i].clean, part.wear[i].bare, opened_edge ? 1.0f : 0.0f);
    }
    std::copy(part.index.begin(), part.index.end(), index.ptrw());

    Array arrays;
    arrays.resize(Mesh::ARRAY_MAX);
    arrays[Mesh::ARRAY_VERTEX] = pos;
    arrays[Mesh::ARRAY_NORMAL] = normal;
    arrays[Mesh::ARRAY_TANGENT] = tangent;
    arrays[Mesh::ARRAY_TEX_UV] = uv;
    arrays[Mesh::ARRAY_TEX_UV2] = uv2;
    arrays[Mesh::ARRAY_COLOR] = wear;
    arrays[Mesh::ARRAY_INDEX] = index;
    mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, arrays);
    mesh->surface_set_material(mesh->get_surface_count() - 1, material);
}

void BreakablePanel::show_grid(const core::PanelGrid &grid) {
    redraw(grid);
    open_up(grid);
}

void BreakablePanel::dress(const Array &skins) {
    coats.clear();
    coat_parts.clear();
    for (int i = 0; i < skins.size(); i++) {
        MeshInstance3D *node = Object::cast_to<MeshInstance3D>(skins[i]);
        ERR_CONTINUE(!node || node->get_parent() != this || node->get_mesh().is_null() || node->get_mesh()->get_surface_count() != 1);
        Coat coat{ObjectID(node->get_instance_id()), node->get_mesh(), {}, node->get_transform()};
        coat.worn.instantiate();
        const Array arrays = coat.whole->surface_get_arrays(0);
        const PackedVector3Array pos = arrays[Mesh::ARRAY_VERTEX], normal = arrays[Mesh::ARRAY_NORMAL];
        const PackedFloat32Array tangent = arrays[Mesh::ARRAY_TANGENT];
        const PackedVector2Array uv = arrays[Mesh::ARRAY_TEX_UV], uv2 = arrays[Mesh::ARRAY_TEX_UV2];
        const PackedInt32Array index = arrays[Mesh::ARRAY_INDEX];
        ERR_CONTINUE(normal.size() != pos.size() || uv.size() != pos.size() || tangent.size() != pos.size() * 4);
        core::MeshPart part;
        for (int k = 0; k < pos.size(); k++) {
            part.pos.push_back(to_core(coat.into_panel.xform(pos[k])));
            part.normal.push_back(to_core(coat.into_panel.basis.xform(normal[k])));
            part.tangent.push_back(to_core(coat.into_panel.basis.xform(Vector3(tangent[k * 4], tangent[k * 4 + 1], tangent[k * 4 + 2]))));
            part.uv.push_back({float(uv[k].x), float(uv[k].y)});
            part.uv2.push_back(k < uv2.size() ? core::Vec2{float(uv2[k].x), float(uv2[k].y)} : core::Vec2{});
        }
        for (int k = 0; k < (index.is_empty() ? pos.size() : index.size()); k++) part.index.push_back(index.is_empty() ? k : index[k]);
        coats.push_back(coat);
        coat_parts.push_back(std::move(part));
    }
    redraw_if_ready();
}

void BreakablePanel::redraw_post(const core::PanelGrid &grid) {
    const bool damaged = core::is_damaged(grid);
    core::PostMesh built;
    if (damaged) built = core::build_post(grid, coat_parts);
    panel_mesh->clear_surfaces();
    add_surface(panel_mesh, built.edge, edge, true);
    if (get_mesh() != panel_mesh) set_mesh(panel_mesh);
    for (size_t i = 0; i < coats.size(); i++) {
        const Coat &coat = coats[i];
        MeshInstance3D *node = Object::cast_to<MeshInstance3D>(ObjectDB::get_instance(coat.node));
        if (!node) continue;
        if (damaged) {
            const Transform3D back = coat.into_panel.affine_inverse();
            core::MeshPart &part = built.coats[i];
            for (core::Vec3 &p : part.pos) p = to_core(back.xform(to_godot(p)));
            for (std::vector<core::Vec3> *ways : {&part.normal, &part.tangent})
                for (core::Vec3 &way : *ways) way = to_core(back.basis.xform(to_godot(way)));
            coat.worn->clear_surfaces();
            add_surface(coat.worn, part, Ref<Material>());
        }
        const Ref<Mesh> shown = damaged ? Ref<Mesh>(coat.worn) : coat.whole;
        if (node->get_mesh() != shown) node->set_mesh(shown);
    }
}

void BreakablePanel::redraw(const core::PanelGrid &grid) {
    if (!coats.empty()) {
        redraw_post(grid);
        return;
    }
    core::PanelMesh built = core::build_mesh(grid, {float(texture_offset.x), float(texture_offset.y)});
    if (drawn > 0) { // the slats lie on top of each other, which makes a thicker bundle
        const float top = grid.rows() * grid.piece(), flat = 1 - 0.92f * drawn, thick = 1 + 3 * drawn;
        for (core::MeshPart *part : {&built.skin, &built.edge})
            for (core::Vec3 &p : part->pos) p = {p.x, top - (top - p.y) * flat, (p.z + grid.thickness() / 2) * thick - grid.thickness() / 2};
    }
    // Changing the same mesh object keeps the baked light Godot has attached to this node.
    panel_mesh->clear_surfaces();
    add_surface(panel_mesh, built.skin, face);
    const bool torn = grid.missing() > 0;
    add_surface(panel_mesh, built.edge, edge, torn);
    if (!Engine::get_singleton()->is_editor_hint()) set_instance_shader_parameter("panel_edges", torn);
    const core::Cell size = core::lightmap_size(grid);
    panel_mesh->set_lightmap_size_hint(Vector2i(size.c, size.r));
    if (get_mesh() != panel_mesh) set_mesh(panel_mesh);
}

void BreakablePanel::open_up(const core::PanelGrid &grid) {
    const float piece = grid.piece();
    const int open = grid.missing();
    const core::Vec2 middle = core::largest_opening(grid);
    open_area = open * piece * piece;
    open_center = open ? Vector3(middle.x * piece, middle.y * piece, -grid.thickness() * 0.5f) : Vector3();

    if (!Engine::get_singleton()->is_editor_hint()) update_collision(grid, is_away() ? std::vector<core::Rect>() : core::solid_rects(grid));
}

void BreakablePanel::update_collision(const core::PanelGrid &grid, const std::vector<core::Rect> &rects) {
    PhysicsServer3D *physics = PhysicsServer3D::get_singleton();
    if (!body.is_valid()) {
        body = physics->body_create();
        physics->body_set_mode(body, PhysicsServer3D::BODY_MODE_STATIC);
        if (core::Material(material) == core::Material::Blind) physics->body_set_collision_layer(body, BLIND_LAYER);
        physics->body_attach_object_instance_id(body, get_instance_id());
        physics->body_set_state(body, PhysicsServer3D::BODY_STATE_TRANSFORM, get_global_transform());
    }
    // Out of the world while its shapes change: otherwise the engine rebuilds the whole body for every single one.
    physics->body_set_space(body, RID());
    physics->body_clear_shapes(body);
    while (shapes.size() > rects.size()) {
        physics->free_rid(shapes.back());
        shapes.pop_back();
    }
    while (shapes.size() < rects.size()) shapes.push_back(physics->box_shape_create());
    const float piece = grid.piece(), depth = grid.thickness();
    for (size_t i = 0; i < rects.size(); i++) {
        const core::Rect &r = rects[i];
        const Vector3 half(r.w * piece * 0.5f, r.h * piece * 0.5f, depth * 0.5f);
        physics->shape_set_data(shapes[i], half);
        physics->body_add_shape(body, shapes[i], Transform3D(Basis(), Vector3(r.c * piece + half.x, r.r * piece + half.y, -half.z)));
    }
    physics->body_set_space(body, get_world_3d()->get_space());
}

void BreakablePanel::_notification(int what) {
    switch (what) {
        case NOTIFICATION_ENTER_TREE: show_grid(new_grid()); break;
        case NOTIFICATION_EXIT_TREE:
            if (body.is_valid()) {
                PhysicsServer3D::get_singleton()->free_rid(body);
                body = RID();
            }
            break;
        case NOTIFICATION_TRANSFORM_CHANGED:
            if (body.is_valid()) PhysicsServer3D::get_singleton()->body_set_state(body, PhysicsServer3D::BODY_STATE_TRANSFORM, get_global_transform());
            break;
        default: break;
    }
}

// The mesh is always rebuilt from the panel's size, so scenes don't store it.
void BreakablePanel::_validate_property(PropertyInfo &property) const {
    if (property.name == StringName("mesh")) property.usage = PROPERTY_USAGE_NONE;
}

void BreakablePanel::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_panel_material", "value"), &BreakablePanel::set_panel_material);
    ClassDB::bind_method(D_METHOD("get_panel_material"), &BreakablePanel::get_panel_material);
    ClassDB::bind_method(D_METHOD("set_columns", "value"), &BreakablePanel::set_columns);
    ClassDB::bind_method(D_METHOD("get_columns"), &BreakablePanel::get_columns);
    ClassDB::bind_method(D_METHOD("set_rows", "value"), &BreakablePanel::set_rows);
    ClassDB::bind_method(D_METHOD("get_rows"), &BreakablePanel::get_rows);
    ClassDB::bind_method(D_METHOD("set_thickness", "value"), &BreakablePanel::set_thickness);
    ClassDB::bind_method(D_METHOD("get_thickness"), &BreakablePanel::get_thickness);
    ClassDB::bind_method(D_METHOD("set_face_material", "value"), &BreakablePanel::set_face_material);
    ClassDB::bind_method(D_METHOD("get_face_material"), &BreakablePanel::get_face_material);
    ClassDB::bind_method(D_METHOD("set_edge_material", "value"), &BreakablePanel::set_edge_material);
    ClassDB::bind_method(D_METHOD("get_edge_material"), &BreakablePanel::get_edge_material);
    ClassDB::bind_method(D_METHOD("set_light_behind", "value"), &BreakablePanel::set_light_behind);
    ClassDB::bind_method(D_METHOD("get_light_behind"), &BreakablePanel::get_light_behind);
    ClassDB::bind_method(D_METHOD("set_texture_offset", "value"), &BreakablePanel::set_texture_offset);
    ClassDB::bind_method(D_METHOD("get_texture_offset"), &BreakablePanel::get_texture_offset);
    ClassDB::bind_method(D_METHOD("set_gaps", "value"), &BreakablePanel::set_gaps);
    ClassDB::bind_method(D_METHOD("get_gaps"), &BreakablePanel::get_gaps);
    ClassDB::bind_method(D_METHOD("set_hinge", "value"), &BreakablePanel::set_hinge);
    ClassDB::bind_method(D_METHOD("get_hinge"), &BreakablePanel::get_hinge);
    ClassDB::bind_method(D_METHOD("set_start_angle", "value"), &BreakablePanel::set_start_angle);
    ClassDB::bind_method(D_METHOD("get_start_angle"), &BreakablePanel::get_start_angle);
    ClassDB::bind_method(D_METHOD("dress", "skins"), &BreakablePanel::dress);
    ClassDB::bind_method(D_METHOD("get_drawn"), &BreakablePanel::get_drawn);
    ClassDB::bind_method(D_METHOD("is_away"), &BreakablePanel::is_away);
    ClassDB::bind_method(D_METHOD("hole_area"), &BreakablePanel::hole_area);
    ClassDB::bind_method(D_METHOD("hole_center"), &BreakablePanel::hole_center);

    ADD_PROPERTY(PropertyInfo(Variant::INT, "panel_material", PROPERTY_HINT_ENUM, "Glass,Wood,Drywall,Brick,Concrete,Blind"), "set_panel_material", "get_panel_material");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "columns", PROPERTY_HINT_RANGE, "1,96"), "set_columns", "get_columns");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "rows", PROPERTY_HINT_RANGE, "1,96"), "set_rows", "get_rows");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "thickness", PROPERTY_HINT_RANGE, "0.005,1,0.005,suffix:m"), "set_thickness", "get_thickness");
    ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "face", PROPERTY_HINT_RESOURCE_TYPE, "Material"), "set_face_material", "get_face_material");
    ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "edge", PROPERTY_HINT_RESOURCE_TYPE, "Material"), "set_edge_material", "get_edge_material");
    ADD_PROPERTY(PropertyInfo(Variant::VECTOR2, "texture_offset", PROPERTY_HINT_NONE, "suffix:m"), "set_texture_offset", "get_texture_offset");
    ADD_PROPERTY(PropertyInfo(Variant::PACKED_INT32_ARRAY, "gaps"), "set_gaps", "get_gaps");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "hinge", PROPERTY_HINT_ENUM, "None,Left,Right"), "set_hinge", "get_hinge");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "start_angle", PROPERTY_HINT_RANGE, "-100,100,1,degrees"), "set_start_angle", "get_start_angle");
    ADD_PROPERTY(PropertyInfo(Variant::COLOR, "light_behind"), "set_light_behind", "get_light_behind");
}
