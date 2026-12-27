#include "doctest.h"

#include "core/damage.h"
#include "core/world.h"

using namespace core;

namespace {

constexpr int PISTOL_ = 0, SMG_ = 1, RIFLE_ = 2, SNIPER_ = 4;

int shots_to_kill(Vitals v, int gun, Zone zone, float far = 10) {
    int shots = 0;
    while (!v.dead() && shots < 99) {
        v.hurt(gun, zone, GUNS[gun].damage, far);
        shots++;
    }
    return shots;
}

Vitals wearing(bool helmet, Vest vest) {
    Vitals v;
    if (helmet) v.wear_helmet();
    v.wear(vest);
    return v;
}

// Somebody who stands at z = 10, 1.8 m tall.
std::vector<BodyPart> person() {
    return {{{0, 1.62f, 10}, {0, 1.68f, 10}, 0.11f, Zone::Head}, {{0, 1.2f, 10}, {0, 1.4f, 10}, 0.2f, Zone::Chest}, {{0.1f, 0.1f, 10}, {0.1f, 0.8f, 10}, 0.09f, Zone::Leg}};
}

std::vector<Event> shoot(World &w, const BulletDef &gun, float height, uint32_t owner = 0) {
    w.fire(gun, {0, height, 0}, {0, 0, 1}, 0, 0, owner);
    for (int i = 0; i < 30; i++) w.step();
    std::vector<Event> hits;
    for (const Event &e : w.take_events())
        if (e.type == Event::BodyHit) hits.push_back(e);
    return hits;
}

} // namespace

TEST_CASE("a shot to the head kills at once only from right in front") {
    for (int gun = 0; gun <= SNIPER_; gun++) CHECK(shots_to_kill({}, gun, Zone::Head, 3) == 1); // a pellet is no bullet
    for (int gun : {PISTOL_, SMG_, RIFLE_, 3})
        for (float far : {7.0f, 15.0f, 40.0f}) CHECK(shots_to_kill({}, gun, Zone::Head, far) == 2);
    CHECK(shots_to_kill({}, SNIPER_, Zone::Head, 40) == 1); // slow to fire, so it may
}

TEST_CASE("the head stays the best place to hit") {
    for (int gun = 0; gun < GUN_COUNT; gun++) {
        Vitals head, chest;
        CHECK(head.hurt(gun, Zone::Head, 20, 30) > chest.hurt(gun, Zone::Chest, 20, 30));
    }
}

TEST_CASE("every bullet leaves the barrel at 400 m/s") {
    for (const BulletDef &gun : GUNS) CHECK(gun.speed == 400);
}

TEST_CASE("a helmet stops one-shot kills from weak guns only") {
    const Vitals v = wearing(true, Vest::None);
    CHECK(shots_to_kill(v, PISTOL_, Zone::Head, 3) == 2);
    CHECK(shots_to_kill(v, SMG_, Zone::Head, 3) == 2);
    CHECK(shots_to_kill(v, RIFLE_, Zone::Head, 3) == 1);
    CHECK(shots_to_kill(v, RIFLE_, Zone::Head, 10) == 2);
    CHECK(shots_to_kill(v, SMG_, Zone::Head, 10) > shots_to_kill({}, SMG_, Zone::Head, 10));
    CHECK(shots_to_kill(v, SNIPER_, Zone::Head, 40) == 1);
}

TEST_CASE("a vest stops the sniper's one-shot kill to the chest") {
    CHECK(shots_to_kill({}, SNIPER_, Zone::Chest) == 1);
    CHECK(shots_to_kill(wearing(false, Vest::Light), SNIPER_, Zone::Chest) == 2);
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), SNIPER_, Zone::Chest) == 2);
}

