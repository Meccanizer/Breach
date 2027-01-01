#include "doctest.h"

#include "core/panel_mesh.h"
#include "core/world.h"

#include <cmath>

using namespace core;

namespace {
const Pose FLOOR{{-2, 0, 2}, {1, 0, 0}, {0, 0, -1}, {0, 1, 0}};
const Pose WALL{{-2, -2, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}};

// Equivalent circular radius from actual missing cells, including the ragged edge.
float measure(const Pose &pose, Material m, Blast kind) {
    World w;
    const auto id = w.add_panel(pose, PanelGrid(m, 32, 32, 0.2f));
    const PanelGrid intact = w.panel(id);
    float area = 0;
    for (int i = 0; i < 128; ++i) {
        w.panel(id) = intact;
        w.blast(id, {2, 2}, kind, i + 1);
        area += w.panel(id).missing() * intact.piece() * intact.piece();
    }
    return std::sqrt(area / (128 * 3.14159265f));
}
}

TEST_CASE("slab openings scale with the same charge on brick, concrete walls still resist strips") {
    const auto small = measure(FLOOR, Material::Concrete, Blast::Strip);
    const auto heavy = measure(FLOOR, Material::Concrete, Blast::Heavy);
    const auto crawl = measure(WALL, Material::Brick, Blast::Strip);
    const auto door = measure(WALL, Material::Brick, Blast::Heavy);
    MESSAGE("Equivalent radii (m), 128 seeds: strip brick " << crawl << ", slab " << small
            << "; heavy brick " << door << ", slab " << heavy);
    CHECK(small / crawl == doctest::Approx(tuning::SLAB_SCALE).epsilon(0.06));
    CHECK(heavy / door == doctest::Approx(tuning::SLAB_SCALE).epsilon(0.06));
    CHECK(heavy > small);
    CHECK(measure(WALL, Material::Concrete, Blast::Strip) == 0);
    CHECK(measure(WALL, Material::Concrete, Blast::Heavy) == crawl);
}

TEST_CASE("both slab faces share sight, bullet and solid cells through repeated blasts on both peers") {
    for (auto kind : {Blast::Strip, Blast::Heavy}) {
        World host, guest;
        for (World *w : {&host, &guest}) {
            w->add_panel(FLOOR, PanelGrid(Material::Concrete, 32, 32, 0.2f));
            CHECK_FALSE(w->lets_light({0, 1, 0}, {0, -1, 0}));
        }
        host.lead();
        guest.follow();
        for (bool back : {true, false}) {
            host.blast(1, {2, 2}, kind, back ? 514 : 668, back);
            auto changes = host.take_changes();
            REQUIRE(changes.size() == 1);
            CHECK(bool(changes[0].from_back) == back);
            guest.apply(changes[0]);
            CHECK(host.panel(1).to_bits() == guest.panel(1).to_bits());
            for (World *w : {&host, &guest}) {
                for (float side : {-1.f, 1.f}) {
                    CHECK(w->can_see({0, side, 0}, {0, -side, 0}));
                    CHECK_FALSE(w->can_see({1, side, 0}, {1, -side, 0}));
                    w->fire(GUNS[0], {0, side, 0}, {0, -side, 0});
                    w->step();
                    CHECK_FALSE(w->bullets().empty());
                    CHECK(w->bullets().back().pos.y * side < -0.2f);
                }
                const auto &grid = w->panel(1);
                int covered[32][32]{};
                for (auto rect : solid_rects(grid))
                    for (int r = rect.r; r < rect.r + rect.h; ++r)
                        for (int c = rect.c; c < rect.c + rect.w; ++c) ++covered[r][c];
                for (int r = 0; r < 32; ++r)
                    for (int c = 0; c < 32; ++c) REQUIRE(covered[r][c] == int(grid.solid(c, r)));
            }
        }
    }
}

