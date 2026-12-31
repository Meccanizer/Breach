#include "doctest.h"

#include "core/world.h"

using namespace core;

namespace {

// A wall across the way, within melee reach.
uint32_t wall(World &w, Material material, float thick = 0.05f) {
    return w.add_panel({{1, 0, 1.8f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(material, 32, 32, thick));
}

const Vec3 EYE{0, 0.8f, 0}, AHEAD{0, 0, 1};

int broken(Material material, const BlowDef &blow) {
    World w;
    const uint32_t id = wall(w, material);
    const int whole = w.panel(id).solid_count();
    CHECK(w.blow(EYE, AHEAD, blow, 1).landed);
    return whole - w.panel(id).solid_count();
}

} // namespace

TEST_CASE("a fist goes through drywall and glass, a gun butt through wood as well, neither through brick") {
    CHECK(broken(Material::Drywall, FIST) >= 8);
    CHECK(broken(Material::Glass, FIST) > 0);
    CHECK(broken(Material::Wood, FIST) == 0);
    CHECK(broken(Material::Wood, BUTT) > 0);
    CHECK(broken(Material::Drywall, BUTT) > broken(Material::Drywall, FIST));
    CHECK(broken(Material::Brick, BUTT) == 0);
    CHECK(broken(Material::Concrete, BUTT) == 0);
}

TEST_CASE("blows break a door open: three with the butt, five with the fist") {
    for (const BlowDef &blow : {BUTT, FIST}) {
        World w;
        const uint32_t id = w.add_panel({{0.5f, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
        w.hang(id, false);
        int count = 0;
        while (w.door_target(id) == 0 && count < 20) {
            w.blow(EYE, AHEAD, blow, 1);
            count++;
        }
        CHECK(count == (blow.kind == BUTT.kind ? 3 : 5));
        CHECK(w.door_target(id) < 0); // away from who strikes it
    }
}

TEST_CASE("a blow strikes the person in front within reach, but not who gives it") {
    World w;
    w.set_body(1, {{{0, 0.8f, 0}, {0, 0.9f, 0}, 0.2f, Zone::Head}});
    w.set_body(7, {{{0, 0.5f, 1.8f}, {0, 1.0f, 1.8f}, 0.2f, Zone::Chest}});
    CHECK(w.blow(EYE, AHEAD, BUTT, 1).landed);
    const auto events = w.take_events();
    REQUIRE(events.size() == 1);
    CHECK(events[0].type == Event::BodyHit);
    CHECK(events[0].body == 7);
    CHECK(events[0].owner == 1);
    CHECK(events[0].gun == BUTT.kind);
    CHECK(events[0].damage == BUTT.damage);
    CHECK_FALSE(w.blow({0, 0.8f, -0.5f}, AHEAD, BUTT, 1).landed);
    CHECK_FALSE(w.blow(EYE, {0, 0, -1}, BUTT, 1).landed);
}

TEST_CASE("one doesn't have to aim exactly") {
    World w;
    w.set_body(7, {{{0.3f, 0.8f, 1}, {0.3f, 0.8f, 1}, 0.2f, Zone::Chest}});
    CHECK(w.blow(EYE, AHEAD, FIST, 1).landed);
}

TEST_CASE("preparation melee breaks glass but cannot queue a hit on a player") {
    World w;
    const auto glass = wall(w, Material::Glass);
    const int whole = w.panel(glass).solid_count();
    w.set_body(7, {{{0, 0.5f, 1}, {0, 1.0f, 1}, 0.2f, Zone::Chest}});
    CHECK_FALSE(w.blow(EYE, AHEAD, FIST, 1, false).landed);
    CHECK(w.take_events().empty());
    CHECK(w.panel(glass).solid_count() == whole);
    w.set_body(7, {});
    CHECK(w.blow(EYE, AHEAD, FIST, 1, false).panel == glass);
    CHECK(w.panel(glass).solid_count() < whole);
}

TEST_CASE("a blow to the head kills only who is hurt already") {
    Vitals v;
    v.hurt(BUTT.kind, Zone::Head, BUTT.damage, CLOSE_UNTIL);
    CHECK_FALSE(v.dead());
    v.hurt(BUTT.kind, Zone::Head, BUTT.damage, CLOSE_UNTIL);
    CHECK(v.dead());
    Vitals helmet;
    helmet.wear_helmet();
    CHECK(helmet.hurt(FIST.kind, Zone::Head, FIST.damage, CLOSE_UNTIL) < 15);
}

TEST_CASE("on a follower a blow changes no wall") {
    World w;
    const uint32_t id = wall(w, Material::Drywall);
    const int whole = w.panel(id).solid_count();
    w.follow();
    w.blow(EYE, AHEAD, BUTT, 1);
    CHECK(w.panel(id).solid_count() == whole);
}
