#pragma once
#include "core/bits.h"
#include "core/damage.h"
#include "core/panel_grid.h"
#include "core/smoke.h"
#include "core/tuning.h"

#include <array>
#include <cstdint>
#include <utility>
#include <vector>

namespace core {

// Damage after flying this far: full, then fading evenly to half, then staying there.
float damage_at(const BulletDef &def, float travelled);

// Where a panel stands. origin is the lower-left corner of its front face; right x up = normal.
struct Pose {
    Vec3 origin, right, up, normal;
};

struct Bullet {
    uint32_t id = 0;
    Vec3 pos, vel;
    float power = 1;     // share of damage left after going through things
    float prop_energy = 1; // furniture also reduces the energy available to damage panels
    float travelled = 0; // meters
    float age = 0;       // seconds
    Vec3 turn;           // which way it strays, and by how much of its speed per meter
    BulletDef gun = RIFLE; // decides what it does to walls
    int kind = -1;         // the gun's place in GUNS, for whoever wants to know
    std::array<uint32_t, 8> passing{}; // the panels it is currently inside, already paid for: they may overlap
    uint32_t seed = 0;    // decides how it strays and how the holes it makes tear
    uint32_t owner = 0;   // the person who fired it, whom it never strikes
    uint32_t shot = 0; // first bullet id of this trigger pull, independent of spread seed
    int rewind = 0; // ticks behind current body poses, advanced along with the bullet
    std::vector<std::pair<int, uint64_t>> passing_boxes; // box slot and lifetime, paid for on entry
    std::vector<uint32_t> struck; // a penetrating round can pass through overlapping people
};

struct Event {
    enum Type { Fired, PanelHit, BoxHit, BodyHit, Expired, DoorBurst, LockBroken, BoardBroke, FrameBroke };
    Type type = Fired;
    uint32_t bullet = 0;
    uint32_t shot = 0;
    uint32_t panel = 0;
    Cell cell;
    Hit hit = Hit::None;
    bool ended = false; // the bullet stopped here
    uint64_t box_serial = 0;
    int box = -1;       // the solid that was hit
    uint32_t body = 0;  // the person who was hit, by whom, and where
    uint32_t owner = 0;
    int gun = -1;
    Zone zone = Zone::Chest;
    float damage = 0;   // what the bullet did to it
    float far = 0;      // meters the bullet had flown
    Vec3 way;           // where the bullet was going
    Vec3 pos, normal;
};

// Something that happened to a wall. The same changes in the same order make the same wall on every computer.
struct Change {
    enum Type : uint8_t { Struck, Blasted, Wrecked, Cleared, Unlocked, Snapped, FrameWrecked, Burst };
    Type type = Struck;
    uint8_t heavy = 0;         // Blasted: a heavy charge
    uint8_t from_back = 0;     // Struck, Blasted, Unlocked, Snapped
    uint8_t through_brick = 0;
    uint32_t panel = 0;
    uint32_t seed = 0;
    Vec2 at;
    float hole = 0;
    int32_t wear = 0;
    Vec3 spot, normal;         // Burst: where, and away from what it hit
    uint32_t owner = 0;
};

// A grenade that went off.
struct Burst {
    Vec3 pos, normal;
    uint32_t panel = 0, owner = 0; // the wall it broke, 0 for none, and who fired it
    std::vector<uint32_t> walls;   // all that changed
};

// A panel that hangs on one of its upright edges.
struct Door {
    uint32_t panel = 0;
    bool right_hinge = false; // as seen from its front
    Pose closed;
    float angle = 0;  // radians, 0 is closed, above 0 it stands out on the side its front faces
    float target = 0;
    bool held = false; // somebody is in the way
    float hurt = 0;    // how much of what keeps it shut is broken; at 1 it bursts open
    bool flung = false; // on its way open, much faster than by hand
};

// What keeps doors shut: a padlock, planks across them, or both.
struct Bar {
    std::vector<uint32_t> doors, boards; // the leaves it holds
    bool locked = false;
    Vec3 lock;      // the middle of the padlock, between its two sides
    float hurt = 0; // at 1 the lock breaks
};

// Where a straight move is stopped.
struct Touch {
    float share = 2; // of the way; above 1 means nothing is in the way
    Vec3 normal; // of the side that is in the way, which in a hole is its rim
    bool within = false; // it began inside of something solid
    Vec3 out;            // then: the shortest way out of it, and how far that is
    float deep = 0;
};

inline constexpr float CAN_RADIUS = 0.035f;

// A thrown smoke can.
struct Can {
    uint32_t id = 0;
    Vec3 pos, vel;
    float age = 0;
    float owed = 0; // puffs
    int poured = 0;
};

// Everything a bullet can meet, and the bullets themselves. Panel and bullet ids start at 1.
class World {
public:
    uint32_t add_panel(const Pose &pose, PanelGrid grid);
    int add_box(Vec3 min, Vec3 max); // unbreakable
    void move_box(int box, Vec3 min, Vec3 max);
    // A solid that may stand at any angle; its pose is that of its middle. keeps: the share of its damage a bullet has
    // left after going through, 0 stops it.
    int add_solid(const Pose &middle, Vec3 size, float keeps);
    void move_solid(int box, const Pose &middle);
    uint64_t box_serial(int box) const { return boxes_[box].there ? boxes_[box].serial : 0; }
    void frame_doors(std::vector<uint32_t> doors, std::vector<int> boxes);
    void remove_box(int box); // its number is given out again
    PanelGrid &panel(uint32_t id) { return panels_[id - 1].grid; }

