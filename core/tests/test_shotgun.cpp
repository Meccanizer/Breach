#include "doctest.h"

#include "core/world.h"

using namespace core;

namespace {

int struck(float distance, bool heavy_vest = false) {
    World w;
    w.set_body(7, {{{0, 1.0f, distance}, {0, 1.4f, distance}, 0.2f, Zone::Chest}});
    w.fire(SHOTGUN, {0, 1.2f, 0}, {0, 0, 1}, 0, 5, 1, 5);
    for (int i = 0; i < 60; i++) w.step();
    Vitals v;
    if (heavy_vest) v.wear(Vest::Heavy);
    int hits = 0;
    for (const Event &e : w.take_events())
        if (e.type == Event::BodyHit) {
            hits++;
            v.hurt(e.gun, e.zone, e.damage, e.far);
        }
    return v.dead() ? 100 + hits : hits;
}

// A wooden door across the way at z = distance, shut; its front looks at the shooter.
uint32_t door_at(World &w, float distance) {
    const uint32_t id = w.add_panel({{0.5f, 0, distance}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    w.hang(id, false);
    return id;
}

} // namespace

TEST_CASE("a shell sends eight pellets that spread with distance") {
    CHECK(struck(2) == 108); // dead, all eight
    CHECK(struck(12) > 0);
    CHECK(struck(12) < 8);
    CHECK(struck(2, true) == 8); // a heavy vest survives one
}

TEST_CASE("the same seed sends the pellets the same way") {
    World a, b;
    a.fire(SHOTGUN, {}, {0, 0, 1}, 0, 77);
    b.fire(PISTOL, {}, {0, 0, 1});
    b.fire(SHOTGUN, {}, {0, 0, 1}, 0, 77);
    REQUIRE(a.bullets().size() == 8);
    REQUIRE(b.bullets().size() == 9);
    for (int i = 0; i < 8; i++) CHECK(a.bullets()[i].vel.x == b.bullets()[i + 1].vel.x);
}

TEST_CASE("a close shell opens a soft wall and can hit someone behind it") {
    for (Material material : {Material::Drywall, Material::Wood, Material::Brick, Material::Concrete}) {
        World host, guest;
        const Pose pose{{2, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}};
        const int cols = int(4 / piece_size(material));
        const int rows = int(3 / piece_size(material));
        const PanelGrid wall(material, cols, rows, 0.12f);
        const uint32_t id = host.add_panel(pose, wall);
        guest.add_panel(pose, wall);
        host.lead();
        guest.follow();
        host.set_body(7, {{{0, 1.0f, 0.5f}, {0, 1.4f, 0.5f}, 0.2f, Zone::Chest}});
        host.fire(SHOTGUN, {0, 1.2f, -1.5f}, {0, 0, 1}, 0, 5, 1, 5);
        for (int i = 0; i < 6; i++) host.step();
        for (const Change &change : host.take_changes()) guest.apply(change);

        Vitals target;
        for (const Event &e : host.take_events())
            if (e.type == Event::BodyHit) target.hurt(e.gun, e.zone, e.damage, e.far);
        const float area = host.panel(id).missing() * piece_size(material) * piece_size(material);
        CHECK(guest.panel(id).missing() == host.panel(id).missing());
        if (material == Material::Drywall || material == Material::Wood) {
            CHECK(area > 0.20f);
            CHECK(area < 0.60f);
            CHECK(target.dead());
        } else {
            CHECK(area == 0);
            CHECK_FALSE(target.dead());
        }
    }
}

TEST_CASE("at range a shell only makes pellet holes in drywall") {
    World w;
    const uint32_t id = w.add_panel({{2, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}},
                                    PanelGrid(Material::Drywall, 64, 48, 0.12f));
    w.fire(SHOTGUN, {0, 1.2f, -8}, {0, 0, 1}, 0, 5);
    for (int i = 0; i < 8; i++) w.step();
    CHECK(w.panel(id).missing() > 0);
    CHECK(w.panel(id).missing() < 24);
}

TEST_CASE("a shell up close bursts a door open, away from the shooter") {
    World w;
    const uint32_t id = door_at(w, 1.5f);
    w.fire(SHOTGUN, {0, 1.1f, 0}, {0, 0, 1}, 0, 3);
    bool burst = false;
    for (int i = 0; i < 20; i++) {
        w.step();
        for (const Event &e : w.take_events()) burst = burst || e.type == Event::DoorBurst;
    }
    CHECK(burst);
    CHECK(w.door_angle(id) == doctest::Approx(-tuning::DOOR_OPEN)); // within a third of a second
    CHECK(w.panel(id).solid_count() < 16 * 32 - 12);
}

TEST_CASE("from far away, or with another gun, it stays shut") {
    for (int gun : {0, 2, 4, 5}) {
        World w;
        const float far = gun == 5 ? 9.0f : 1.5f;
        const uint32_t id = door_at(w, far);
        w.fire(GUNS[gun], {0, 1.1f, 0}, {0, 0, 1}, 0, 3);
        for (int i = 0; i < 30; i++) w.step();
        CHECK(w.door_target(id) == 0);
    }
}

TEST_CASE("blows add up until a door gives way") {
    World w;
    const uint32_t id = door_at(w, 1);
    CHECK_FALSE(w.hurt_door(id, 0.34f, {0, 1, 1}, {0, 0, 1}));
    CHECK_FALSE(w.hurt_door(id, 0.34f, {0, 1, 1}, {0, 0, 1}));
    CHECK(w.hurt_door(id, 0.34f, {0, 1, 1}, {0, 0, 1}));
    CHECK(w.door_target(id) < 0);
    CHECK_FALSE(w.hurt_door(id, 5, {0, 1, 1}, {0, 0, 1})); // it is open already
    World follower;
    const uint32_t other = door_at(follower, 1);
    follower.follow();
    CHECK_FALSE(follower.hurt_door(other, 5, {0, 1, 1}, {0, 0, 1})); // the host decides
}
