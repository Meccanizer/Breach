#include "doctest.h"

#include "core/world.h"

#include <algorithm>
#include <chrono>
#include <random>

using namespace core;

namespace {

// Fixed numbers, so tuning the real weapons never breaks these tests.
constexpr BulletDef ROUND{35, 40, 1.5f, 0.0018f, 20, 45, 80, 0.07f, false, 1, 0, 0, 0}; // and without smoke

const Vec3 START{0.05f, 1.5f, 0};
const Vec3 FORWARD{0, 0, 1};

// 4 m wide, 3 m tall, facing the shooter at z = 0.
uint32_t wall(World &w, Material m, float z, float center_x = 0) {
    const float p = piece_size(m);
    return w.add_panel({{center_x + 2, 0, z}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(m, int(4 / p), int(3 / p), m == Material::Brick ? 0.25f : 0.12f));
}

void run(World &w, int steps) {
    for (int i = 0; i < steps; i++) w.step();
}

int count(const std::vector<Event> &events, Event::Type type) {
    return int(std::count_if(events.begin(), events.end(), [&](const Event &e) { return e.type == type; }));
}

} // namespace

TEST_CASE("free flight slows and drops") {
    World w;
    w.fire(ROUND, {0, 100, 0}, FORWARD);
    run(w, 60);
    REQUIRE(w.bullets().size() == 1);
    const Bullet &b = w.bullets()[0];
    CHECK(b.vel.z == doctest::Approx(32.9).epsilon(0.01)); // 6% slower after a second
    CHECK(b.pos.y == doctest::Approx(99.25).epsilon(0.001));
    CHECK(b.pos.z == doctest::Approx(33.9).epsilon(0.02));
    CHECK(b.travelled == doctest::Approx(33.9).epsilon(0.02));
}

TEST_CASE("air slows a bullet along an exponential curve") {
    World w;
    w.fire(RIFLE, {0, 100, 0}, FORWARD);
    float last_speed = RIFLE.speed, last_at = 0, last_loss = 1e9f;
    for (int i = 0; i < 12; i++) {
        w.step();
        const Bullet &b = w.bullets()[0];
        const float speed = b.vel.length();
        CHECK(speed == doctest::Approx(RIFLE.speed * std::exp(-RIFLE.drag * b.travelled)).epsilon(0.01));
        CHECK(last_speed - speed < last_loss); // steepest right after the shot
        CHECK(b.pos.z > last_at);
        last_loss = last_speed - speed;
        last_speed = speed;
        last_at = b.pos.z;
    }
}

TEST_CASE("guns are fast up close and fade at their own pace") {
    auto speed_at = [](const BulletDef &gun, float meters) { return gun.speed * std::exp(-gun.drag * meters); };
    CHECK(speed_at(RIFLE, 5) > 500);
    CHECK(speed_at(SMG, 5) > 220);
    CHECK(speed_at(SMG, 30) / SMG.speed < speed_at(RIFLE, 30) / RIFLE.speed);
    CHECK(speed_at(RIFLE, 30) / RIFLE.speed < speed_at(SNIPER, 30) / SNIPER.speed);
}

TEST_CASE("a stray bullet starts straight and drifts off course as it flies") {
    constexpr float STRAY = 0.08f; // meters off after 10 m, at most
    float worst_at_5 = 0, worst_at_10 = 0, left = 0, right = 0, off_at_15 = 0, off_at_30 = 0;
    for (int i = 0; i < 60; i++) {
        World w;
        for (int k = 0; k < i; k++) w.fire(ROUND, {500, 0, 0}, FORWARD); // so each one gets another number
        const uint32_t id = w.fire(ROUND, {0, 100, 0}, FORWARD, STRAY);
        for (int step = 0; step < 62; step++) {
            w.step();
            for (const Bullet &b : w.bullets()) {
                if (b.id != id) continue;
                const float dropped = 100 - ROUND.drop * b.age * b.age / 2;
                const float off = Vec3{b.pos.x, b.pos.y - dropped, 0}.length();
                if (b.pos.z < 5) worst_at_5 = std::max(worst_at_5, off);
                if (b.pos.z < 10) worst_at_10 = std::max(worst_at_10, off);
                if (b.pos.z < 15) off_at_15 = std::max(off_at_15, off);
                if (b.pos.z < 30) off_at_30 = std::max(off_at_30, off);
                if (b.pos.z > 29) (b.pos.x < 0 ? left : right) += 1;
            }
        }
    }
    CHECK(worst_at_5 < 0.022f);
    CHECK(worst_at_10 < 0.085f);
    CHECK(worst_at_10 > 0.05f);
    CHECK(off_at_30 / off_at_15 == doctest::Approx(4).epsilon(0.15)); // it grows with the square of the distance
    CHECK(std::min(left, right) > 0.25f * std::max(left, right));

    World exact;
    exact.fire(ROUND, {0, 100, 0}, FORWARD, 0);
    run(exact, 50);
    CHECK(exact.bullets()[0].pos.x == 0);
}

TEST_CASE("spent bullets are taken away") {
    World w;
    w.fire(PISTOL, {0, 1000, 0}, FORWARD);
    float far = 0;
    for (int i = 0; i < 200 && !w.bullets().empty(); i++) {
        far = w.bullets()[0].travelled;
        w.step();
    }
    CHECK(w.bullets().empty());
    CHECK(far > 40);
    CHECK(far < 80); // too slow long before its time is up
    CHECK(count(w.take_events(), Event::Expired) == 1);
}

TEST_CASE("aim direction does not need to be normalized") {
    World w;
    w.fire(ROUND, {0, 100, 0}, {0, 0, 50});
    CHECK(w.bullets()[0].vel.length() == doctest::Approx(35));
}

TEST_CASE("damage fades with distance") {
    CHECK(damage_at(ROUND, 0) == doctest::Approx(40));
    CHECK(damage_at(ROUND, 20) == doctest::Approx(40));
    CHECK(damage_at(ROUND, 32.5f) == doctest::Approx(30));
    CHECK(damage_at(ROUND, 45) == doctest::Approx(20));
    CHECK(damage_at(ROUND, 90) == doctest::Approx(20));
}

TEST_CASE("goes through drywall at half power and never skips it") {
    World w;
    uint32_t id = wall(w, Material::Drywall, 10);
    w.fire(ROUND, START, FORWARD);
    run(w, 30);
    auto events = w.take_events();
    CHECK(count(events, Event::Fired) == 1);
    REQUIRE(count(events, Event::PanelHit) == 1);
    const Event &hit = events[1];
    CHECK(hit.panel == id);
    CHECK(hit.hit == Hit::Opened);
    CHECK(hit.pos.z == doctest::Approx(10).epsilon(0.001));
    CHECK(hit.normal.z == -1);
    CHECK(w.panel(id).solid_count() < 3072);
    CHECK(w.panel(id).solid_count() >= 3060);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].pos.z > 12);
    CHECK(w.bullets()[0].power == doctest::Approx(0.5));
    CHECK(w.bullets()[0].vel.length() == doctest::Approx(24).epsilon(0.03)); // 70%
    CHECK(w.take_events().empty()); // events are handed over once
}

