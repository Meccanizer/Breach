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
