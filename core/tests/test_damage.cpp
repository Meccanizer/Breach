#include "doctest.h"

#include "core/damage.h"
#include "core/world.h"

using namespace core;

namespace {

constexpr int PISTOL_ = 0, SMG_ = 1, RIFLE_ = 2, SNIPER_ = 4, GLOCK_ = 6, DEAGLE_ = 7, MP5_ = 8, DMR_ = 9, LMG_ = 10;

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

TEST_CASE("precise guns shoot fast and kill far away, small ones are for close up") {
    for (int small : {PISTOL_, SMG_, 5, GLOCK_, MP5_, 13}) {
        for (int large : {RIFLE_, 3, SNIPER_, DMR_, LMG_, 12, 14}) {
            CHECK(GUNS[small].speed < 0.6f * GUNS[large].speed);
            CHECK(GUNS[small].half_at < GUNS[large].full_to + 15);
        }
    }
    for (int gun = 0; gun < GUN_COUNT; gun++) CHECK(GUNS[gun].speed <= GUNS[SNIPER_].speed);
    CHECK(damage_at(SNIPER, 75) * ZONE_SHARE[int(Zone::Chest)] > 100); // one shot, across the map
    CHECK(damage_at(DEAGLE, 15) > damage_at(PISTOL, 15));
    CHECK(DEAGLE.damage > RIFLE.damage);
    CHECK(damage_at(RPK, 50) > damage_at(RIFLE, 50));
    CHECK(damage_at(BIZON, 5) < damage_at(MP5, 5));
    CHECK(damage_at(G36C, 30) < damage_at(CARBINE, 30));
}

// At 1000 m/s it covers 17 m in a step: nothing on the way may be skipped.
TEST_CASE("the fastest bullet misses nobody and no thin wall") {
    for (float z = 3; z < 60; z += 1.37f) {
        World w;
        w.set_body(7, {{{0, 1.0f, z}, {0, 1.4f, z}, 0.1f, Zone::Chest}});
        w.fire(SNIPER, {0, 1.2f, 0}, {0, 0, 1});
        for (int i = 0; i < 10; i++) w.step();
        int hits = 0;
        for (const Event &e : w.take_events()) hits += e.type == Event::BodyHit;
        CHECK(hits == 1);
        World wall;
        wall.add_panel({{1, 0, z}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Glass, 32, 32, 0.01f));
        wall.fire(SNIPER, {0, 1.2f, 0}, {0, 0, 1}, 0.01f);
        for (int i = 0; i < 10; i++) wall.step();
        CHECK(wall.panel(1).missing() > 0);
    }
}

TEST_CASE("a helmet stops one-shot kills from weak guns only") {
    const Vitals v = wearing(true, Vest::None);
    CHECK(shots_to_kill(v, GLOCK_, Zone::Head, 3) == 2);
    CHECK(shots_to_kill(v, PISTOL_, Zone::Head, 3) == 1); // .45, and only right in front
    CHECK(shots_to_kill(v, PISTOL_, Zone::Head, 10) == 2);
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
    CHECK(shots_to_kill({}, RIFLE_, Zone::Chest) == 3);
    CHECK(shots_to_kill(wearing(false, Vest::Light), RIFLE_, Zone::Chest) == 4);
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), RIFLE_, Zone::Chest) == 4);
    CHECK(shots_to_kill({}, PISTOL_, Zone::Chest) == 3);
    CHECK(shots_to_kill({}, 3, Zone::Chest) == 4);
    CHECK(shots_to_kill({}, SMG_, Zone::Chest) == 5);
    CHECK(shots_to_kill(wearing(false, Vest::Light), SMG_, Zone::Chest) == 7);
    CHECK(shots_to_kill(wearing(false, Vest::Heavy), SMG_, Zone::Chest) == 9); // longer fights, not endless ones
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

TEST_CASE("only a protected headshot consumes a helmet and a replacement works") {
    Vitals v = wearing(true, Vest::Heavy);
    v.hurt(PISTOL_, Zone::Head, 0, 10, 2);
    v.hurt(PISTOL_, Zone::Arm, 1, 10, 3);
    v.hurt(PISTOL_, Zone::Chest, 1, 10, 4);
    v.hurt(-1, Zone::Head, 1, 0);
    CHECK(v.helmet == HELMET.lasts);
    const float vest = v.vest;
    const float cost = v.hurt(PISTOL_, Zone::Head, 10, 10, 5);
    CHECK(cost == doctest::Approx(8.8));
    CHECK(v.helmet == 0);
    CHECK_FALSE(v.helmet_protects(6));
    CHECK(v.hurt(PISTOL_, Zone::Head, 10, 10, 6) == doctest::Approx(22));
    v.wear_helmet();
    CHECK(v.hurt(PISTOL_, Zone::Head, 10, 10, 7) == doctest::Approx(cost));
    CHECK(v.helmet == 0);
    CHECK(v.vest == vest);
    Vitals fatal = wearing(true, Vest::None);
    fatal.hurt(SNIPER_, Zone::Head, SNIPER.damage, 10);
    CHECK(fatal.dead());
    CHECK(fatal.helmet == 0);
}