TEST_CASE("the piece that opens is the one that was aimed at") {
    World w;
    uint32_t id = wall(w, Material::Drywall, 2);
    w.fire(ROUND, {-1.95f, 0.05f, 0}, FORWARD); // the shooter's far left, just above the floor
    run(w, 10);
    CHECK_FALSE(w.panel(id).solid(63, 0));
    CHECK(w.panel(id).solid(0, 0));
}

TEST_CASE("brick stops a rifle round") {
    World w;
    uint32_t id = wall(w, Material::Brick, 10);
    w.fire(ROUND, START, FORWARD);
    run(w, 30);
    auto events = w.take_events();
    REQUIRE(count(events, Event::PanelHit) == 1);
    CHECK(events[1].hit == Hit::Mark);
    CHECK(w.bullets().empty());
    CHECK(w.panel(id).solid_count() == 768);
}

TEST_CASE("three rounds dig through brick and the fourth flies through the hole") {
    World w;
    wall(w, Material::Brick, 5);
    for (int shot = 0; shot < 3; shot++) {
        w.fire(ROUND, START, FORWARD);
        run(w, 20);
        CHECK(w.bullets().empty()); // brick stops a round even when a block breaks out
    }
    auto events = w.take_events();
    CHECK(count(events, Event::PanelHit) == 3);
    CHECK(events.back().hit == Hit::Opened);
    CHECK(events.back().ended);
    w.fire(ROUND, START, FORWARD);
    run(w, 20);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].power == 1.0f);
}

TEST_CASE("a sniper round goes through one brick wall") {
    World w;
    wall(w, Material::Brick, 5);
    BulletDef heavy = ROUND;
    heavy.through_brick = true;
    w.fire(heavy, START, FORWARD);
    run(w, 30);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].pos.z > 5.3f);
    CHECK(w.bullets()[0].power == doctest::Approx(0.5));
}

TEST_CASE("a hit dents the wall where the bullet landed") {
    World w;
    uint32_t id = wall(w, Material::Brick, 5);
    w.fire(ROUND, {0.55f, 1.0f, 0}, FORWARD);
    run(w, 20);
    REQUIRE(w.panel(id).dents().size() == 1);
    CHECK(w.panel(id).dents()[0].at.x == doctest::Approx(1.45).epsilon(0.01)); // counted from the wall's own left
    CHECK_FALSE(w.panel(id).dents()[0].back);
    w.fire(ROUND, {0.55f, 1.0f, 9}, {0, 0, -1});
    run(w, 20);
    CHECK(w.panel(id).dents().back().back);
}

