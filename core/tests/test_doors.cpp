#include "doctest.h"

#include "core/world.h"

#include <cmath>

using namespace core;

namespace {

// A 1 x 2 m wooden door standing at z = 5 from x = 0 to 1. Its front looks towards -z.
struct Doorway {
    World w;
    uint32_t door;

    explicit Doorway(bool right_hinge = false, int cols = 16) {
        const Pose pose{{1, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}};
        door = w.add_panel(pose, PanelGrid(Material::Wood, cols, 32, 0.05f));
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

namespace {

int shots_until_gone(const BulletDef &gun, bool right_hinge) {
    Doorway d(right_hinge, 20); // as wide as the doors of the house
    for (int i = 0; i < 400; i++) {
        if (!d.w.panel(d.door).solid_count()) return i;
        const float x = 0.95f - 1.15f * float(i * 7 % 11) / 10, y = 0.2f + 1.6f * float(i * 5 % 13) / 12;
        d.w.fire(gun, {x, y, 4}, {0, 0, 1}, 0, uint32_t(i));
        d.run(0.05f);
        d.w.take_events();
    }
    return 400;
}

} // namespace

TEST_CASE("a door holds at 79 percent damage and breaks apart at 80 percent") {
    for (Material m : {Material::Wood, Material::Glass}) {
        CAPTURE(int(m));
        PanelGrid leaf(m, 10, 10, 0.1f);
        leaf.hang(false);
        BulletDef gun = RIFLE;
        gun.hole = -0.03f / tuning::GLASS_HOLE; // one piece at a time, also out of glass
        for (int i = 0; i < 80; ++i) {
            const Vec2 at{(9.5f - i / 10) * leaf.piece(), (i % 10 + 0.5f) * leaf.piece()};
            const auto result = leaf.hit(at, gun, false, 1);
            CHECK(result == (i == 79 ? Hit::Shattered : Hit::Opened));
            CHECK(leaf.solid_count() == (i == 79 ? 0 : 99 - i));
        }
    }
}

TEST_CASE("a blast beside a glass door takes part of its pane, not all of it") {
    PanelGrid leaf(Material::Glass, 16, 34, 0.01f), pane = leaf;
    leaf.hang(false);
    leaf.blast_beside({-0.4f, 1.0f}, Blast::Strip, 1);
    pane.blast_beside({-0.4f, 1.0f}, Blast::Strip, 1);
    CHECK(leaf.missing() > 0);
    CHECK(leaf.solid_count() > 16 * 34 / 5);
    CHECK(pane.solid_count() == 0);
}

TEST_CASE("a door with too much of it gone breaks apart whole") {
    for (bool right : {false, true}) {
        CAPTURE(right);
        Doorway d(right);
        PanelGrid &leaf = d.w.panel(d.door);
        const int whole = leaf.solid_count();
        int least = whole;
        for (int i = 0; i < 400 && leaf.solid_count(); i++) {
            least = leaf.solid_count();
            d.w.strike(d.door, {0.1f + 0.8f * float(i * 7 % 11) / 10, 0.2f + 1.6f * float(i * 5 % 13) / 12, 5}, {0, 0, 1}, 900);
        }
        CHECK(leaf.solid_count() == 0);
        CHECK(least * 5 > whole); // more than four fifths never went missing while it hung
        CHECK(least * 2 < whole); // and it hung on past half
        CHECK(leaf.take_removed().size() == size_t(whole)); // all of it flies as debris
    }
    MESSAGE("rifle " << shots_until_gone(RIFLE, false) << ", pistol " << shots_until_gone(PISTOL, true) << ", sniper " << shots_until_gone(SNIPER, false));
}

TEST_CASE("what is cut off from the hinges falls, wherever else it touches the frame") {
    for (bool right : {false, true}) {
        CAPTURE(right);
        Doorway d(right);
        PanelGrid &leaf = d.w.panel(d.door);
        const int held = right ? 12 : 3; // a slit from top to bottom, near the edge that opens
        for (int r = 0; r < leaf.rows() - 1; r++) leaf.remove(right ? 1 : 14, r);
        CHECK(leaf.solid(right ? 0 : 15, 5));
        const float x = right ? 1 - 1.5f / 16 : 1 - 14.5f / 16; // the last of it
        d.w.strike(d.door, {x, 1.97f, 5}, {0, 0, 1}, 200);
        CHECK_FALSE(leaf.solid(right ? 0 : 15, 5));
        CHECK(leaf.solid(held, 5));
    }
}

TEST_CASE("a wall with as much gone stays") {
    World w;
    const uint32_t wall = w.add_panel({{1, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    for (int r = 1; r < 25; r++)
        for (int c = 1; c < 15; c++) w.panel(wall).remove(c, r);
    w.strike(wall, {0.5f, 1.8f, 5}, {0, 0, 1}, 900);
    CHECK(w.panel(wall).solid_count() > 60);
}

TEST_CASE("a guest's door breaks apart with the host's") {
    Doorway host, guest;
    host.w.lead();
    guest.w.follow();
    for (int i = 0; i < 400 && host.w.panel(host.door).solid_count(); i++) {
        host.w.strike(host.door, {0.1f + 0.8f * float(i * 7 % 11) / 10, 0.2f + 1.6f * float(i * 5 % 13) / 12, 5}, {0, 0, 1}, 900);
        for (const Change &change : host.w.take_changes()) guest.w.apply(change);
        REQUIRE(host.w.panel(host.door).to_bits() == guest.w.panel(guest.door).to_bits());
    }
    CHECK(guest.w.panel(guest.door).solid_count() == 0);
}

TEST_CASE("the sun reaches what is behind a door, as it may open, but behind a wall only through a hole") {
    Doorway d;
    const uint32_t wall = d.w.add_panel({{5, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    const Vec3 to_sun{0, 0, 1};
    auto reached = [&](float x) { return d.w.sun_reaches({x - 0.1f, 0.9f, 2}, {x + 0.1f, 1.1f, 2.2f}, to_sun, 0.1f); };
    CHECK(reached(0.5f));
    CHECK_FALSE(reached(4.5f));
    CHECK(d.w.sun_reaches({4.4f, 0.9f, 7}, {4.6f, 1.1f, 7.2f}, to_sun, 0.1f)); // in front of it
    const std::vector<Vec3> both{{0.4f, 0.9f, 2}, {0.6f, 1.1f, 2.2f}, {4.4f, 0.9f, 2}, {4.6f, 1.1f, 2.2f}};
    CHECK(d.w.sun_reaches(both, to_sun, 0.1f) == std::vector<uint8_t>{1, 0});
    d.w.wreck(wall);
    CHECK(reached(4.5f));
}