TEST_CASE("one shell shares one helmet budget even across ticks and repeated spread seeds") {
    World w;
    w.set_body(7, {{{0, 1, 2}, {0, 1, 2}, 0.2f, Zone::Head}});
    auto shell = [&]() { return w.fire(SHOTGUN, {0, 1, 0}, {0, 0, 1}, 0.012f, 5, 1, 5); };
    const auto first = shell(), next = shell();
    REQUIRE(first != next);
    w.step();
    Vitals v = wearing(true, Vest::None);
    v.health = 2000; // observe the full absorption cap even past a normal lethal hit
    int count = 0;
    for (const Event &hit : w.take_events()) {
        if (hit.type != Event::BodyHit) continue;
        CHECK(hit.shot == (count < 8 ? first : next));
        v.hurt(hit.gun, hit.zone, hit.damage, hit.far, hit.shot);
        CHECK(v.helmet == 0);
        count++;
    }
    REQUIRE(count == 16);
    CHECK(v.health == doctest::Approx(2000 - 16 * SHOTGUN.damage * HEAD_CLOSE + HELMET.lasts));

    Vitals partial = wearing(true, Vest::None);
    const float one = partial.hurt(5, Zone::Head, 5, 8, first);
    CHECK(one > 0);
    CHECK(partial.helmet == 0);
    CHECK(partial.helmet_protects(first));
    CHECK_FALSE(partial.helmet_protects(next));
    CHECK(partial.hurt(5, Zone::Head, 5, 8, next) == doctest::Approx(11));
    CHECK(partial.hurt(5, Zone::Head, 5, 8, first) == doctest::Approx(one));
}

TEST_CASE("a raised arm screens neither the torso nor its vest, but cover still does") {
    World w;
    const BodyPart arm{{0, 1, 9.5f}, {0, 1.5f, 9.5f}, 0.06f, Zone::Arm};
    w.set_body(7, {arm});
    CHECK(shoot(w, RIFLE, 1.3f).at(0).zone == Zone::Arm);
    auto parts = person();
    parts.push_back(arm);
    w.set_body(7, parts);
    const auto hits = shoot(w, RIFLE, 1.3f);
    REQUIRE(hits.size() == 1);
    CHECK(hits[0].zone == Zone::Chest);
    w.add_box({-1, 0, 9.6f}, {1, 2, 9.7f});
    CHECK(shoot(w, RIFLE, 1.3f).at(0).zone == Zone::Arm);
}

TEST_CASE("body rewind is per projectile, bounded, and never rewinds cover or resurrects bodies") {
    World w;
    const auto place = [&](float x) {
        w.set_body(7, {{{x, 1, 3}, {x, 1.5f, 3}, 0.18f, Zone::Chest}});
    };
    for (int i = -13; i < 0; i++) {
        place(i == -12 ? 0 : 1);
        w.step();
    }
    place(1);
    bool blocked = false;
    SUBCASE("live and delayed shooters in the same tick") {
        w.fire(PISTOL, {0, 1.2f, 0}, {0, 0, 1}, 0, 1, 1, 0);
    }
    SUBCASE("solid cover") { blocked = true; w.add_box({-1, 0, 1}, {1, 2, 2}); }
    SUBCASE("removed body") { blocked = true; w.remove_body(7); }
    // Check both the upper bound and whether later steps advance the history.
    const auto shoot_delayed = [&]() {
        w.fire(PISTOL, {0, 1.2f, 0}, {0, 0, 1}, 0, 1, 2, 0, 99);
        w.step();
        int hits = 0;
        for (auto &e : w.take_events()) {
            if (e.type != Event::BodyHit) continue;
            CHECK(e.owner == 2);
            hits++;
        }
        return hits;
    };
    CHECK(shoot_delayed() == int(!blocked));
    CHECK(shoot_delayed() == 0);
}

TEST_CASE("a sniper crossing overlapping capsules hits each person only once") {
    World w;
    w.set_body(1, person());
    w.set_body(2, person());
    const auto hits = shoot(w, SNIPER, 1.3f);
    REQUIRE(hits.size() == 2);
    CHECK(hits[0].body != hits[1].body);
}