TEST_CASE("two walls leave a quarter of the power") {
    World w;
    wall(w, Material::Drywall, 5);
    wall(w, Material::Drywall, 8);
    w.fire(ROUND, START, FORWARD);
    run(w, 40);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].power == doctest::Approx(0.25));
}

TEST_CASE("two walls crossed in the same step both count") {
    World w;
    wall(w, Material::Drywall, 5.00f);
    wall(w, Material::Drywall, 5.20f); // a rifle round moves 58 cm per step
    w.fire(ROUND, START, FORWARD);
    run(w, 30);
    CHECK(count(w.take_events(), Event::PanelHit) == 2);
}

TEST_CASE("once a hole is open, later bullets fly through it untouched") {
    World w;
    uint32_t id = wall(w, Material::Drywall, 5);
    int hits = 0;
    float last_power = 0;
    for (int shot = 0; shot < 25; shot++) {
        w.fire(ROUND, START, FORWARD);
        run(w, 20);
        REQUIRE(w.bullets().size() == 1);
        last_power = w.bullets()[0].power;
        run(w, 300);
        hits += count(w.take_events(), Event::PanelHit);
    }
    CHECK(hits == 1);
    CHECK(last_power == 1.0f);
    CHECK(w.panel(id).solid_count() < 3072);
    CHECK(w.panel(id).solid_count() >= 3060);
}

TEST_CASE("there is no gap where two walls meet") {
    for (float x : {0.0f, 1e-5f, -1e-5f}) {
        World w;
        wall(w, Material::Brick, 10, -2);
        wall(w, Material::Brick, 10, 2);
        w.fire(ROUND, {x, 1.5f, 0}, FORWARD);
        run(w, 60);
        CHECK(count(w.take_events(), Event::PanelHit) == 1);
        CHECK(w.bullets().empty());
    }
}

TEST_CASE("a shallow shot along brick ends in one hit") {
    World w;
    wall(w, Material::Brick, 10);
    w.fire(ROUND, {-1.9f, 1.5f, 9.8f}, {0.99619f, 0, 0.08716f}); // 5 degrees
    run(w, 60);
    CHECK(count(w.take_events(), Event::PanelHit) == 1);
    CHECK(w.bullets().empty());
}

TEST_CASE("a shallow shot through drywall costs one pass, not one per piece") {
    World w;
    wall(w, Material::Drywall, 10);
    w.fire(ROUND, {-1.9f, 1.5f, 9.8f}, {0.99619f, 0, 0.08716f});
    run(w, 60);
    CHECK(count(w.take_events(), Event::PanelHit) == 1);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].power == doctest::Approx(0.5));
}

TEST_CASE("a muzzle pushed inside a wall hits that wall") {
    World w;
    wall(w, Material::Brick, 10);
    w.fire(ROUND, {0.05f, 1.5f, 10.05f}, FORWARD);
    w.step();
    auto events = w.take_events();
    REQUIRE(count(events, Event::PanelHit) == 1);
    CHECK(events[1].pos.z == doctest::Approx(10.05).epsilon(0.001));
    CHECK(w.bullets().empty());
}

TEST_CASE("walls can be shot from behind") {
    World w;
    wall(w, Material::Brick, 10);
    w.fire(ROUND, {0.05f, 1.5f, 20}, {0, 0, -1});
    run(w, 60);
    auto events = w.take_events();
    REQUIRE(count(events, Event::PanelHit) == 1);
    CHECK(events[1].normal.z == 1); // points back at the shooter
    CHECK(events[1].pos.z == doctest::Approx(10.25).epsilon(0.001));
}

TEST_CASE("solid boxes stop bullets") {
    World w;
    w.add_box({-5, -1, -5}, {5, 0, 50});
    w.fire(ROUND, {0, 1, 0}, {0, -0.5f, 1});
    run(w, 60);
    auto events = w.take_events();
    REQUIRE(count(events, Event::BoxHit) == 1);
    CHECK(events[1].normal.y == 1);
    CHECK(events[1].pos.y == doctest::Approx(0).epsilon(0.001));
    CHECK(w.bullets().empty());
}

TEST_CASE("a solid box that moves stops bullets where it is now") {
    World w;
    const int box = w.add_box({-1, 0, 5}, {1, 2, 6});
    w.move_box(box, {-1, -3, 5}, {1, -1, 6});
    w.fire(ROUND, {0, 1, 0}, FORWARD);
    w.fire(ROUND, {0, -2, 0}, FORWARD);
    run(w, 20);
    CHECK(count(w.take_events(), Event::BoxHit) == 1);
}

