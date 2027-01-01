#include "doctest.h"

#include "core/world.h"

#include <chrono>

using namespace core;

namespace {

Bit piece(Vec3 pos, Vec3 vel, Form form = Form::Chunk, float size = 0.05f, float life = 20) {
    Bit b;
    b.pos = pos;
    b.vel = vel;
    b.form = form;
    b.size = size;
    b.life = life;
    return b;
}

// A floor at y = 0, and a wall 4 m wide, 3 m high and 0.15 m thick whose front is at z = 3.
struct Yard {
    World w;
    uint32_t wall;
    explicit Yard(Material m = Material::Drywall) {
        w.add_box({-20, -1, -20}, {20, 0, 20});
        const float p = piece_size(m);
        wall = w.add_panel({{2, 0, 3}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(m, int(4 / p), int(3 / p), 0.15f));
    }
    void run(float seconds) {
        for (int i = 0; i < int(seconds / TICK); i++) w.step();
    }
    const std::vector<Bit> &all(Form form) const { return form == Form::Chunk ? w.bits().chunks() : w.bits().small(); }
};

constexpr Form ALL[] = {Form::Grit, Form::Spark, Form::Splinter, Form::Flake, Form::Ember, Form::Glint, Form::Chunk};

} // namespace

TEST_CASE("every kind of bit falls, stays in front of the wall and comes to rest on the floor") {
    for (Form form : ALL) {
        Yard y;
        for (int i = 0; i < 60; i++) y.w.throw_bit(piece({0, 1.5f, 2.5f}, {float(i % 7) - 3, float(i % 5) - 1, 1.0f + i % 8}, form));
        y.run(8);
        REQUIRE(y.all(form).size() == 60);
        for (const Bit &b : y.all(form)) {
            CHECK(b.rests);
            CHECK(b.pos.z < 3);
            CHECK(b.pos.y > 0);
            CHECK(b.pos.y < 0.05f);
        }
    }
}

TEST_CASE("bits fly through a hole and lie on its lower rim") {
    Yard y(Material::Brick);
    for (int r = 8; r < 16; r++)
        for (int c = 12; c < 20; c++) y.w.panel(y.wall).remove(c, r); // 1 m each way around x = 0, from y = 1 on
    y.w.throw_bit(piece({0, 1.5f, 2}, {0, 0.5f, 5}));
    y.w.throw_bit(piece({0, 1.3f, 3.07f}, {0.2f, 0, 0})); // drops inside of the wall's thickness
    y.w.throw_bit(piece({-1.5f, 1.5f, 2}, {0, 0.5f, 5}));
    y.run(5);
    const auto &all = y.w.bits().chunks();
    REQUIRE(all.size() == 3);
    CHECK(all[0].pos.z > 3.15f);
    CHECK(all[1].rests);
    CHECK(all[1].pos.y == doctest::Approx(1.0f + all[1].radius()).epsilon(0.01));
    CHECK(all[2].pos.z < 3);
    // and when the rim goes, it falls on
    y.w.wreck(y.wall);
    y.run(3);
    REQUIRE(y.w.bits().chunks().size() == 3);
    CHECK(y.w.bits().chunks()[1].pos.y < 0.05f);
}

TEST_CASE("bits lie on furniture until it is taken away") {
    Yard y;
    const int table = y.w.add_solid({{0, 0.7f, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, {1, 0.05f, 1}, 0.5f);
    y.w.throw_bit(piece({0, 1.2f, 0}, {0.1f, 0, 0}));
    y.w.throw_bit(piece({0, 0.7f, 0}, {0, 0, 0})); // out of the middle of the board
    y.run(3);
    REQUIRE(y.w.bits().chunks().size() == 2);
    CHECK(y.w.bits().chunks()[0].pos.y > 0.72f);
    CHECK(y.w.bits().chunks()[1].pos.y < 0.05f);
    y.w.remove_box(table);
    y.run(2);
    CHECK(y.w.bits().chunks()[0].pos.y < 0.05f);
}

TEST_CASE("bits that start inside of a wall come out of it") {
    Yard y(Material::Brick);
    y.w.throw_bit(piece({0, 1, 3.05f}, {0, 0, 0}));
    y.w.throw_bit(piece({0, 1, 3.10f}, {0, 0, 0}));
    y.w.throw_bit(piece({0, -0.5f, 0}, {0, 0, 0})); // deep in the ground
    y.run(3);
    const auto &all = y.w.bits().chunks();
    REQUIRE(all.size() == 3);
    CHECK(all[0].pos.z < 3);
    CHECK(all[1].pos.z > 3.15f);
    for (const Bit &b : all) CHECK(b.pos.y > 0);
}

TEST_CASE("bits have an end and a limit") {
    Yard y;
    for (int i = 0; i < 3000; i++) y.w.throw_bit(piece({0, 1, 0}, {}, Form::Grit, 0.01f, 0.5f));
    for (int i = 0; i < 900; i++) y.w.throw_bit(piece({0, 1, 0}, {}));
    CHECK(y.w.bits().small().size() == Bits::MOST);
    CHECK(y.w.bits().chunks().size() == Bits::MOST_CHUNKS);
    y.run(0.6f);
    CHECK(y.w.bits().small().empty());
    CHECK(y.w.bits().chunks().size() == Bits::MOST_CHUNKS);
}

TEST_CASE("2000 flying bits among 200 walls are quick") {
    double slow = 1e9;
    for (int round = 0; round < 3 && slow >= 1.0; round++) {
        World w;
        w.add_box({-20, -1, -20}, {20, 0, 20});
        for (int i = 0; i < 200; i++) {
            const bool turned = (i / 10) % 2;
            w.add_panel({{float(i % 10) * 4 - 20, 0, float(i / 20) * 4 - 20}, turned ? Vec3{0, 0, 1} : Vec3{1, 0, 0}, {0, 1, 0}, turned ? Vec3{-1, 0, 0} : Vec3{0, 0, 1}}, PanelGrid(Material::Drywall, 48, 44, 0.12f));
        }
        for (int i = 0; i < 2000; i++) w.throw_bit(piece({float(i % 30) - 15, 1.5f, float(i % 31) - 15}, {float(i % 7) - 3, float(i % 5), float(i % 9) - 4}, Form::Grit, 0.02f));
        double sum = 0;
        for (int i = 0; i < 30; i++) {
            const auto start = std::chrono::steady_clock::now();
            w.step();
            sum += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
        }
        slow = std::min(slow, sum / 30);
    }
    MESSAGE("step: " << slow << " ms");
    CHECK(slow < 1.0);
}