    // Blows a wall open around a point on it, measured from its lower-left corner. The opening carries on into every
    // wall beside it that it reaches, in line or around any kind of junction. Returns every wall that changed, this one first.
    std::vector<uint32_t> blast(uint32_t panel, Vec2 center, Blast kind, uint32_t seed, bool from_back = false, bool tell = true);
    std::vector<Burst> take_bursts() { return std::exchange(bursts_, {}); }

    // Something thrown lands on a wall. energy: in joules. True if something of the wall broke.
    bool strike(uint32_t panel, Vec3 pos, Vec3 way, float energy, bool melee = false);

    // A blind that is drawn up is in nobody's way. Its holes stay.
    void draw_up(uint32_t panel, bool up) { panels_[panel - 1].away = up; }
    void wreck(uint32_t panel); // nothing is left of it
    bool clear_out(uint32_t panel); // somebody climbs through: the glass goes, and of a frame all but its border

    // Playing together: the host's world leads and notes what happens to its walls. The others follow: their own bullets
    // leave the walls alone, and only apply() changes them.
    void lead() { leads_ = true; }
    void follow() { follows_ = true; }
    std::vector<Change> take_changes() { return std::exchange(changes_, {}); }
    std::vector<uint32_t> apply(const Change &change); // every wall it touched

    // People, whom bullets strike. Setting one again moves it.
    void set_body(uint32_t id, std::vector<BodyPart> parts);
    void remove_body(uint32_t id);

    // Turns a panel into a door. Where it stands now is closed.
    void hang(uint32_t panel, bool right_hinge);
    bool is_door(uint32_t panel) const { return door(panel) != nullptr; }
    float door_angle(uint32_t panel) const { return door(panel) ? door(panel)->angle : 0; }
    float door_target(uint32_t panel) const { return door(panel) ? door(panel)->target : 0; }
    void set_door(uint32_t panel, float angle);     // at once
    void set_door(uint32_t panel, float angle, float target); // where it is, and where it is going
    // Somebody with this eye strikes at what is right ahead: a person, a thing, a door, a wall.
    struct Landed {
        bool landed = false;
        Vec3 pos;
        uint32_t body = 0, panel = 0; // both 0: a box
    };
    Landed blow(Vec3 eye, Vec3 way, const BlowDef &def, uint32_t owner, bool hit_people = true);

    bool hurt_door(uint32_t panel, float share, Vec3 pos, Vec3 way); // at a shut one. True if it burst open
    void fling_door(uint32_t panel) { if (Door *one = door(panel)) one->flung = true; }
    // Locks these doors, nails boards across them, or both. They don't open until all of that is gone.
    void bar_doors(std::vector<uint32_t> doors, std::vector<uint32_t> boards, bool locked, Vec3 lock);
    bool is_locked(uint32_t door) const { return bar_of(door) && bar_of(door)->locked; }
    bool is_barred(uint32_t door) const;
    void use_door(uint32_t panel, Vec3 user);       // swings it open, away from the user, or shut
    void hold_door(uint32_t panel, bool held);      // while held it doesn't move
    const std::vector<Door> &doors() const { return doors_; }
    const Pose &pose(uint32_t panel) const { return panels_[panel - 1].pose; }

    // stray: how far off course it may be after 10 m, in meters. It starts out straight and curves away slowly, so it
    // is four times as far off after 20 m. The seed decides which way; without one, the bullet's id does.
    // owner: the person who fires, or 0.
    // A gun with several pellets sends them all; returned is the number of the first.
    uint32_t fire(const BulletDef &def, Vec3 pos, Vec3 dir, float stray = 0, uint32_t seed = 0, uint32_t owner = 0, int kind = -1, int rewind = 0);
    void step(); // advances one TICK
    void use_workers(Workers workers) { workers_ = std::move(workers); } // for the dust and the loose pieces
    const std::vector<Bullet> &bullets() const { return bullets_; }
    std::vector<Event> take_events(); // hands over and clears