TEST_CASE("a turned solid is met where it really is") {
    World w;
    const float s = std::sqrt(0.5f);
    w.add_solid({{0, 1, 10}, {s, 0, s}, {0, 1, 0}, {-s, 0, s}}, {2, 2, 0.1f}, 0); // a board, turned by 45 degrees
    w.fire(ROUND, {-0.6f, 1, 0}, FORWARD);
    w.fire(ROUND, {0.6f, 1, 0}, FORWARD);
    w.fire(ROUND, {0.95f, 1, 0}, FORWARD); // inside its bounding box, but past its end
    run(w, 40);
    std::vector<float> far;
    for (const Event &e : w.take_events())
        if (e.type == Event::BoxHit) {
            far.push_back(e.pos.z);
            CHECK(std::abs(e.normal.x) == doctest::Approx(s));
        }
    std::sort(far.begin(), far.end());
    REQUIRE(far.size() == 2);
    CHECK(far[0] == doctest::Approx(9.33).epsilon(0.01));
    CHECK(far[1] == doctest::Approx(10.53).epsilon(0.01));
}

TEST_CASE("bullets go through thin things once and do less damage behind them") {
    World w;
    const Pose upright{{0, 1, 5}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
    const int chair = w.add_solid(upright, {1, 1, 0.3f}, 0.5f);
    Pose behind = upright;
    behind.origin.z = 5.1f; // the two overlap
    const int table = w.add_solid(behind, {1, 1, 0.3f}, 0.5f);
    const int stove = w.add_solid({{0, 1, 8}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 1, 0.5f}, 0);
    w.fire(ROUND, {0, 1, 0}, FORWARD);
    run(w, 40);
    std::vector<Event> hits;
    for (const Event &e : w.take_events())
        if (e.type == Event::BoxHit) hits.push_back(e);
    REQUIRE(hits.size() == 3);
    CHECK(hits[0].box == chair);
    CHECK(hits[0].damage == doctest::Approx(40));
    CHECK(hits[0].way.z == doctest::Approx(1).epsilon(0.01));
    CHECK(!hits[0].ended);
    CHECK(hits[1].box == table);
    CHECK(hits[1].damage == doctest::Approx(20).epsilon(0.001));
    CHECK(hits[2].box == stove);
    CHECK(hits[2].damage == doctest::Approx(10).epsilon(0.001));
    CHECK(hits[2].ended);
    CHECK(w.bullets().empty());
}

TEST_CASE("a removed solid is gone and its number is used again") {
    World w;
    wall(w, Material::Concrete, 12);
    const Pose upright{{0, 1, 5}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
    const int box = w.add_solid(upright, {1, 1, 0.3f}, 0);
    w.remove_box(box);
    w.fire(ROUND, {0, 1, 0}, FORWARD);
    run(w, 30);
    CHECK(count(w.take_events(), Event::BoxHit) == 0);
    CHECK(w.add_solid(upright, {1, 1, 0.3f}, 0) == box);
}

TEST_CASE("furniture doesn't darken what is behind it") {
    World w;
    w.add_solid({{0, 1, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 1, 1}, 0);
    CHECK(w.lets_light({0, 1, 3}, {0, 1, -3}));
    w.add_box({-1, 0, -2}, {1, 3, -1});
    CHECK_FALSE(w.lets_light({0, 1, 3}, {0, 1, -3}));
}

TEST_CASE("sound gets through holes, past edges and a little less through glass, not through walls") {
    World w;
    const uint32_t brick = wall(w, Material::Brick, 0);
    const uint32_t pane = wall(w, Material::Glass, 10);
    const Vec3 ear{0, 1.3f, -2}, source{0, 1.3f, 2};
    CHECK(w.openness(ear, source) == 0);
    CHECK(w.openness({0, 1.3f, 8}, {0, 1.3f, 12}) == doctest::Approx(tuning::SOUND_PANE));
    w.add_solid({{0, 1.3f, 5}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {2, 2, 1}, 0);
    CHECK(w.openness({0, 1.3f, 3}, {0, 1.3f, 7}) == 1); // furniture
    w.wreck(pane);
    CHECK(w.openness({0, 1.3f, 8}, {0, 1.3f, 12}) == 1);
    w.wreck(brick);
    CHECK(w.openness(ear, source) == 1);
    w.add_box({-3, 0, -0.1f}, {0.1f, 3, 0.1f});
    CHECK(w.openness(ear, source) == doctest::Approx(tuning::SOUND_BENT));
    w.add_box({0, 0, -0.1f}, {0.6f, 3, 0.1f});
    CHECK(w.openness(ear, source) == doctest::Approx(tuning::SOUND_BENT_FAR));
}

TEST_CASE("a house full of furniture doesn't slow bullets down") {
    World w;
    for (int i = 0; i < 40; i++) wall(w, Material::Brick, 30 + i * 0.5f, float(i % 8) * 4 - 16);
    std::vector<int> boxes;
    std::vector<Pose> poses;
    for (int i = 0; i < 2000; i++) {
        poses.push_back({{float(i % 40) - 20, 0.5f, 30 + float(i / 40) * 0.4f}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}});
        boxes.push_back(w.add_solid(poses.back(), {0.3f, 0.5f, 0.3f}, 0.9f));
    }
    std::vector<double> took;
    w.step(); // sorts everything once
    for (int step = 0; step < 60; step++) {
        for (int k = 0; k < 8; k++) w.fire(ROUND, {float(k) * 4 - 16, 0.6f, 0}, FORWARD);
        const auto from = std::chrono::steady_clock::now();
        for (int i = 0; i < 100; i++) { // things that roll around
            poses[i].origin.x += 0.05f;
            w.move_solid(boxes[i], poses[i]);
        }
        w.step();
        took.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - from).count());
        w.take_events();
    }
    std::sort(took.begin(), took.end());
    MESSAGE("one step among 2000 things: " << took[30] << " ms");
    CHECK(took[30] < 2.5); // every bullet goes through about 50 of them
}

TEST_CASE("bullets that hit nothing expire") {
    World w;
    w.fire(ROUND, {0, 1000, 0}, FORWARD);
    run(w, 89);
    CHECK(w.bullets().size() == 1);
    run(w, 2);
    CHECK(w.bullets().empty());
    CHECK(count(w.take_events(), Event::Expired) == 1);
}

TEST_CASE("walls added after the first step still count") {
    World w;
    w.step();
    wall(w, Material::Brick, 10);
    w.fire(ROUND, START, FORWARD);
    run(w, 30);
    CHECK(count(w.take_events(), Event::PanelHit) == 1);
}

TEST_CASE("a blast where two walls meet goes on into the neighbor") {
    World w;
    uint32_t left = wall(w, Material::Drywall, 10, 2), right = wall(w, Material::Drywall, 10, -2); // they meet at x = 0
    uint32_t turned = w.add_panel({{0, 0, 10}, {0, 0, -1}, {0, 1, 0}, {-1, 0, 0}}, PanelGrid(Material::Drywall, 64, 48, 0.12f));
    // x = 0.1 is on the left one, 10 cm from its edge
    auto hit = w.blast(left, {3.9f, 1.2f}, Blast::Strip, 7);
    REQUIRE(hit.size() == 3);
    CHECK(hit[0] == left);
    CHECK(hit[1] == right);
    const int a = 3072 - w.panel(left).solid_count(), b = 3072 - w.panel(right).solid_count();
    CHECK(a > 200);
    CHECK(b > 150);
    CHECK(a + b >= 500);
    CHECK(a + b <= 820);
    CHECK(w.panel(turned).solid_count() < 3072);
}

TEST_CASE("without a neighbor the opening moves over to fit") {
    World w;
    uint32_t alone = wall(w, Material::Drywall, 10);
    auto hit = w.blast(alone, {3.95f, 1.2f}, Blast::Strip, 7);
    CHECK(hit.size() == 1);
    CHECK(3072 - w.panel(alone).solid_count() >= 480);
}

TEST_CASE("a wall blown open does not take a door further along with it") {
    World w;
    uint32_t left = wall(w, Material::Drywall, 10, 2);
    uint32_t door = w.add_panel({{0, 0, 10}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Wood, 32, 34, 0.05f));
    w.blast(left, {3.8f, 1.2f}, Blast::Strip, 7);
    CHECK(w.panel(door).solid_count() < 32 * 34); // it loses its near side
    CHECK(w.panel(door).solid_count() > 32 * 34 / 3);
}

TEST_CASE("400 bullets among 600 walls, with their dust, stay under 0.3 ms per step") {
    std::mt19937 rng(4);
    auto between = [&](float a, float b) { return std::uniform_real_distribution<float>(a, b)(rng); };
    World w;
    for (int i = 0; i < 600; i++) {
        const bool turned = i % 2;
        w.add_panel({{between(-20, 20), between(0, 7), between(-20, 20)}, turned ? Vec3{0, 0, 1} : Vec3{1, 0, 0}, {0, 1, 0}, turned ? Vec3{-1, 0, 0} : Vec3{0, 0, 1}},
                PanelGrid(Material::Brick, 28, 22, 0.25f));
    }
    std::vector<double> times;
    int hits = 0;
    for (int i = 0; i < 300; i++) {
        while (w.bullets().size() < 400)
            w.fire(ROUND, {between(-18, 18), between(0.5f, 5), between(-18, 18)}, {between(-1, 1), between(-0.1f, 0.1f), between(-1, 1)});
        auto t = std::chrono::steady_clock::now();
        w.step();
        times.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t).count());
        hits += count(w.take_events(), Event::PanelHit);
    }
    std::nth_element(times.begin(), times.begin() + 150, times.end());
    MESSAGE("median step: " << times[150] << " ms, " << hits << " wall hits");
    CHECK(hits > 1000); // the walls were really in the way
    CHECK(times[150] < 0.3);
}

