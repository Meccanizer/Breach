#include "doctest.h"

#include "core/world.h"

#include <algorithm>

using namespace core;

namespace {

// A shut door across the way, one meter ahead, with a padlock or with planks in front of it.
struct Barred {
    World w;
    uint32_t door;
    std::vector<uint32_t> planks;

    explicit Barred(bool locked, bool boarded = false) {
        door = w.add_panel({{0.5f, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
        w.hang(door, false);
        if (boarded)
            for (float low : {0.375f, 0.9375f, 1.5f}) planks.push_back(w.add_panel({{0.625f, low, 0.95f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 20, 3, 0.03f)));
        w.bar_doors({door}, planks, locked, LOCK);
    }
    void run(int ticks = 30) {
        for (int i = 0; i < ticks; i++) w.step();
    }
    bool stands(int plank) { return w.panel(planks[plank]).solid_count() > 0; }
    int count(Event::Type type) {
        const auto events = w.take_events();
        return int(std::count_if(events.begin(), events.end(), [&](const Event &e) { return e.type == type; }));
    }
    static constexpr Vec3 LOCK{-0.4f, 1.1f, 1.025f};
};

const Vec3 AHEAD{0, 0, 1};

} // namespace

TEST_CASE("a locked door doesn't open until its lock is smashed: once with the butt, twice with the fist") {
    for (const BlowDef &blow : {BUTT, FIST}) {
        Barred b(true);
        CHECK(b.w.is_locked(b.door));
        b.w.use_door(b.door, {0, 1, 0});
        CHECK(b.w.door_target(b.door) == 0);
        int blows = 0;
        while (b.w.is_locked(b.door) && blows < 9) {
            b.w.blow({-0.3f, 1.2f, 0}, AHEAD, blow, 1); // near it is enough
            blows++;
        }
        CHECK(blows == (blow.kind == BUTT.kind ? 1 : 2));
        CHECK(b.count(Event::LockBroken) == 1);
        CHECK(b.w.door_target(b.door) == 0); // somebody still has to open it
        b.w.use_door(b.door, {0, 1, 0});
        CHECK(b.w.door_target(b.door) != 0);
    }
}

TEST_CASE("a blow far from the lock leaves it, until the door gives way") {
    Barred b(true);
    b.w.blow({0.3f, 0.5f, 0}, AHEAD, BUTT, 1);
    CHECK(b.w.is_locked(b.door));
    b.w.blow({0.3f, 0.5f, 0}, AHEAD, BUTT, 1);
    b.w.blow({0.3f, 0.5f, 0}, AHEAD, BUTT, 1);
    CHECK_FALSE(b.w.is_locked(b.door));
    CHECK(b.w.door_target(b.door) != 0);
}

TEST_CASE("a shot into the lock smashes it, from either side, one beside it doesn't") {
    Barred front(true), back(true), beside(true);
    front.w.fire(GUNS[1], {-0.4f, 1.1f, -3}, AHEAD);
    back.w.fire(GUNS[1], {-0.4f, 1.1f, 4}, {0, 0, -1});
    beside.w.fire(GUNS[1], {-0.1f, 1.1f, -3}, AHEAD);
    front.run();
    back.run();
    beside.run();
    CHECK_FALSE(front.w.is_barred(front.door));
    CHECK_FALSE(back.w.is_barred(back.door));
    CHECK(beside.w.is_barred(beside.door));
}

TEST_CASE("one hit with the butt breaks a whole board, and the door opens once all are gone") {
    Barred b(false, true);
    CHECK_FALSE(b.w.is_locked(b.door));
    for (int i = 0; i < 3; i++) {
        CHECK(b.w.is_barred(b.door));
        b.w.use_door(b.door, {0, 1, 0});
        CHECK(b.w.door_target(b.door) == 0);
        b.w.blow({0.2f, 0.47f + 0.5625f * i, 0}, AHEAD, BUTT, 1);
        CHECK_FALSE(b.stands(i));
    }
    CHECK(b.count(Event::BoardBroke) == 3);
    b.w.use_door(b.door, {0, 1, 0});
    CHECK(b.w.door_target(b.door) != 0);
}

TEST_CASE("a board that is shot through falls, one with a hole in it holds") {
    Barred b(false, true);
    b.w.panel(b.planks[1]).remove(10, 1);
    b.w.fire(GUNS[1], {-0.6f, 1.03f, -3}, AHEAD); // past its end
    b.run();
    CHECK(b.stands(1));
    for (int i = 0; i < 3; i++) b.w.fire(GUNS[1], {0, 0.97f + 0.0625f * i, -3}, AHEAD);
    b.run();
    CHECK_FALSE(b.stands(1));
    CHECK(b.stands(0));
    CHECK(b.stands(2));
}

TEST_CASE("a charge takes the lock and the boards along, on the door or on a board") {
    for (Blast kind : {Blast::Strip, Blast::Heavy}) {
        for (int on = 0; on < 2; on++) {
            Barred b(true, true);
            const int whole = b.w.panel(b.door).solid_count();
            b.w.blast(on ? b.planks[1] : b.door, {0.6f, on ? 0.1f : 1.0f}, kind, 5);
            CHECK(b.w.panel(b.door).solid_count() < whole);
            CHECK_FALSE(b.w.is_barred(b.door));
            for (int i = 0; i < 3; i++) CHECK_FALSE(b.stands(i));
        }
    }
}

TEST_CASE("a shotgun that bursts the door leaves nothing across it") {
    Barred b(true, true);
    CHECK(b.w.hurt_door(b.door, 1, {0, 1, 1}, AHEAD));
    CHECK_FALSE(b.w.is_barred(b.door));
    CHECK_FALSE(b.stands(0));
}

TEST_CASE("the shotgun reaches a door through the boards in front of it") {
    Barred b(false, true);
    b.w.fire(GUNS[5], {0, 1.03f, -1}, AHEAD, 0, 3);
    b.run();
    CHECK(b.w.door_target(b.door) != 0);
}

TEST_CASE("one lock holds both leaves of a double door") {
    World w;
    const uint32_t left = w.add_panel({{1, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    const uint32_t right = w.add_panel({{0, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 16, 32, 0.05f));
    w.hang(left, false);
    w.hang(right, true);
    w.bar_doors({left, right}, {}, true, {0, 1.1f, 1.025f});
    CHECK(w.is_barred(left));
    CHECK(w.is_barred(right));
    w.blow({0.1f, 1.1f, 0}, AHEAD, BUTT, 1);
    CHECK_FALSE(w.is_barred(left));
    CHECK_FALSE(w.is_barred(right));
}

TEST_CASE("a guest's world breaks locks and boards only when the host says so") {
    Barred host(true, true), guest(true, true);
    host.w.lead();
    guest.w.follow();
    for (Barred *one : {&host, &guest}) {
        one->w.blow({0.2f, 1.03f, 0}, AHEAD, BUTT, 1);
        one->w.fire(GUNS[1], {-0.4f, 1.3f, -3}, AHEAD);
        one->w.blow({-0.4f, 1.3f, 0}, AHEAD, BUTT, 1);
        one->run();
    }
    CHECK(guest.w.is_locked(guest.door));
    CHECK(guest.stands(1));
    CHECK_FALSE(host.w.is_locked(host.door));
    guest.w.take_events();
    for (const Change &c : host.w.take_changes()) guest.w.apply(c);
    CHECK_FALSE(guest.w.is_locked(guest.door));
    CHECK_FALSE(guest.stands(1));
    CHECK(guest.stands(0));
    CHECK(guest.w.is_barred(guest.door));
    const auto events = guest.w.take_events();
    CHECK(std::count_if(events.begin(), events.end(), [](const Event &e) { return e.type == Event::BoardBroke; }) == 1);
    host.w.blast(host.door, {0.5f, 1}, Blast::Strip, 4);
    for (const Change &c : host.w.take_changes()) guest.w.apply(c);
    CHECK_FALSE(guest.w.is_barred(guest.door));
}

TEST_CASE("a door that breaks apart takes its lock and its boards along") {
    Barred b(true, true);
    for (int i = 0; i < 400 && b.w.panel(b.door).solid_count(); i++)
        b.w.strike(b.door, {-0.4f + 0.8f * float(i * 7 % 11) / 10, 0.2f + 1.6f * float(i * 5 % 13) / 12, 1}, AHEAD, 900);
    CHECK(b.w.panel(b.door).solid_count() == 0);
    CHECK_FALSE(b.w.is_barred(b.door));
    for (int i = 0; i < 3; i++) CHECK_FALSE(b.stands(i));
}
