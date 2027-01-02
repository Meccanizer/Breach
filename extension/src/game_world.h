#pragma once
#include "breakable_panel.h"
#include "core/world.h"

#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/node3d.hpp>

#include <set>
#include <unordered_map>

// Runs the core: owns the walls and bullets of everything below it and announces what happens.
class GameWorld : public godot::Node3D {
    GDCLASS(GameWorld, godot::Node3D)

public:
    // gun: 0 pistol (M1911), 1 SMG (UZI), 2 rifle (AKM), 3 carbine (M4A1), 4 sniper, 5 shotgun, 6 Glock, 7 Deagle, 8 MP5,
    // 9 DMR (SVD), 10 LMG (M249), 11 grenade launcher (M79), 12 RPK, 13 Bizon, 14 G36C
    // stray: meters off course after 10 m, at most. The same seed flies the same way on every computer.
    // owner: number of the person who fires; their own bullets never strike them.
    int fire(int gun, const godot::Vector3 &pos, const godot::Vector3 &dir, float stray, int64_t seed, int64_t owner, int rewind);
    // People. parts: eight numbers each: from, to, radius, zone (0 head, 1 chest, 2 belly, 3 arm, 4 leg).
    void set_body(int64_t id, const godot::PackedFloat32Array &parts);
    void remove_body(int64_t id);
    // Playing together, see core/world.h: the host leads, everybody else follows.
    void lead() { world.lead(); }
    void follow() { world.follow(); }
    godot::PackedByteArray take_changes();
    void apply_changes(const godot::PackedByteArray &bytes);
    int panel_number(BreakablePanel *panel) const { return int(id_of(panel)); } // the same on every computer; 0 for none
    BreakablePanel *panel_by_number(int number) const { return panel_for(uint32_t(number)); }
    void blast(BreakablePanel *panel, const godot::Vector3 &world_pos, bool heavy);
    // While `exploded` tells of a grenade: who fired it, 0 for nobody. -1 when it was a charge.
    int64_t grenade_owner() const { return burst_by; }
    void use_door(BreakablePanel *door, const godot::Vector3 &user); // swings it open, away from the user, or shut
    void set_door(BreakablePanel *door, float angle, float target);  // in degrees: where it is and where it is going
    float door_target(BreakablePanel *door) const;
    // Keeps these doors shut with a padlock around this place, with boards, or with both, until all of that is gone.
    void bar_doors(const godot::Array &doors, const godot::Array &boards, bool locked, const godot::Vector3 &lock);
    bool is_barred(BreakablePanel *door) const;
    bool is_locked(BreakablePanel *door) const;
    void hold_door(BreakablePanel *door, bool held);                 // while held it doesn't move
    float door_angle(BreakablePanel *door) const;                    // degrees; above 0 towards its front
    int door_turns(BreakablePanel *door) const;                      // -1, 0 or 1: which way it is moving, 1 towards its front
    void frame_doors(const godot::Array &doors, const godot::PackedInt32Array &boxes);
    int add_box(const godot::AABB &box);
    void move_box(int id, const godot::AABB &box);
    // The same at any angle, for things. keeps: the share of its damage a bullet has left after going through, 0 stops it.
    int add_solid(const godot::Transform3D &middle, const godot::Vector3 &size, float keeps);
    void move_solid(int id, const godot::Transform3D &middle);
    void remove_box(int id);
    void set_speed_scale(float v) { speed_scale = v > 0.01f ? v : 0.01f; }
    float get_speed_scale() const { return speed_scale; }
    float bullet_speed(int gun) const; // m/s at the muzzle
    // Something thrown lands on a wall, with this energy in joules. True if it broke something.
    bool hurt_door(BreakablePanel *door, float share, const godot::Vector3 &pos, const godot::Vector3 &way);
    void fling_door(BreakablePanel *door);
    godot::Dictionary blow(const godot::Vector3 &eye, const godot::Vector3 &way, bool butt, int owner, bool hit_people);
    bool strike(BreakablePanel *panel, const godot::Vector3 &pos, const godot::Vector3 &way, float energy);
    void adopt(BreakablePanel *panel); // one that was put up during the game; it has to be in the tree already
    void draw_up(BreakablePanel *blind, float share); // 0 hangs down, 1 all the way up
    void repair(BreakablePanel *panel);
    godot::PackedInt32Array solid_tiles(BreakablePanel *panel);
    void wreck(BreakablePanel *panel); // blown to bits
    void clear_out(BreakablePanel *panel); // of glass everything, of a frame all but its border
    void retire(BreakablePanel *panel); // taken down in one piece: gone without debris, the node may be freed
    void pour_smoke(const godot::Vector3 &pos); // a cloud from this spot, as from a smoke can
    int throw_smoke(const godot::Vector3 &pos, const godot::Vector3 &velocity);
    godot::PackedVector3Array smoke_cans() const; // where the thrown ones are
    int smoke_count() const { return int(world.smoke().puffs().size()); }
    float smoke_between(const godot::Vector3 &a, const godot::Vector3 &b) const; // share of the view that is hidden
    bool sun_reaches(const godot::AABB &box, const godot::Vector3 &to_sun, float apart) const; // doors, blinds and furniture don't count
    godot::PackedByteArray sun_reaches_each(const godot::PackedVector3Array &corners, const godot::Vector3 &to_sun, float apart) const; // low and high corner of each box
    float openness(const godot::Vector3 &a, const godot::Vector3 &b) const; // how freely sound gets there, 0 to 1
    bool is_clear(const godot::Vector3 &a, const godot::Vector3 &b) const; // no wall in between; furniture and smoke don't count
    bool can_see(const godot::Vector3 &a, const godot::Vector3 &b) const; // past walls and through smoke; glass is no obstacle
    // Lamps with a range of 0 are suns; their place is the way towards them.
    void light_smoke(const godot::Color &around, const godot::PackedVector3Array &places, const godot::PackedColorArray &colors, const godot::PackedFloat32Array &ranges);
    // Fills the MultiMesh with every puff, the farthest first. fraction: how far this frame is between two physics steps.
    void draw_smoke(const godot::Ref<godot::MultiMesh> &onto, const godot::Vector3 &eye, const godot::Vector3 &ahead, float fraction, const godot::TypedArray<godot::Plane> &frustum);
    // Dust off something that isn't a wall of this world: kind as for walls, gone in square meters, share below 1 for what gives off little.
    void raise_dust(const godot::Vector3 &pos, const godot::Vector3 &normal, int kind, float gone, float share);
    int box_kind(int box) const { return world.box_kind(box); } // 0: gone, 1: one of add_box's, 2: one of add_solid's, which gives off no dust by itself
    // Small loose pieces, see core/bits.h. high: height as a share of size; light: what falls on it; wait: seconds until it starts.
    void throw_bit(int form, int look, const godot::Vector3 &pos, const godot::Vector3 &speed, float size, float high, float life, const godot::Color &tone, const godot::Color &light, float wait);
    int bit_count(int form) const; // in the air and lying around
    godot::PackedVector3Array bit_places(int form) const;
    void draw_bits(const godot::Ref<godot::MultiMesh> &onto, bool chunks, const godot::Vector3 &eye, const godot::Vector3 &ahead, float fraction);
    godot::Color light_at(const godot::Vector3 &pos) const; // what the lamps give a small thing here
    godot::Color smoke_at(const godot::Vector3 &pos) const; // its light, and how thick it is per meter as alpha