TEST_CASE("a slab seam opens across both panels without floor snap or cutting a nearby wall") {
    World w;
    w.add_panel(FLOOR, PanelGrid(Material::Concrete, 16, 32, 0.2f));
    Pose other = FLOOR;
    other.origin.x = 0;
    w.add_panel(other, PanelGrid(Material::Concrete, 16, 32, 0.2f));
    w.add_panel(WALL, PanelGrid(Material::Brick, 32, 32, 0.2f));
    w.blast(1, {1.99f, 0.8f}, Blast::Strip, 123);
    CHECK(!w.panel(1).solid(15, 6));
    CHECK(!w.panel(2).solid(0, 6));
    CHECK(w.panel(1).solid(15, 0));
    CHECK(w.panel(3).missing() == 0);
}

TEST_CASE("one off-centre fist or butt clears glass from either side and replicates") {
    for (auto blow : {FIST, BUTT}) {
        for (float side : {-1.f, 1.f}) {
            World host, guest;
            for (World *w : {&host, &guest})
                w->add_panel(WALL, PanelGrid(Material::Glass, 64, 64, 0.01f));
            host.lead();
            guest.follow();
            REQUIRE(host.blow({-1.8f, 1.6f, side}, {0, 0, -side}, blow, 1).panel == 1);
            for (auto change : host.take_changes()) guest.apply(change);
            CHECK(host.panel(1).solid_count() == 0);
            CHECK(guest.panel(1).solid_count() == 0);
        }
    }
}

namespace {
// A wall 2.75 m high and 0.15 m thick that starts at a spot on the floor and goes that way.
uint32_t upright(World &w, Vec3 from, Vec3 way, float wide, Material m = Material::Drywall) {
    const float p = piece_size(m);
    const Vec3 normal{-way.z, 0, way.x}; // right x up = normal
    return w.add_panel({from, way, {0, 1, 0}, normal}, PanelGrid(m, int(wide / p), int(2.75f / p), 0.15f));
}

// Where the through wall of a T is blown, and how much every wall lost.
struct T {
    World w;
    uint32_t through, stem;
    explicit T(Material m = Material::Drywall, float gap = 0, float turn = 0) {
        through = upright(w, {-3, 0, 0}, {1, 0, 0}, 6, m); // its back is at z = -0.15
        stem = upright(w, {0.075f, 0, gap}, {std::sin(turn), 0, std::cos(turn)}, 3, m);
    }
    bool open_at(uint32_t id, float x, float y) {
        const PanelGrid &g = w.panel(id);
        return !g.solid(int(x / g.piece()), int(y / g.piece()));
    }
};
}

TEST_CASE("a blast on the through wall of a T opens the wall that ends at its middle") {
    for (auto kind : {Blast::Strip, Blast::Heavy})
        for (Material m : {Material::Drywall, Material::Brick, Material::Wood}) {
            T t(m);
            const auto hit = t.w.blast(t.through, {3.3f, 1.2f}, kind, 5);
            REQUIRE(hit == std::vector<uint32_t>{t.through, t.stem});
            CHECK(t.open_at(t.stem, 0.1f, 1.2f));
            CHECK(t.open_at(t.stem, 0.3f, 1.0f));
            CHECK_FALSE(t.open_at(t.stem, 1.2f, 1.2f)); // not all of it
        }
    T slanted(Material::Brick, 0, 0.7f);
    CHECK(slanted.w.blast(slanted.through, {3.3f, 1.2f}, Blast::Heavy, 5).size() == 2);
    CHECK(slanted.open_at(slanted.stem, 0.2f, 1.2f));
}

TEST_CASE("a blast on the wall that ends at a T opens the through wall") {
    for (bool back : {false, true}) {
        T t(Material::Brick);
        const auto hit = t.w.blast(t.stem, {0.3f, 1.2f}, Blast::Heavy, 5, back);
        REQUIRE(hit.size() == 2);
        CHECK(t.open_at(t.through, 3.05f, 1.2f));
        CHECK(t.open_at(t.through, 2.7f, 1.2f)); // on both sides of the seam
        CHECK(t.open_at(t.through, 3.35f, 1.2f));
        CHECK_FALSE(t.open_at(t.through, 1.5f, 1.2f));
    }
}