TEST_CASE("more armor means more shots, and only where it covers") {
    CHECK(shots_to_kill({}, RIFLE_, Zone::Chest) == 4);
    CHECK(shots_to_kill(wearing(false, Vest::Light), RIFLE_, Zone::Chest) == 4);
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), RIFLE_, Zone::Chest) == 5);
    CHECK(shots_to_kill({}, PISTOL_, Zone::Chest) == 4);
    CHECK(shots_to_kill({}, 3, Zone::Chest) == 4);
    CHECK(shots_to_kill({}, SMG_, Zone::Chest) == 5);
    CHECK(shots_to_kill(wearing(false, Vest::Light), SMG_, Zone::Chest) > 5);
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), SMG_, Zone::Chest) <= 10); // longer fights, not endless ones
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), SMG_, Zone::Chest) > shots_to_kill(wearing(false, Vest::Light), SMG_, Zone::Chest));
    for (Zone zone : {Zone::Arm, Zone::Leg}) CHECK(shots_to_kill(wearing(true, Vest::Heavy), SMG_, zone) == shots_to_kill({}, SMG_, zone));
    CHECK(shots_to_kill({}, RIFLE_, Zone::Leg) > shots_to_kill({}, RIFLE_, Zone::Chest));
}

TEST_CASE("armor wears out") {
    Vitals v = wearing(false, Vest::Light);
    const float first = v.hurt(SMG_, Zone::Chest, 10, 10);
    v.vest = 0;
    CHECK(v.hurt(SMG_, Zone::Chest, 10, 10) > first);
}

TEST_CASE("a bullet tells which part of a person it struck") {
    World w;
    w.set_body(7, person());
    std::vector<Event> hits = shoot(w, RIFLE, 1.65f);
    REQUIRE(hits.size() == 1);
    CHECK(hits[0].body == 7);
    CHECK(hits[0].zone == Zone::Head);
    CHECK(hits[0].damage == doctest::Approx(RIFLE.damage));
    CHECK(hits[0].far == doctest::Approx(9.89).epsilon(0.01));
    CHECK(hits[0].pos.z == doctest::Approx(9.89).epsilon(0.01));
    CHECK(hits[0].ended);
    CHECK(shoot(w, RIFLE, 1.3f).at(0).zone == Zone::Chest);
    CHECK(shoot(w, RIFLE, 2.2f).empty());
    w.remove_body(7);
    CHECK(shoot(w, RIFLE, 1.65f).empty());
}

TEST_CASE("nobody is struck by their own bullet") {
    World w;
    w.set_body(7, {{{0, 1, 0}, {0, 1.8f, 0}, 0.3f, Zone::Chest}});
    CHECK(shoot(w, RIFLE, 1.5f, 7).empty());
    CHECK(shoot(w, RIFLE, 1.5f, 8).size() == 1);
}

TEST_CASE("a wall in front takes the hit or part of it") {
    World w;
    w.set_body(7, person());
    w.add_panel({{2, 0, 5}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Drywall, 64, 48, 0.12f));
    const std::vector<Event> hits = shoot(w, RIFLE, 1.3f);
    REQUIRE(hits.size() == 1);
    CHECK(hits[0].damage == doctest::Approx(RIFLE.damage * tuning::PASS_DAMAGE));
    World solid;
    solid.set_body(7, person());
    solid.add_box({-2, 0, 5}, {2, 3, 5.2f});
    CHECK(shoot(solid, RIFLE, 1.3f).empty());
}

TEST_CASE("only the sniper goes through a person, and hits each once") {
    World w;
    w.set_body(1, person());
    std::vector<BodyPart> behind = person();
    for (BodyPart &part : behind) part.a.z = part.b.z = 12;
    w.set_body(2, behind);
    CHECK(shoot(w, RIFLE, 1.3f).size() == 1);
    const std::vector<Event> hits = shoot(w, SNIPER, 1.3f);
    REQUIRE(hits.size() == 2);
    CHECK(hits[0].body == 1);
    CHECK(hits[1].body == 2);
    CHECK(hits[1].damage < hits[0].damage);
}