TEST_CASE("a thrown thing breaks glass, a heavy one drywall, and brick doesn't care") {
    World w;
    const uint32_t glass = wall(w, Material::Glass, 5), drywall = wall(w, Material::Drywall, 10), brick = wall(w, Material::Brick, 15);
    const Vec3 at{0, 1.5f, 5};
    CHECK_FALSE(w.strike(glass, at, FORWARD, 1)); // a pen
    CHECK(w.panel(glass).solid_count() > 0);
    CHECK(w.strike(glass, at, FORWARD, 8)); // a bottle
    const int after = w.panel(glass).solid_count();
    CHECK(after > 0);
    CHECK_FALSE(w.strike(glass, at, FORWARD, 8)); // nothing left to break there
    CHECK(w.strike(glass, {0.9f, 1.5f, 5}, FORWARD, 150)); // a chair leaves a hole as large as itself
    CHECK(after - w.panel(glass).solid_count() > 100);
    const int whole = w.panel(drywall).solid_count();
    CHECK_FALSE(w.strike(drywall, {0, 1.5f, 10}, FORWARD, 8));
    CHECK(w.panel(drywall).solid_count() == whole);
    CHECK(w.strike(drywall, {0, 1.5f, 10}, FORWARD, 150)); // a cast-iron pot
    CHECK(w.panel(drywall).solid_count() < whole);
    CHECK_FALSE(w.strike(brick, {0, 1.5f, 15}, FORWARD, 150));
    const auto events = w.take_events();
    CHECK(count(events, Event::PanelHit) == 3);
}

