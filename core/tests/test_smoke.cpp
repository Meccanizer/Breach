#include "doctest.h"

#include "core/world.h"

#include <functional>
#include <thread>
#include <algorithm>
#include <chrono>

using namespace core;

namespace {

// A closed room 5 m wide, 2.8 m high and 6 m deep (x -2.5..2.5, z 0..6). Its wall at z = 6 is made of `far`, and behind
// it lies a second room of the same size.
struct Rooms {
    World w;
    uint32_t wall = 0;

    explicit Rooms(Material far = Material::Drywall) {
        w.add_box({-4, -1, -1}, {4, 0, 14});     // floor
        w.add_box({-4, 2.8f, -1}, {4, 4, 14});   // ceiling
        w.add_box({-4, 0, -1}, {-2.5f, 3, 14});  // left
        w.add_box({2.5f, 0, -1}, {4, 3, 14});    // right
        w.add_box({-4, 0, -1}, {4, 3, 0});       // near end
        w.add_box({-4, 0, 12.15f}, {4, 3, 14});  // far end
        const float p = piece_size(far);
        wall = w.add_panel({{2.5f, 0, 6}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(far, int(5 / p), int(2.8f / p) + 1, 0.15f));
    }

    void run(float seconds) {
        for (int i = 0; i < int(seconds / TICK); i++) w.step();
    }
    int beyond() const { // puffs in the second room
        return int(std::count_if(w.smoke().puffs().begin(), w.smoke().puffs().end(), [](const Puff &p) { return p.pos.z > 6.15f; }));
    }
};

BulletDef smokeless(BulletDef gun) { // to look at something else
    gun.smoke = 0;
    return gun;
}

const Vec3 NEAR_END{0, 1.5f, 0.3f}, FAR_END{0, 1.5f, 5.7f};

} // namespace

TEST_CASE("poured smoke fills a room, stays inside and blocks the view") {
    Rooms r;
    CHECK(r.w.smoke_between(NEAR_END, FAR_END) == 0);
    CHECK(r.w.can_see(NEAR_END, FAR_END));
    r.w.pour_smoke({0, 0.1f, 3});
    r.run(4);
    CHECK(r.w.smoke_between(NEAR_END, FAR_END) > 0.93f);
    CHECK_FALSE(r.w.can_see(NEAR_END, FAR_END));
    CHECK_FALSE(r.w.can_see({-2.2f, 1.6f, 0.4f}, {2.2f, 1.6f, 5.6f}));
    float low = 9, high = -9, left = 9, right = -9;
    for (const Puff &p : r.w.smoke().puffs()) {
        CHECK((p.pos.x > -2.5f && p.pos.x < 2.5f && p.pos.y > 0 && p.pos.y < 2.8f && p.pos.z > 0 && p.pos.z < 6));
        low = std::min(low, p.pos.y);
        high = std::max(high, p.pos.y);
        left = std::min(left, p.pos.x);
        right = std::max(right, p.pos.x);
    }
    CHECK(low < 0.8f); // from the floor to the ceiling and from wall to wall
    CHECK(high > 2.0f);
    CHECK(left < -1.6f);
    CHECK(right > 1.6f);
}

TEST_CASE("only a lot of smoke hides someone completely") {
    World w;
    w.puff({0, 1.5f, 3}, {}, Cloud::Smoke, 1.1f, 1, 14);
    for (int i = 0; i < 90; i++) w.step();
    const float one = w.smoke_between(NEAR_END, FAR_END);
    CHECK(one > 0.3f); // a single puff is a haze
    CHECK(one < 0.6f);
    CHECK(w.can_see(NEAR_END, FAR_END));

    Rooms r;
    r.w.pour_smoke({0, 0.1f, 3});
    r.run(5);
    CHECK(r.w.can_see({0, 1.5f, 2.2f}, {0, 1.5f, 3.8f})); // two people close to each other in the middle of the cloud
    CHECK_FALSE(r.w.can_see(NEAR_END, FAR_END));          // but not through all of it
}

TEST_CASE("smoke flows through a hole, never through a wall") {
    Rooms r;
    r.w.pour_smoke({0, 0.1f, 4.5f});
    r.run(5);
    CHECK(r.beyond() == 0);
    // what hides behind the wall does not hide anything on the other side of it
    CHECK(r.w.smoke_between({-2, 1.5f, 6.5f}, {2, 1.5f, 6.5f}) == 0);
    r.w.blast(r.wall, {2.5f, 1.0f}, Blast::Strip, 7);
    r.run(4);
    CHECK(r.beyond() >= 8);
}

TEST_CASE("bullets cut a gap that closes again") {
    Rooms r;
    const Vec3 a{0, 1.5f, 0.5f}, b{0, 1.5f, 5.5f};
    r.w.pour_smoke({0, 0.1f, 3});
    r.run(5);
    const float before = r.w.smoke_between(a, b);
    CHECK_FALSE(r.w.can_see(a, b));
    for (int i = 0; i < 12; i++) {
        r.w.fire(smokeless(RIFLE), a, {0, 0, 1});
        r.run(0.1f);
    }
    CHECK(r.w.smoke_between(a, b) < 0.7f);
    CHECK(r.w.can_see(a, b));
    CHECK_FALSE(r.w.can_see({-2, 1.5f, 0.5f}, {-2, 1.5f, 5.5f})); // only where the bullets went
    r.run(2.5f);
    CHECK(r.w.smoke_between(a, b) > 0.9f * before);
    CHECK_FALSE(r.w.can_see(a, b));
}

TEST_CASE("smoke thins out and disappears") {
    Rooms r;
    r.w.pour_smoke({0, 0.1f, 3});
    r.run(9);
    CHECK_FALSE(r.w.can_see(NEAR_END, FAR_END));
    r.run(13);
    CHECK(r.w.smoke().puffs().empty());
    CHECK(r.w.can_see(NEAR_END, FAR_END));
}

TEST_CASE("an explosion pushes smoke aside") {
    Rooms r(Material::Concrete);
    r.w.pour_smoke({0, 0.1f, 5});
    r.run(4);
    auto near_wall = [&] {
        float sum = 0;
        for (const Puff &p : r.w.smoke().puffs())
            if (p.kind == Cloud::Smoke && (p.pos - Vec3{0, 1, 6}).length() < 1.6f) sum += p.density();
        return sum;
    };
    const float before = near_wall();
    r.w.blast(r.wall, {2.5f, 1.0f}, Blast::Strip, 7);
    r.run(0.3f);
    CHECK(near_wall() < 0.55f * before);
}

TEST_CASE("walls block the view, glass does not, smoke does either way") {
    const Vec3 a{0, 1.5f, 3}, b{0, 1.5f, 9};
    Rooms drywall;
    CHECK_FALSE(drywall.w.can_see(a, b));
    CHECK(drywall.w.smoke_between(a, b) == 0);
    Rooms glass(Material::Glass);
    CHECK(glass.w.can_see(a, b));
    glass.w.pour_smoke({0, 0.1f, 9});
    glass.run(5);
    CHECK_FALSE(glass.w.can_see(a, b));
    CHECK(std::all_of(glass.w.smoke().puffs().begin(), glass.w.smoke().puffs().end(), [](const Puff &p) { return p.pos.z > 6; }));
}

TEST_CASE("shots leave gun smoke and dust in the color of the wall") {
    Rooms r;
    auto count = [&](Cloud kind) {
        const auto &all = r.w.smoke().puffs();
        return std::count_if(all.begin(), all.end(), [&](const Puff &p) { return p.kind == kind; });
    };
    r.w.fire(RIFLE, {0, 1.5f, 1}, {0, 0, 1});
    r.w.step();
    CHECK(count(Cloud::Gun) >= 1);
    r.w.step(); // it needs a second step to get to the wall
    CHECK(count(dust_of(Material::Drywall)) >= 3);
    CHECK(count(dust_of(Material::Brick)) == 0);
    CHECK(r.w.can_see(NEAR_END, FAR_END)); // far too little to hide anyone
    r.run(3);
    CHECK(count(Cloud::Gun) >= 1); // it hangs in the air
    CHECK(count(Cloud::Gun) == int(r.w.smoke().puffs().size()));
    r.run(7);
    CHECK(r.w.smoke().puffs().empty());
}

TEST_CASE("the more is shot out of a wall, the more dust comes out") {
    auto dust_after = [](Material m, auto &&damage) {
        Rooms r(m);
        damage(r);
        r.run(0.1f);
        float volume = 0;
        for (const Puff &p : r.w.smoke().puffs())
            if (p.kind == dust_of(m)) volume += p.strength * p.full * p.full * p.full;
        return volume;
    };
    auto shot = [](const BulletDef &gun) { return [gun](Rooms &r) { r.w.fire(gun, {0, 1.5f, 5}, {0, 0, 1}); r.w.step(); }; };
    const float chip = dust_after(Material::Concrete, shot(RIFLE)); // it only leaves a mark
    const float small = dust_after(Material::Drywall, shot(SMG));
    const float middle = dust_after(Material::Drywall, shot(SNIPER));
    const float strip = dust_after(Material::Drywall, [](Rooms &r) { r.w.blast(r.wall, {2.5f, 1}, Blast::Strip, 3); });
    const float heavy = dust_after(Material::Drywall, [](Rooms &r) { r.w.blast(r.wall, {2.5f, 1}, Blast::Heavy, 3); });
    CHECK(chip > 0);
    CHECK(small > 1.3f * chip);
    CHECK(middle > 1.8f * small);
    CHECK(strip > 8 * middle);
    CHECK(heavy > 1.5f * strip);
}

TEST_CASE("shooting a wall to pieces clouds the view") {
    Rooms r;
    const Vec3 a{0, 1.5f, 2}, b{0, 1.5f, 5.7f};
    for (int i = 0; i < 25; i++) {
        r.w.fire(smokeless(CARBINE), {-0.5f + 0.04f * i, 1.2f + 0.3f * (i % 3), 4}, {0, 0, 1});
        r.run(0.1f);
    }
    CHECK(r.w.smoke_between(a, b) > 0.8f); // the dust adds up
    r.run(7);
    CHECK(r.w.smoke_between(a, b) < 0.05f); // and settles
}

TEST_CASE("firing into one spot hides what is there, a few shots don't") {
    for (Material m : {Material::Brick, Material::Concrete}) {
        Rooms r(m);
        const Vec3 a{0, 1.5f, 2}, b{0, 1.5f, 5.9f};
        for (int i = 0; i < 20; i++) {
            r.w.fire(smokeless(RIFLE), {0.05f * (i % 3), 1.45f + 0.05f * (i % 4), 1}, {0, 0, 1});
            r.run(0.1f);
            if (i == 2) CHECK(r.w.smoke_between(a, b) < 0.7f);
        }
        CHECK(r.w.smoke_between(a, b) > 0.85f);
        r.run(7);
        CHECK(r.w.smoke_between(a, b) < 0.05f);
    }
}

TEST_CASE("gun smoke shoots out ahead and stops a few steps away") {
    for (const BulletDef &gun : GUNS) {
        World w;
        w.fire(gun, {0, 1.5f, 0}, {0, 0, 1}, 0, 5);
        for (int i = 0; i < 6; i++) w.step(); // a tenth of a second
        for (const Puff &p : w.smoke().puffs()) CHECK(p.pos.z > 0.5f);
        for (int i = 0; i < 90; i++) w.step();
        CHECK(!w.smoke().puffs().empty());
        for (const Puff &p : w.smoke().puffs()) {
            CHECK(p.pos.z > 1.3f);
            CHECK(p.pos.z < 3.5f);
            CHECK(std::abs(p.pos.y - 1.5f) < 0.8f);
            CHECK(p.vel.length() < 0.6f);
        }
        CHECK(w.smoke_between({0, 1.5f, -0.6f}, {0, 1.5f, 0.6f}) < 0.05f); // not in the sights
    }
}

TEST_CASE("a few shots are a haze, a magazine or two into one place hide it") {
    const auto hidden = [](const BulletDef &gun, int shots, float per_minute) {
        World w;
        w.add_box({-20, -1, -20}, {20, 0, 20});
        for (int i = 0, tick = 0; i < shots; tick++) {
            if (tick >= i * 3600 / per_minute) w.fire(gun, {0.02f * (i % 4), 1.5f, 0}, {0.03f * (i % 3), 0.02f * (i % 2), 1}, 0.01f, ++i);
            w.step();
        }
        for (int i = 0; i < 30; i++) w.step();
        float sum = 0; // from somebody the shooter fires at
        for (float x : {-0.3f, 0.0f, 0.3f}) sum += w.smoke_between({x, 1.5f, -0.5f}, {0, 1.5f, 12}) / 3;
        return sum;
    };
    MESSAGE("rifle 3: " << hidden(RIFLE, 3, 600) << ", 10: " << hidden(RIFLE, 10, 600) << ", 30: " << hidden(RIFLE, 30, 600) << ", 60: " << hidden(RIFLE, 60, 600)
        << "; pistol 7: " << hidden(PISTOL, 7, 300) << "; UZI 32: " << hidden(SMG, 32, 600) << ", 64: " << hidden(SMG, 64, 600) << "; LMG 100: " << hidden(LMG, 100, 800)
        << "; shotgun 1: " << hidden(SHOTGUN, 1, 70) << ", 6: " << hidden(SHOTGUN, 6, 70) << "; sniper 1: " << hidden(SNIPER, 1, 40));
    CHECK(hidden(RIFLE, 3, 600) < 0.5f);
    CHECK(hidden(RIFLE, 3, 600) > 0.1f);
    CHECK(hidden(RIFLE, 30, 600) > 0.8f);
    CHECK(hidden(RIFLE, 60, 600) > tuning::SMOKE_HIDES);
    CHECK(hidden(LMG, 100, 800) > tuning::SMOKE_HIDES);
    CHECK(hidden(PISTOL, 7, 300) < 0.6f);
    CHECK(hidden(SHOTGUN, 1, 70) > hidden(PISTOL, 1, 70));
}

TEST_CASE("a long fight with many guns keeps the smoke within bounds") {
    World w;
    w.add_box({-20, -1, -20}, {20, 0, 20});
    for (int i = 0; i < 200; i++) {
        const float x = float(i % 10) * 4 - 20, z = float(i / 20) * 4 - 20;
        const bool turned = (i / 10) % 2;
        w.add_panel({{x, 0, z}, turned ? Vec3{0, 0, 1} : Vec3{1, 0, 0}, {0, 1, 0}, turned ? Vec3{-1, 0, 0} : Vec3{0, 0, 1}}, PanelGrid(Material::Concrete, 24, 22, 0.12f));
    }
    size_t most = 0;
    std::vector<double> took;
    for (int i = 0; i < 60 * 40; i++) {
        if (i % 5 == 0)
            for (int k = 0; k < 10; k++) w.fire(LMG, {k * 3 - 15.0f, 1.5f, 0}, {0, 0.1f, 1}, 0, i * 16 + k + 1);
        const auto start = std::chrono::steady_clock::now();
        w.step();
        took.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
        const auto &all = w.smoke().puffs();
        most = std::max(most, size_t(std::count_if(all.begin(), all.end(), [](const Puff &p) { return p.kind == Cloud::Gun; })));
    }
    std::nth_element(took.begin(), took.begin() + took.size() * 19 / 20, took.end());
    MESSAGE("most gun puffs: " << most << ", slow step: " << took[took.size() * 19 / 20] << " ms");
    CHECK(most < 700);
    CHECK(took[took.size() * 19 / 20] < 1.5);
}

TEST_CASE("dust sinks to the floor") {
    World w;
    w.add_box({-4, -1, -4}, {4, 0, 4});
    w.puff({0, 1.5f, 0}, {}, dust_of(Material::Brick), 0.6f, 1, 9);
    w.puff({2, 1.5f, 0}, {}, dust_of(Material::Brick), 0.3f, 1, 9);
    for (int i = 0; i < int(7 / TICK); i++) w.step();
    for (const Puff &p : w.smoke().puffs()) {
        CHECK(p.pos.y < 0.6f);
        CHECK(p.pos.y > 0);
    }
}

TEST_CASE("dust of a thing is raised on request") {
    World w;
    const int box = w.add_solid({{0, 1, 2}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 1, 0.1f}, 0.5f);
    CHECK(w.box_kind(box) == 2);
    w.fire(RIFLE, {0, 1, 0}, {0, 0, 1});
    w.step();
    auto wood = [&] { return std::count_if(w.smoke().puffs().begin(), w.smoke().puffs().end(), [](const Puff &p) { return p.kind == dust_of(Material::Wood); }); };
    CHECK(wood() == 0);
    w.dust({0, 1, 1.95f}, {0, 0, -1}, Material::Wood, 0);
    CHECK(wood() >= 3);
}

TEST_CASE("the dust of an explosion hides the hole for a few seconds") {
    Rooms r(Material::Brick);
    r.w.blast(r.wall, {2.5f, 1.0f}, Blast::Heavy, 7);
    r.run(0.7f);
    const Vec3 a{0, 1.3f, 3}, b{0, 1.3f, 9};
    CHECK_FALSE(r.w.can_see(a, b));
    r.run(1.3f);
    CHECK_FALSE(r.w.can_see(a, b));
    r.run(4.7f);
    CHECK(r.w.smoke_between(a, b) < 0.1f);
}

TEST_CASE("a thrown can bounces, lies on the floor and pours") {
    Rooms r;
    r.w.throw_can({0, 1.5f, 1}, {0.5f, 2, 4});
    r.run(0.5f);
    CHECK(r.w.smoke().puffs().empty()); // the fuse still burns
    r.run(3);
    REQUIRE(r.w.cans().size() == 1);
    const Can &can = r.w.cans()[0];
    CHECK(can.pos.y == doctest::Approx(CAN_RADIUS).epsilon(0.5));
    CHECK((can.pos.z > 1.5f && can.pos.z < 6));
    CHECK(can.vel.length() < 0.05f);
    CHECK(r.w.smoke().puffs().size() > 30);
    r.run(30);
    CHECK(r.w.cans().empty());
}

TEST_CASE("smoke is lit by the lamps it can see") {
    Rooms r;
    r.w.light_smoke({0.05f, 0.05f, 0.05f}, {{{0, 2.5f, 3}, {1, 0.8f, 0.5f}, 6, false}});
    r.w.puff({0, 1.8f, 3}, {}, Cloud::Smoke, 0.4f, 0.5f, 5);
    r.w.puff({0, 1.8f, 9}, {}, Cloud::Smoke, 0.4f, 0.5f, 5); // in the other room
    r.run(1);
    REQUIRE(r.w.smoke().puffs().size() == 2);
    const Vec3 lit = r.w.smoke().puffs()[0].light, dark = r.w.smoke().puffs()[1].light;
    CHECK(lit.x > 0.3f);
    CHECK(lit.x > lit.z);
    CHECK(dark.x == doctest::Approx(0.05f));
}

TEST_CASE("smoke is bright under the open sky and not under a roof") {
    World w;
    w.add_box({-3, 3, -3}, {3, 3.2f, 3});
    w.light_smoke({0.1f, 0.1f, 0.1f}, {{{0, 2, 0}, {1, 1, 1}, 0.1f, false}});
    w.puff({0, 1.5f, 0}, {}, Cloud::Gun, 0.6f, 0.5f, 5);
    w.puff({9, 1.5f, 0}, {}, Cloud::Gun, 0.6f, 0.5f, 5);
    for (int i = 0; i < 60; i++) w.step();
    REQUIRE(w.smoke().puffs().size() == 2);
    CHECK(w.smoke().puffs()[0].light.x == doctest::Approx(0.1f));
    CHECK(w.smoke().puffs()[1].light.x > 0.45f);
}

TEST_CASE("the same smoke happens on every machine") {
    Rooms a, b;
    for (Rooms *r : {&a, &b}) {
        r->w.pour_smoke({0.4f, 0.1f, 3});
        r->run(1);
        r->w.fire(RIFLE, {0, 1.5f, 1}, {0, 0, 1});
        r->w.blast(r->wall, {2, 1}, Blast::Strip, 3);
        r->run(2);
    }
    REQUIRE(a.w.smoke().puffs().size() == b.w.smoke().puffs().size());
    for (size_t i = 0; i < a.w.smoke().puffs().size(); i++) CHECK((a.w.smoke().puffs()[i].pos - b.w.smoke().puffs()[i].pos).length() == 0);
}

TEST_CASE("dust and loose pieces do the same with any number of workers") {
    Rooms alone, many;
    many.w.use_workers([](int parts, const std::function<void(int)> &do_part) {
        std::vector<std::thread> threads;
        for (int i = 0; i < parts; i++) threads.emplace_back(do_part, i);
        for (std::thread &one : threads) one.join();
    });
    for (Rooms *r : {&alone, &many}) {
        r->w.pour_smoke({0.4f, 0.1f, 3});
        for (int i = 0; i < 900; i++) {
            Bit b;
            b.form = i % 3 ? Form::Grit : Form::Chunk;
            b.pos = {0.3f * (i % 7) - 1, 1.5f, 2 + 0.2f * (i % 11)};
            b.vel = {float(i % 5) - 2, float(i % 4), float(i % 9) - 4};
            b.life = 0.2f + 0.01f * (i % 200);
            r->w.throw_bit(b);
        }
        r->w.blast(r->wall, {2, 1}, Blast::Strip, 3);
        r->run(1);
    }
    REQUIRE(alone.w.smoke().puffs().size() == many.w.smoke().puffs().size());
    REQUIRE(alone.w.bits().small().size() == many.w.bits().small().size());
    REQUIRE(alone.w.bits().small().size() > 200);
    for (size_t i = 0; i < alone.w.smoke().puffs().size(); i++) CHECK((alone.w.smoke().puffs()[i].pos - many.w.smoke().puffs()[i].pos).length() == 0);
    for (size_t i = 0; i < alone.w.bits().small().size(); i++) CHECK((alone.w.bits().small()[i].pos - many.w.bits().small()[i].pos).length() == 0);
}

TEST_CASE("there is a limit, and thick smoke outlives small clouds") {
    World w;
    for (int i = 0; i < 100; i++) w.puff({float(i), 0, 0}, {}, Cloud::Smoke, 1, 1, 10);
    for (int i = 0; i < 3000; i++) w.puff({float(i % 50), 5, 0}, {}, Cloud::Gun, 0.2f, 0.4f, 5);
    const auto &all = w.smoke().puffs();
    CHECK(all.size() == Smoke::MOST);
    CHECK(std::count_if(all.begin(), all.end(), [](const Puff &p) { return p.kind == Cloud::Smoke; }) == 100);
}

TEST_CASE("1000 puffs among 200 walls are quick") {
    double slow = 1e9;
    for (int round = 0; round < 3 && slow >= 0.75; round++) { // again if other programs were in the way
        World w;
        w.add_box({-20, -1, -20}, {20, 0, 20});
        w.add_box({-20, 2.8f, -20}, {20, 4, 20});
        for (int i = 0; i < 200; i++) {
            const float x = float(i % 10) * 4 - 20, z = float(i / 20) * 4 - 20;
            const bool turned = (i / 10) % 2;
            w.add_panel({{x, 0, z}, turned ? Vec3{0, 0, 1} : Vec3{1, 0, 0}, {0, 1, 0}, turned ? Vec3{-1, 0, 0} : Vec3{0, 0, 1}}, PanelGrid(Material::Drywall, 48, 44, 0.12f));
        }
        w.light_smoke({}, {{{0, 2.5f, 0}, {1, 1, 1}, 8, false}, {{8, 2.5f, 8}, {1, 1, 1}, 8, false}, {{-0.5f, 0.7f, 0.2f}, {1, 1, 1}, 0, true}});
        for (int i = 0; i < 12; i++) w.pour_smoke({float(i % 4) * 8 - 13, 0.1f, float(i / 4) * 8 - 9});
        std::vector<double> took;
        for (int i = 0; i < 300; i++) {
            const auto start = std::chrono::steady_clock::now();
            w.step();
            took.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
        }
        std::nth_element(took.begin() + 150, took.begin() + 285, took.end());
        slow = std::min(slow, took[285]);
        CHECK(w.smoke().puffs().size() > 950);
    }
    MESSAGE("slow step: " << slow << " ms");
    CHECK(slow < 0.75); // 0.40 on an idle Ryzen 9800X3D, 0.56 while Blender renders beside it
}