    // What stops something small that moves from here by delta. Holes let it through.
    Touch touch(Vec3 from, Vec3 delta) const;
    bool lets_light(Vec3 a, Vec3 b) const; // glass and furniture do, walls don't
    // Whether the sun can reach any of this box: looks from points this far apart on the sides that face it. Doors, boards,
    // blinds and furniture don't count, because they move.
    bool sun_reaches(Vec3 low, Vec3 high, Vec3 to_sun, float apart) const;
    // The same for many at once: low and high corner of each. Uses the workers.
    std::vector<uint8_t> sun_reaches(const std::vector<Vec3> &corners, Vec3 to_sun, float apart) const;
    // How freely sound gets from a to b: 1 with nothing between, less through a pane or around an edge, 0 through walls
    // alone. Furniture doesn't count. Looks along at most 12 lines, however much stands there.
    float openness(Vec3 a, Vec3 b) const;
    bool can_see(Vec3 a, Vec3 b) const { return lets_light(a, b) && smoke_between(a, b) < tuning::SMOKE_HIDES; }

    const Smoke &smoke() const { return smoke_; }
    float smoke_between(Vec3 a, Vec3 b) const { return smoke_.between(a, b); }
    void light_smoke(Vec3 around, std::vector<Lamp> lamps) { smoke_.light(around, std::move(lamps)); }
    Vec3 light_at(Vec3 pos) const { return smoke_.light_at(pos, *this); }
    void puff(Vec3 pos, Vec3 vel, Cloud kind, float radius, float strength, float life);
    // What a hit raises: a jet, a few small clouds, and one that lingers. Where dust hangs already, more of it adds up
    // until nobody sees through. gone: square meters knocked out. share: less than 1 for what gives off little.
    void dust(Vec3 at, Vec3 normal, Material m, float gone, float share = 1);
    // 0: gone, 1: a part of the building, 2: a thing, which gives off no dust by itself.
    int box_kind(int box) const { return box < 0 || box >= int(boxes_.size()) || !boxes_[box].there ? 0 : boxes_[box].thing ? 2 : 1; }
    void throw_bit(const Bit &bit) { bits_.add(bit, *this); }
    const Bits &bits() const { return bits_; }
    uint32_t throw_can(Vec3 pos, Vec3 vel);
    void pour_smoke(Vec3 pos); // as if a can had just started here
    const std::vector<Can> &cans() const { return cans_; }

private:
    struct Panel {
        Pose pose;
        PanelGrid grid;
        bool away = false; // drawn up: nothing meets it
        int bar = -1;      // that holds this door, or that this board belongs to
    };
    struct Bounds {
        Vec3 min, max;
    };
    struct Seam {
        uint32_t other;
        Area here, there;
    };
    bool is_wall(uint32_t id) const;
    const std::vector<Seam> &impact_seams(uint32_t id) const;
    struct Box {
        Pose pose; // of its middle
        Vec3 half;
        float radius = 0, keeps = 0;
        uint64_t serial = 0;
        uint32_t frame = 0; // index plus one in frames_
        bool there = true;
        bool thing = false;    // furniture and the like, which gives off no concrete dust
        bool wide = true;      // too large or too far out for the cubes
        int from[3] = {}, to[3] = {}; // the cubes it is listed in
    };
    struct Contact {
        float t = 2; // share of the segment; above 1 means nothing was hit
        uint32_t panel = 0;
        int box = -1;
        Cell cell;
        Vec2 at; // on the panel, in meters
        bool from_back = false;
        Vec3 normal;
        Vec3 face;           // the side that was met: within a hole, its rim
        bool within = false; // started inside
        float thickness = 0; // distance along the ray through an oriented box
    };

    struct BodyPose {
        std::vector<BodyPart> parts;
        Vec3 middle;
        float radius = 0; // of a ball around all of it
    };
    static constexpr int HISTORY = 12; // 200 ms at 60 Hz
    struct Body {
        uint32_t id = 0;
        BodyPose now;
        std::array<BodyPose, HISTORY> past;
        int cursor = 0, count = 0;

