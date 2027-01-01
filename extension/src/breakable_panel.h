#pragma once
#include "core/panel_mesh.h"

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/material.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>

#include <vector>

// A wall, floor or ceiling that can be shot apart. Place it in the editor; a GameWorld above it runs the rules.
// Its front face lies at local z = 0 and looks along +z. The lower-left corner is the origin.
class BreakablePanel : public godot::MeshInstance3D {
    GDCLASS(BreakablePanel, godot::MeshInstance3D)

public:
    BreakablePanel();
    ~BreakablePanel();

    void set_panel_material(int v);
    int get_panel_material() const { return material; }
    void set_columns(int v);
    int get_columns() const { return columns; }
    void set_rows(int v);
    int get_rows() const { return rows; }
    void set_thickness(float v);
    float get_thickness() const { return thickness; }
    void set_face_material(const godot::Ref<godot::Material> &v);
    godot::Ref<godot::Material> get_face_material() const { return face; }
    void set_edge_material(const godot::Ref<godot::Material> &v);
    godot::Ref<godot::Material> get_edge_material() const { return edge; }
    void set_light_behind(const godot::Color &v) { light_behind = v; }
    godot::Color get_light_behind() const { return light_behind; }
    void set_texture_offset(const godot::Vector2 &v);
    godot::Vector2 get_texture_offset() const { return texture_offset; }
    void set_gaps(const godot::PackedInt32Array &v);
    godot::PackedInt32Array get_gaps() const { return gaps; }
    void set_hinge(int v) { hinge = v; }
    int get_hinge() const { return hinge; }
    void set_start_angle(float v) { start_angle = v; }
    float get_start_angle() const { return start_angle; }

    // A blind: 0 hangs down, 1 is a bundle at its top. Set by GameWorld::draw_up().
    void set_drawn(float v) { drawn = v; }
    float get_drawn() const { return drawn; }
    bool is_away() const { return drawn > 0.3f; } // from here on nothing meets it

    float hole_area() const { return open_area; } // square meters
    godot::Vector3 hole_center() const;           // of the largest hole, in the world, halfway through the wall

    // Makes it a corner post: the panel is only the box around it, and these meshes, children of it, are what it looks like.
    // They stay as they are, with their baked light, until something happens to the post, and come back with its repair.
    void dress(const godot::Array &skins);

    core::PanelGrid new_grid() const;
    void show_grid(const core::PanelGrid &grid); // redraws, and collision changes too
    void redraw(const core::PanelGrid &grid);    // only how it looks
    void open_up(const core::PanelGrid &grid);   // only what is solid

protected:
    static void _bind_methods();
    void _notification(int what);
    void _validate_property(godot::PropertyInfo &property) const;

private:
    struct Coat {
        godot::ObjectID node;
        godot::Ref<godot::Mesh> whole;
        godot::Ref<godot::ArrayMesh> worn;
        godot::Transform3D into_panel;
    };

    void redraw_if_ready();
    void redraw_post(const core::PanelGrid &grid);
    void update_collision(const core::PanelGrid &grid, const std::vector<core::Rect> &rects);

    int hinge = 0;         // 1 or 2 makes it a door that hangs on its left or right edge, seen from the front
    float start_angle = 0; // degrees it stands open at first; above 0 towards its front
    int material = 2; // drywall
    int columns = 16, rows = 16;
    float thickness = 0.12f;
    float drawn = 0;
    godot::Ref<godot::Material> face, edge;
    godot::Color light_behind = godot::Color(0, 0, 0);
    godot::Vector2 texture_offset;
    godot::PackedInt32Array gaps; // blocks of pieces that were never there: column, row, width and height of each

    godot::Ref<godot::ArrayMesh> panel_mesh;
    std::vector<Coat> coats;
    std::vector<core::MeshPart> coat_parts; // the whole ones, seen from the panel
    godot::RID body;
    std::vector<godot::RID> shapes;
    float open_area = 0;
    godot::Vector3 open_center;
};