TEST_CASE("a blind tears bit by bit, hardly slows a bullet, and hides people until it is drawn up") {
    World w;
    const uint32_t blind = wall(w, Material::Blind, 5);
    const int whole = w.panel(blind).solid_count();
    CHECK_FALSE(w.can_see(START, {0.05f, 1.5f, 9}));
    w.fire(ROUND, START, FORWARD);
    run(w, 12);
    const int after = w.panel(blind).solid_count();
    CHECK(after < whole);
    CHECK(after > whole * 0.98f);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].power > 0.9f);
    w.draw_up(blind, true);
    CHECK(w.can_see({1, 1.0f, 0}, {1, 1.0f, 9}));
    w.fire(ROUND, {1, 1.0f, 0}, FORWARD);
    run(w, 12);
    CHECK(w.panel(blind).solid_count() == after); // nothing there to hit
    w.draw_up(blind, false);
    CHECK_FALSE(w.can_see({1, 1.0f, 0}, {1, 1.0f, 9}));
    w.wreck(blind);
    CHECK(w.panel(blind).solid_count() == 0);
}

namespace {

// A drywall next to a brick wall, and a window.
void room(World &w) {
    wall(w, Material::Drywall, 5);
    wall(w, Material::Brick, 8);
    wall(w, Material::Glass, 4);
}

bool same(World &a, World &b) {
    for (uint32_t id = 1; id <= 3; id++)
        if (a.panel(id).to_bits() != b.panel(id).to_bits() || a.panel(id).dents().size() != b.panel(id).dents().size()) return false;
    return true;
}

} // namespace

TEST_CASE("a shot with the same number flies the same way everywhere") {
    World a, b;
    b.fire(RIFLE, {0, 50, 0}, FORWARD); // so its own count is different
    a.fire(RIFLE, {0, 100, 0}, FORWARD, 0.5f, 42);
    b.fire(RIFLE, {0, 100, 0}, FORWARD, 0.5f, 42);
    run(a, 10);
    run(b, 10);
    CHECK((a.bullets().back().pos - b.bullets().back().pos).length() == 0);
}