    godot::PackedInt32Array bullet_ids() const;
    godot::PackedInt32Array bullet_guns() const; // in the same order
    godot::PackedVector3Array bullet_positions() const;
    godot::PackedVector3Array bullet_velocities() const;

protected:
    static void _bind_methods();
    void _notification(int what);

private:
    void adopt_panels(godot::Node *node);
    void take_in(BreakablePanel *panel);
    void step();
    void redraw_walls(double delta);
    void announce(const core::Event &event);
    void show_blast(BreakablePanel *panel, const std::vector<uint32_t> &walls, const godot::Vector3 &pos, const godot::Vector3 &normal, bool heavy);
    BreakablePanel *panel_for(uint32_t id) const;
    uint32_t id_of(BreakablePanel *panel) const; // 0 when it is not part of this world
    void show_doors();

    core::World world;
    float speed_scale = 1; // for trying out faster and slower bullets
    std::vector<godot::ObjectID> panels;                 // by panel id - 1
    std::unordered_map<uint64_t, uint32_t> panel_ids;    // by node instance id
    std::unordered_map<uint32_t, std::vector<uint32_t>> frame_leaves;
    std::set<uint32_t> changed;                          // walls that have lost pieces in this step
    std::set<uint32_t> undrawn;                          // and those that don't look like it yet
    bool stepped = false;                                // since the last frame
    std::set<uint32_t> blasted;                          // and which of them were blown open
    std::vector<float> shown_angles;                     // where each door was last drawn
    uint32_t blasts = 0;
    int64_t burst_by = -1;
    struct SmokeDraw { float depth; int index; float thickness; };
    std::vector<SmokeDraw> smoke_order;
    godot::PackedFloat32Array buffer;
    godot::PackedFloat32Array bit_buffers[2];
    uint32_t thrown = 0;
};