TEST_CASE("a blast at a crossing opens all of its walls, and those in line with them") {
    for (int first = 0; first < 5; first++) {
        World host, guest;
        std::vector<uint32_t> ids;
        for (World *w : {&host, &guest}) {
            ids.clear();
            ids.push_back(upright(*w, {-3, 0, 0}, {1, 0, 0}, 3, Material::Brick)); // these two meet in the middle
            ids.push_back(upright(*w, {0, 0, 0}, {1, 0, 0}, 3, Material::Brick));
            ids.push_back(upright(*w, {0.075f, 0, 0}, {0, 0, 1}, 0.25f, Material::Brick)); // short, so the opening goes on into the next
            ids.push_back(upright(*w, {0.075f, 0, 0.25f}, {0, 0, 1}, 3, Material::Brick));
            ids.push_back(upright(*w, {-0.075f, 0, -0.15f}, {0, 0, -1}, 3, Material::Brick));
        }
        const uint32_t far = upright(host, {2.5f, 0, 0}, {0, 0, 1}, 3, Material::Brick);
        upright(guest, {2.5f, 0, 0}, {0, 0, 1}, 3, Material::Brick);
        host.lead();
        guest.follow();
        const Vec2 at[5] = {{2.8f, 1.2f}, {0.2f, 1.2f}, {0.1f, 1.2f}, {0.1f, 1.2f}, {0.2f, 1.2f}};
        auto hit = host.blast(ids[first], at[first], Blast::Heavy, 77);
        CHECK(hit[0] == ids[first]);
        CHECK(hit.size() == 5);
        for (uint32_t id : ids) CHECK(host.panel(id).missing() > 10);
        CHECK(host.panel(far).missing() == 0);
        const auto changes = host.take_changes();
        REQUIRE(changes.size() == 1);
        CHECK(guest.apply(changes[0]) == hit);
        for (uint32_t id : ids) CHECK(host.panel(id).to_bits() == guest.panel(id).to_bits());
    }
}

TEST_CASE("a blast leaves walls alone that it doesn't reach") {
    SUBCASE("too far along") {
        T t;
        CHECK(t.w.blast(t.through, {4.2f, 1.2f}, Blast::Strip, 5).size() == 1);
        CHECK(t.w.panel(t.stem).missing() == 0);
    }
    SUBCASE("a gap in between") {
        T t(Material::Drywall, 0.2f);
        CHECK(t.w.blast(t.through, {3.1f, 1.2f}, Blast::Strip, 5).size() == 1);
        CHECK(t.w.panel(t.stem).missing() == 0);
    }
    SUBCASE("the floor and the ceiling it stands between") {
        T t;
        const uint32_t floor = t.w.add_panel({{-3, 0, 3}, {1, 0, 0}, {0, 0, -1}, {0, 1, 0}}, PanelGrid(Material::Concrete, 48, 48, 0.2f));
        const uint32_t ceiling = t.w.add_panel({{-3, 2.95f, 3}, {1, 0, 0}, {0, 0, -1}, {0, 1, 0}}, PanelGrid(Material::Concrete, 48, 48, 0.2f));
        CHECK(t.w.blast(t.through, {3.1f, 1.2f}, Blast::Heavy, 5).size() == 2);
        CHECK(t.w.panel(floor).missing() == 0);
        CHECK(t.w.panel(ceiling).missing() == 0);
        CHECK(t.w.blast(floor, {3.1f, 2.9f}, Blast::Heavy, 5).size() == 1);
    }
    SUBCASE("behind a wall that held") {
        T t(Material::Concrete);
        const uint32_t behind = upright(t.w, {-0.075f, 0, -0.15f}, {0, 0, -1}, 3);
        const uint32_t beside = upright(t.w, {0.4f, 0, 0}, {0, 0, 1}, 3);
        const auto hit = t.w.blast(t.through, {3.2f, 1.2f}, Blast::Strip, 5);
        CHECK(t.w.panel(t.through).missing() == 0);
        CHECK(t.w.panel(behind).missing() == 0);
        CHECK(t.w.panel(beside).missing() > 0); // on the side of the charge
    }
    SUBCASE("one that stands in front of it") {
        T t;
        const uint32_t cover = upright(t.w, {-3, 0, 0.16f}, {1, 0, 0}, 3);
        t.w.blast(t.through, {2, 1.2f}, Blast::Strip, 5);
        CHECK(t.w.panel(cover).missing() == 0);
    }
}
