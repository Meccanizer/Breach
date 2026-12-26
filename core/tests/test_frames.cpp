#include "doctest.h"

#include "core/panel_mesh.h"
#include "core/world.h"

#include <cmath>

using namespace core;

namespace {

// A window frame of 16 x 24 pieces: a border one piece wide, a post in the middle and a bar across.
PanelGrid frame() {
    PanelGrid g(Material::Wood, 16, 24, 0.06f);
    g.leave_out({1, 1, 6, 12});
    g.leave_out({8, 1, 7, 12});
    g.leave_out({1, 14, 6, 9});
    g.leave_out({8, 14, 7, 9});
    return g;
}

const BulletDef SHOT = GUNS[1];

} // namespace

TEST_CASE("what is left out of a frame was never there: nothing breaks, nothing falls") {
    PanelGrid g = frame();
    CHECK(g.solid(0, 0));
    CHECK(g.solid(7, 5));
    CHECK(!g.solid(3, 5));
    CHECK(g.missing() == 0);
    CHECK(g.take_removed().empty());
    CHECK(g.solid_count() == 16 * 24 - (6 + 7) * (12 + 9));
}

TEST_CASE("the wood of a whole frame is straight, and torn only where it was shot") {
    PanelGrid g = frame();
    auto crooked = [](const PanelGrid &grid) {
        int count = 0;
        for (const Vec3 &p : build_mesh(grid).skin.pos)
            if (std::abs(p.x / 0.03125f - std::round(p.x / 0.03125f)) > 0.01f || std::abs(p.y / 0.03125f - std::round(p.y / 0.03125f)) > 0.01f) count++;
        return count;
    };
    CHECK(crooked(g) == 0);
    for (const Wear &w : build_mesh(g).skin.wear) CHECK(w.bare == 0);
    auto painted = [](const PanelGrid &grid) {
        int count = 0;
        for (const Wear &w : build_mesh(grid).edge.wear) count += w.bare == 0;
        return count;
    };
    CHECK(painted(g) > 1000);
    CHECK(g.hit({7.5f * 0.0625f, 5.5f * 0.0625f}, SHOT, false, 3) == Hit::Opened);
    CHECK(g.missing() > 0);
    CHECK(crooked(g) > 0);
}

TEST_CASE("the middle of a frame falls once nothing holds it") {
    PanelGrid g = frame();
    for (Cell c : {Cell{7, 1}, Cell{7, 22}, Cell{1, 13}, Cell{14, 13}}) g.remove(c.c, c.r);
    g.take_removed();
    g.hit({0.03f, 0.03f}, SHOT, false, 3); // anything that makes it look again
    CHECK(!g.solid(7, 12));
    CHECK(g.solid(0, 12));
}

TEST_CASE("clearing a window takes out what is left in the middle and keeps the border, for everybody") {
    World host, other;
    for (World *w : {&host, &other}) {
        w->add_panel({{0, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, frame());
        w->add_panel({{0, 0, 1.03f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Glass, 16, 24, 0.01f));
    }
    host.lead();
    other.follow();
    CHECK(host.clear_out(1));
    CHECK(host.clear_out(2));
    CHECK(!host.panel(1).solid(7, 5));
    CHECK(host.panel(1).solid(0, 5));
    CHECK(host.panel(1).solid(5, 23));
    CHECK(host.panel(2).solid_count() == 0);
    for (const Change &change : host.take_changes()) other.apply(change);
    CHECK(other.panel(1).to_bits() == host.panel(1).to_bits());
    CHECK(other.panel(2).solid_count() == 0);
}

TEST_CASE("a gun butt takes the glass and the wood right behind it with one blow") {
    World w;
    w.add_panel({{0.5f, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, frame());
    w.add_panel({{0.5f, 0, 1.035f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Glass, 16, 24, 0.01f));
    const Vec3 eye{0.03f, 0.4f, 0}; // the post in the middle is ahead
    w.blow(eye, {0, 0, 1}, BUTT, 1);
    CHECK(w.panel(1).missing() >= 3); // the thin wood snaps
    CHECK(w.panel(2).missing() > 0);
    // beside the post: only glass there, but the post is within reach of the blow
    World b;
    b.add_panel({{0.5f, 0, 1}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, frame());
    b.add_panel({{0.5f, 0, 1.035f}, {-1, 0, 0}, {0, 1, 0}, {0, 0, -1}}, PanelGrid(Material::Glass, 16, 24, 0.01f));
    b.blow({0.13f, 0.4f, 0}, {0, 0, 1}, BUTT, 1);
    CHECK(b.panel(1).missing() > 0);
    CHECK(b.panel(2).missing() > 0);
}