        const BodyPose &pose(int ticks) const {
            return ticks > 0 && ticks <= count ? past[(cursor + HISTORY - ticks) % HISTORY] : now;
        }
    };
    const BodyPart *first_body(const Bullet &b, Vec3 delta, float &t, uint32_t &body) const; // nearer than t
    Hit hit_wall(uint32_t id, Vec2 at, const BulletDef &blow, bool back, uint32_t seed);
    void hit_wall_edges(uint32_t id, Vec2 at, Vec3 pos, Vec3 way, const BulletDef &blow, bool back, uint32_t seed,
                        float energy, float dust_share = 1);
    bool exposed_seam(uint32_t id, uint32_t other, Area seam, bool back) const;
    void strike_beside(uint32_t panel, Vec3 pos, Vec3 way, float energy);
    void batter_door(Vec3 pos, Vec3 way, float share);
    const Bar *bar_of(uint32_t panel) const { return panels_[panel - 1].bar < 0 ? nullptr : &bars_[panels_[panel - 1].bar]; }
    Bar *bar_of(uint32_t panel) { return const_cast<Bar *>(std::as_const(*this).bar_of(panel)); }
    bool is_board(uint32_t panel) const { return bar_of(panel) && !door(panel); }
    void break_lock(Bar &bar, Vec3 way);
    void snap(uint32_t board, Vec3 pos, Vec3 way);
    void check_board(uint32_t board, Vec3 pos, Vec3 way); // is it still in one piece?
    void release(uint32_t door, Vec3 way); // the lock and the boards all go
    void shoot_locks(Vec3 from, Vec3 to);
    uint32_t send(const BulletDef &def, Vec3 pos, Vec3 dir, float stray, uint32_t seed, uint32_t owner, int kind, uint32_t shot, int rewind);
    void note(const Change &change) {
        if (leads_) changes_.push_back(change);
    }

    // The other walls standing in line with this one and joined to it, with their lower-left corner as seen from it.
    std::vector<std::pair<uint32_t, Vec2>> in_line_with(uint32_t panel) const;
    bool meets(uint32_t panel, uint32_t other, Area &where) const;
    bool fly(Bullet &b); // one tick; false when the bullet has ended
    bool fly_straight(Bullet &b, float time);
    enum class Meets { All, Building, Opaque, Fixed }; // the building is all but furniture; opaque is that without glass; fixed is that without what opens
    bool opens(uint32_t panel) const; // lets the sun through at some time without breaking, or always
    Contact first_contact(Vec3 pos, Vec3 delta, const Bullet *by = nullptr, Meets meets = Meets::All) const;
    void check_box(int id, Vec3 pos, Vec3 delta, Contact &best, const Bullet *by) const;
    void hurt_frame(int box, float damage, Vec3 pos, Vec3 way);
    void wreck_frame(uint32_t anchor, Vec3 pos, Vec3 way);
    void blast_frames(Vec3 charge, Vec3 normal, uint32_t source, Blast kind);
    void list_box(int id) const;
    void unlist_box(int id) const;
    int put_box(const Pose &middle, Vec3 half, float keeps);
    void check_panel(uint32_t id, Vec3 pos, Vec3 delta, Contact &best) const;
    void burst(const Bullet &b, Vec3 normal, const Contact *wall); // a grenade arrived
    void explode(const Change &change);
    uint32_t wall_near(Vec3 at, float reach, Vec2 &center, bool &from_back) const;
    void muzzle_smoke(const BulletDef &def, Vec3 pos, Vec3 ahead, uint32_t seed);
    void blast_dust(uint32_t panel, Vec2 center, float gone);
    void roll(Can &can);
    void forget_passed(Bullet &b) const;
    bool inside_panel(uint32_t id, Vec3 pos) const;
    void sort_panels() const;

    const Door *door(uint32_t panel) const;
    Door *door(uint32_t panel) { return const_cast<Door *>(std::as_const(*this).door(panel)); }
    void swing(Door &door, float angle);

    std::vector<Panel> panels_;
    std::vector<Door> doors_;
    std::vector<Bar> bars_;
    struct Frame {
        std::vector<uint32_t> doors;
        std::vector<int> boxes;
        float health = 105;
    };
    std::vector<Frame> frames_;
    mutable std::vector<Box> boxes_;
    uint64_t next_box_ = 1;
    std::vector<int> free_boxes_;
    std::vector<Bullet> bullets_;
    std::vector<Event> events_;
    std::vector<Burst> bursts_;
    uint32_t next_bullet_ = 1;
    std::vector<Body> bodies_;
    std::vector<Change> changes_;
    bool leads_ = false, follows_ = false;
    Smoke smoke_;
    Bits bits_;
    Workers workers_;
    std::vector<Can> cans_;
    uint32_t next_can_ = 1, next_puff_ = 1;

    // Panels sorted into large cubes of space, so a bullet only looks at the ones near it.
    mutable bool sorted_ = false;
    mutable Vec3 low_;
    mutable std::vector<Bounds> panel_bounds_;
    mutable std::vector<std::vector<Seam>> impact_seams_;
    mutable std::vector<uint8_t> seams_known_;
    mutable float cube_ = 2;
    mutable int nx_ = 0, ny_ = 0, nz_ = 0;
    mutable std::vector<std::vector<uint32_t>> cubes_;
    mutable std::vector<std::vector<int>> box_cubes_;
    mutable std::vector<int> wide_boxes_;
};

} // namespace core
