#include "doctest.h"

#include "core/world.h"

#include <cmath>

using namespace core;

namespace {

// A 1 x 2 m wooden door standing at z = 5 from x = 0 to 1. Its front looks towards -z.
struct Doorway {
    World w;
    uint32_t door;

    explicit Doorway(bool right_hinge = false) {
        const Pose pose{{1, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}};
        door = w.add_panel(pose, PanelGrid(Material::Wood, 16, 32, 0.05f));
        w.hang(door, right_hinge);
    }
    void run(float seconds) {
        for (int i = 0; i < int(std::round(seconds / TICK)); i++) w.step();
    }
    bool open_at(float x) { return w.lets_light({x, 1, 2}, {x, 1, 8}); }
};

} // namespace

TEST_CASE("a door starts closed and opens when used") {
    Doorway d;
    CHECK_FALSE(d.open_at(0.5f));
    d.w.use_door(d.door, {0.5f, 1, 4});
    CHECK_FALSE(d.open_at(0.5f)); // it takes a moment
    d.run(0.2f);
    CHECK(std::abs(d.w.door_angle(d.door)) > 0.1f);
    CHECK(std::abs(d.w.door_angle(d.door)) < 1.2f);
    d.run(1);
    CHECK(d.open_at(0.5f));
    CHECK(std::abs(d.w.door_angle(d.door)) == doctest::Approx(tuning::DOOR_OPEN));
}

TEST_CASE("a door swings away from whoever opens it") {
    for (bool right : {false, true}) {
        CAPTURE(right);
        Doorway front(right), back(right);
        front.w.use_door(front.door, {0.5f, 1, 4}); // in front of it
        back.w.use_door(back.door, {0.5f, 1, 6});
        front.run(1.5f);
        back.run(1.5f);
        CHECK(front.w.door_angle(front.door) < 0); // to the back
        CHECK(back.w.door_angle(back.door) > 0);
        // seen from the front (from -z), left is the side with the larger x
        const float hinge = right ? 0.0f : 1.0f;
        auto stands_in = [&](Doorway &d, float z) { return !d.w.lets_light({hinge - 0.6f, 1, z}, {hinge + 0.6f, 1, z}); };
        CHECK(stands_in(front, 5.5f));
        CHECK_FALSE(stands_in(front, 4.5f));
        CHECK(stands_in(back, 4.5f));
        CHECK_FALSE(stands_in(back, 5.5f));
    }
}

TEST_CASE("used again, it closes where it was") {
    Doorway d;
    d.w.use_door(d.door, {0.5f, 1, 4});
    d.run(1.5f);
    d.w.use_door(d.door, {0.5f, 1, 4});
    d.run(1.5f);
    CHECK(d.w.door_angle(d.door) == 0);
    CHECK_FALSE(d.open_at(0.02f));
    CHECK_FALSE(d.open_at(0.98f));
}

TEST_CASE("bullets hit an open door where it stands now") {
    Doorway d;
    d.w.use_door(d.door, {0.5f, 1, 4});
    d.run(1.5f);
    d.w.take_events();
    d.w.fire(RIFLE, {0.5f, 1, 2}, {0, 0, 1}); // through the open doorway
    d.w.fire(PISTOL, {-1, 1, 5.5f}, {1, 0, 0}); // into the leaf, which now stands along z
    d.run(0.05f);
    int hits = 0;
    for (const Event &e : d.w.take_events())
        if (e.type == Event::PanelHit) {
            hits++;
            CHECK(e.panel == d.door);
            CHECK(e.pos.x > 0.8f);
        }
    CHECK(hits == 1);
}

TEST_CASE("a door that is held stops, and goes on when it is let go") {
    Doorway d;
    d.w.use_door(d.door, {0.5f, 1, 4});
    d.run(0.15f);
    d.w.hold_door(d.door, true);
    const float held = d.w.door_angle(d.door);
    d.run(0.5f);
    CHECK(d.w.door_angle(d.door) == held);
    d.w.hold_door(d.door, false);
    d.run(1.5f);
    CHECK(std::abs(d.w.door_angle(d.door)) == doctest::Approx(tuning::DOOR_OPEN));
}

TEST_CASE("a door can be left ajar, and a wall is no door") {
    Doorway d;
    d.w.set_door(d.door, -0.6f);
    CHECK(d.w.door_angle(d.door) == doctest::Approx(-0.6f));
    d.w.step();
    CHECK(d.w.door_angle(d.door) == doctest::Approx(-0.6f));
    d.w.use_door(d.door, {0.5f, 1, 4}); // ajar counts as open
    d.run(1.5f);
    CHECK(d.w.door_angle(d.door) == 0);
    const uint32_t wall = d.w.add_panel({{5, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    d.w.use_door(wall, {4.5f, 1, 4});
    d.run(1);
    CHECK_FALSE(d.w.is_door(wall));
    CHECK_FALSE(d.w.lets_light({4.5f, 1, 2}, {4.5f, 1, 8}));
}

TEST_CASE("smoke stays behind a closed door and drifts out of an open one") {
    auto leaked = [](bool open) {
        World w;
        const Vec3 up{0, 1, 0};
        // a 4 x 4 m room behind a wall with a doorway from x = 1.5 to 2.5
        auto wall = [&](Vec3 origin, Vec3 right, Vec3 normal, float width, float height) {
            return w.add_panel({origin, right, up, normal}, PanelGrid(Material::Concrete, int(width * 8), int(height * 8), 0.2f));
        };
        wall({1.5f, 0, 0}, {-1, 0, 0}, {0, 0, -1}, 1.5f, 2.5f);
        wall({4, 0, 0}, {-1, 0, 0}, {0, 0, -1}, 1.5f, 2.5f);
        wall({2.5f, 2, 0}, {-1, 0, 0}, {0, 0, -1}, 1, 0.5f);
        w.add_box({-0.5f, -0.5f, 0}, {0, 3, 4});
        w.add_box({4, -0.5f, 0}, {4.5f, 3, 4});
        w.add_box({-0.5f, -0.5f, 4}, {4.5f, 3, 4.5f});
        w.add_box({-5, -0.5f, -6}, {9, 0, 5});
        w.add_box({-5, 2.5f, -6}, {9, 3, 5});
        const uint32_t door = w.add_panel({{2.5f, 0, 0}, {-1, 0, 0}, up, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
        w.hang(door, false);
        if (open) w.set_door(door, 1.6f);
        w.pour_smoke({2, 0.1f, 2});
        for (int i = 0; i < 60 * 7; i++) w.step();
        int out = 0;
        for (const Puff &p : w.smoke().puffs()) out += p.kind == Cloud::Smoke && p.pos.z < -0.3f;
        return out;
    };
    CHECK(leaked(false) == 0);
    CHECK(leaked(true) >= 5);
}