TEST_CASE("a world that follows gets the same walls from the changes alone") {
    World host, guest;
    room(host);
    room(guest);
    host.lead();
    guest.follow();
    for (int i = 0; i < 40; i++) {
        host.fire(GUNS[i % GUN_COUNT], {-1 + i * 0.05f, 1 + (i % 7) * 0.2f, 0}, FORWARD, 0.05f, 100 + i);
        guest.fire(GUNS[i % GUN_COUNT], {-1 + i * 0.05f, 1 + (i % 7) * 0.2f, 0}, FORWARD, 0.05f, 100 + i);
    }
    run(host, 60);
    run(guest, 60);
    CHECK(guest.panel(1).solid_count() == guest.panel(1).cols() * guest.panel(1).rows()); // nothing by itself
    host.blast(1, {1, 1}, Blast::Strip, 9);
    host.strike(1, {1.5f, 2, 5}, FORWARD, 500);
    const std::vector<Change> changes = host.take_changes();
    CHECK(changes.size() > 40);
    CHECK(!same(host, guest));
    for (const Change &c : changes) guest.apply(c);
    CHECK(same(host, guest));
    CHECK(host.take_changes().empty());
    host.wreck(2);
    for (const Change &c : host.take_changes()) guest.apply(c);
    CHECK(guest.panel(2).solid_count() == 0);
}

TEST_CASE("a grenade explodes where it lands, on every computer") {
    World host, guest;
    room(host);
    room(guest);
    host.lead();
    guest.follow();
    for (World *w : {&host, &guest}) w->fire(LAUNCHER, {1.5f, 1.5f, -1}, FORWARD, 0, 9, 4, 11);
    run(host, 60);
    run(guest, 60);
    CHECK(guest.take_bursts().empty()); // it waits for the host
    CHECK(guest.bullets().empty());
    const std::vector<Burst> there = host.take_bursts();
    REQUIRE(there.size() == 1);
    CHECK(there[0].owner == 4);
    CHECK(there[0].panel > 0);
    CHECK(!there[0].walls.empty());
    CHECK(host.panel(there[0].panel).missing() > 100); // a way in
    for (const Change &c : host.take_changes()) guest.apply(c);
    CHECK(same(host, guest));
    const std::vector<Burst> here = guest.take_bursts();
    REQUIRE(here.size() == 1);
    CHECK((here[0].pos - there[0].pos).length() == 0);
    CHECK(here[0].walls == there[0].walls);
}

TEST_CASE("a grenade goes off at people, things and the floor, but not right at the muzzle") {
    const auto bursts = [](float far, auto &&target) {
        World w;
        target(w, far);
        w.fire(LAUNCHER, {0, 1.2f, 0}, FORWARD, 0, 9, 4, 11);
        run(w, 120);
        CHECK(w.bullets().empty());
        float direct = 0;
        for (const Event &e : w.take_events())
            if (e.type == Event::BodyHit) direct += e.damage;
        return std::pair<size_t, float>{w.take_bursts().size(), direct};
    };
    const auto person = [](World &w, float z) { w.set_body(7, {{{0, 1.0f, z}, {0, 1.4f, z}, 0.2f, Zone::Chest}}); };
    const auto thing = [](World &w, float z) { w.add_solid({{0, 1, z}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 1, 0.1f}, 0.9f); };
    const auto floor = [](World &w, float) { w.add_box({-50, -1, -50}, {50, 0, 50}); };
    const auto pane = [](World &w, float z) { w.add_panel({{1, 0, z}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Drywall, 32, 32, 0.1f)); };
    CHECK(bursts(8, person) == std::pair<size_t, float>{1, LAUNCHER.damage});
    CHECK(bursts(2, person) == std::pair<size_t, float>{0, LAUNCHER.damage});
    CHECK(bursts(8, thing).first == 1);
    CHECK(bursts(2, thing).first == 0);
    CHECK(bursts(8, pane).first == 1);
    CHECK(bursts(2, pane).first == 0);
    CHECK(bursts(0, floor).first == 1);
}

TEST_CASE("a grenade on furniture breaks the wall right behind it") {
    World w;
    const uint32_t wall = w.add_panel({{1, 0, 8.5f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Drywall, 32, 40, 0.1f));
    w.add_solid({{0, 1, 8}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 2, 0.1f}, 0);
    w.fire(LAUNCHER, {0, 1.2f, 0}, FORWARD, 0, 9, 4, 11);
    run(w, 60);
    CHECK(w.panel(wall).missing() > 100);
}

TEST_CASE("changes that make no sense are ignored") {
    World guest;
    room(guest);
    guest.follow();
    Change c;
    c.panel = 99;
    CHECK(guest.apply(c).empty());
    c.panel = 0;
    CHECK(guest.apply(c).empty());
}

TEST_CASE("on a follower a bullet gets through walls that overlap, and meets each once") {
    World w;
    w.follow(); // its own bullets break nothing, so every wall stays as whole as it was
    for (int i = 0; i < 3; i++) wall(w, Material::Drywall, 3 + 0.03f * i);
    w.fire(ROUND, START, FORWARD);
    run(w, 20);
    const std::vector<Event> events = w.take_events();
    CHECK(count(events, Event::PanelHit) == 3);
    REQUIRE(w.bullets().size() == 1);
    CHECK(w.bullets()[0].pos.z > 3.3f);
}

TEST_CASE("melee, impacts and gunshots share an upright seam and its return") {
    for (int source = 0; source < 3; ++source) {
        CAPTURE(source);
        World host, guest;
        host.lead();
        guest.follow();
        for (World *w : {&host, &guest}) {
            const auto drywall = PanelGrid(Material::Drywall, 32, 32, 0.125f);
            wall(*w, Material::Drywall, 1.20f, -2);
            wall(*w, Material::Drywall, 1.20f, 2);
            w->add_panel({{0, 0, 1.20f}, {0, 0, 1}, {0, 1, 0}, {-1, 0, 0}}, drywall);
            wall(*w, Material::Drywall, 1.65f, -2);
        }
        const Vec3 spot{-0.02f, 1, 1.20f};
        switch (source) {
            case 0: CHECK(host.blow({spot.x, spot.y, 0.2f}, FORWARD, BUTT, 1).panel == 1); break;
            case 1: CHECK(host.strike(1, spot, FORWARD, 500)); break;
            case 2: host.fire(ROUND, {spot.x, spot.y, 0.9f}, FORWARD); host.step(); break;
        }
        for (const Change &change : host.take_changes()) guest.apply(change);
        for (uint32_t id : {1u, 2u, 3u, 4u}) {
            const PanelGrid &from = host.panel(id), &to = guest.panel(id);
            CAPTURE(id);
            CHECK((from.missing() > 0) == (id != 4));
            for (int y = 0; y < from.rows(); ++y)
                for (int x = 0; x < from.cols(); ++x)
                    REQUIRE(from.solid(x, y) == to.solid(x, y));
        }
    }
}

TEST_CASE("penetration charges grazing rotated furniture once without turning the shot") {
    World w;
    const Vec3 way{0, 0, 1};
    const float c = std::sqrt(0.5f);
    const Pose rotated{{0, 1, 0.3f}, {c, 0, c}, {0, 1, 0}, {-c, 0, c}};
    const int wood = w.add_solid(rotated, {1, 1, 0.001f}, 0.5f);
    const int metal = w.add_solid({{0, 1, 1.1f}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 1, 0.9f}, 0.16f);
    BulletDef round = ROUND;
    round.drop = 0;
    w.fire(round, {0, 1, 0}, way);
    run(w, 8);
    std::vector<Event> hits;
    for (const Event &e : w.take_events())
        if (e.type == Event::BoxHit) hits.push_back(e);
    REQUIRE(hits.size() == 2);
    CHECK(hits[0].box == wood);
    CHECK_FALSE(hits[0].ended);
    CHECK(hits[1].box == metal);
    CHECK(hits[1].ended);
    CHECK(hits[1].damage > 0);
    CHECK(hits[1].damage < hits[0].damage);
    CHECK(hits[1].way.dot(way) == doctest::Approx(1));
    CHECK(hits[1].pos.x == 0);
}

TEST_CASE("the host breaks a door frame and retires its trim and attached leaves") {
    for (bool blast : {false, true}) {
        World host, guest;
        host.lead();
        guest.follow();
        int trim = -1;
        for (World *w : {&host, &guest}) {
            for (float x : {0.0f, 1.0f}) {
                const auto leaf = w->add_panel({{x, 0, 1.2f}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, PanelGrid(Material::Wood, 16, 34, 0.05f));
                w->hang(leaf, true);
            }
            const int box = w->add_solid({{-0.035f, 1.1f, 1.2f}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {0.06f, 2.2f, 0.05f}, 0.5f);
            w->frame_doors({1, 2}, {box});
            if (w == &host) trim = box;
        }
        if (blast) {
            host.blast(1, {0.5f, 1}, Blast::Heavy, 1);
        } else {
            for (int i = 0; i < 3; ++i) {
                host.blow({-0.035f, 1, 2}, {0, 0, -1}, BUTT, 1);
                guest.blow({-0.035f, 1, 2}, {0, 0, -1}, BUTT, 1);
            }
        }
        CHECK(guest.box_kind(trim) != 0);
        CHECK(host.box_kind(trim) == 0);
        CHECK(count(host.take_events(), Event::FrameBroke) == 1);
        for (const Change &change : host.take_changes()) guest.apply(change);
        CHECK(count(guest.take_events(), Event::FrameBroke) == 1);
        CHECK(guest.box_kind(trim) == 0);
        for (uint32_t id : {1u, 2u}) {
            CHECK(host.panel(id).solid_count() == 0);
            CHECK(guest.panel(id).solid_count() == 0);
            host.use_door(id, {0, 1, 3});
            CHECK(host.door_target(id) == host.door_angle(id));
        }
    }
}
