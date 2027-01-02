#include "doctest.h"

#include "core/panel_grid.h"

#include <algorithm>
#include <vector>

using namespace core;

TEST_CASE("piece sizes") {
    CHECK(piece_size(Material::Glass) == 0.0625f);
    CHECK(piece_size(Material::Wood) == 0.0625f);
    CHECK(piece_size(Material::Drywall) == 0.0625f);
    CHECK(piece_size(Material::Brick) == 0.125f);
    CHECK(piece_size(Material::Concrete) == 0.125f);
}

// Hits the middle of a piece.
static Hit shoot(PanelGrid &g, int c, int r, uint32_t seed, const BulletDef &gun = RIFLE) {
    return g.hit({(c + 0.5f) * g.piece(), (r + 0.5f) * g.piece()}, gun, false, seed);
}

// How many hits in one spot it takes to break through.
static int hits_to_open(Material m, const BulletDef &gun) {
    PanelGrid g(m, 28, 22, 0.25f);
    for (int hits = 1; hits <= 200; hits++)
        if (shoot(g, 6, 6, hits, gun) != Hit::Mark) return hits;
    return 0;
}

// Width of the open stretch around column c in row r, in meters.
static float open_width(const PanelGrid &g, int c, int r) {
    int left = c, right = c;
    while (left >= 0 && !g.solid(left, r)) left--;
    while (right < g.cols() && !g.solid(right, r)) right++;
    return (right - left - 1) * g.piece();
}

TEST_CASE("a rifle tears a small ragged hole in drywall and wood") {
    for (Material m : {Material::Drywall, Material::Wood}) {
        int most = 0;
        for (uint32_t seed = 1; seed < 20; seed++) {
            PanelGrid g(m, 64, 48, 0.12f);
            CHECK(shoot(g, 10, 14, seed) == Hit::Opened);
            CHECK_FALSE(g.solid(10, 14));
            const int gone = 3072 - g.solid_count();
            most = std::max(most, gone);
            CHECK(gone <= 9); // about 12 cm across
            CHECK(g.solid(13, 14)); // nothing further away is touched
            CHECK(shoot(g, 10, 14, seed + 1) == Hit::None); // already open
            CHECK(3072 - g.solid_count() == gone);
        }
        CHECK(most >= 3);
    }
}

TEST_CASE("stronger guns tear bigger holes") {
    int gone[3] = {};
    const BulletDef guns[3] = {SMG, RIFLE, SNIPER};
    for (int i = 0; i < 3; i++) {
        for (uint32_t seed = 1; seed <= 20; seed++) {
            PanelGrid g(Material::Drywall, 64, 48, 0.12f);
            shoot(g, 30, 20, seed, guns[i]);
            gone[i] += 3072 - g.solid_count();
        }
    }
    CHECK(gone[0] < gone[1]);
    CHECK(gone[1] < gone[2]);
}

TEST_CASE("the same hit tears the same hole everywhere") {
    PanelGrid a(Material::Drywall, 64, 48, 0.12f), b(Material::Drywall, 64, 48, 0.12f), other(Material::Drywall, 64, 48, 0.12f);
    for (uint32_t seed = 1; seed < 9; seed++) {
        shoot(a, int(seed) * 6, 20, seed);
        shoot(b, int(seed) * 6, 20, seed);
        shoot(other, int(seed) * 6, 20, seed + 100);
    }
    CHECK(a.to_bits() == b.to_bits());
    CHECK(a.to_bits() != other.to_bits()); // holes are not all the same shape
}

TEST_CASE("hits outside the panel do nothing") {
    PanelGrid g(Material::Drywall, 64, 48, 0.12f);
    CHECK(shoot(g, 64, 0, 1) == Hit::None);
    CHECK(shoot(g, -1, 3, 1) == Hit::None);
    CHECK(shoot(g, 0, 48, 1) == Hit::None);
    CHECK_FALSE(g.solid(64, 0));
    CHECK(g.solid_count() == 3072);
}

TEST_CASE("brick is hard work for weak guns and easy for strong ones") {
    CHECK(hits_to_open(Material::Brick, PISTOL) >= 25);
    CHECK(hits_to_open(Material::Brick, SMG) >= 25); // more than a magazine
    const int rifle = hits_to_open(Material::Brick, RIFLE);
    CHECK(rifle >= 10);
    CHECK(rifle <= 15);
    CHECK(hits_to_open(Material::Brick, SNIPER) == 2);
}

TEST_CASE("hits right beside each other wear brick down together") {
    PanelGrid g(Material::Brick, 28, 22, 0.25f);
    int hits = 0;
    for (; g.solid_count() == 616 && hits < 40; hits++) shoot(g, 6 + hits % 2, 6, hits);
    CHECK(hits <= 18);
    // hits spread over the wall do not
    PanelGrid far(Material::Brick, 28, 22, 0.25f);
    for (int i = 0; i < 27; i++) shoot(far, 3 * (i % 9), 10, i);
    CHECK(far.solid_count() == 616);
}

TEST_CASE("no gun opens concrete") {
    CHECK(hits_to_open(Material::Concrete, RIFLE) == 0);
    CHECK(hits_to_open(Material::Concrete, SNIPER) == 0);
}

TEST_CASE("only a sniper round goes through brick") {
    PanelGrid brick(Material::Brick, 28, 22, 0.25f), concrete(Material::Concrete, 28, 22, 0.3f), drywall(Material::Drywall, 64, 48, 0.12f);
    CHECK(brick.stops(SMG));
    CHECK(brick.stops(RIFLE));
    CHECK_FALSE(brick.stops(SNIPER));
    CHECK(concrete.stops(SNIPER));
    CHECK_FALSE(drywall.stops(PISTOL));
}

TEST_CASE("a bullet takes only the glass around it, a stronger one more") {
    int gone[2] = {};
    for (uint32_t seed = 1; seed <= 20; seed++) {
        PanelGrid weak(Material::Glass, 16, 24, 0.01f), strong(Material::Glass, 16, 24, 0.01f);
        CHECK(shoot(weak, 8, 12, seed, SMG) == Hit::Opened);
        CHECK(shoot(strong, 8, 12, seed, RIFLE) == Hit::Opened);
        CHECK_FALSE(weak.solid(8, 12));
        CHECK(weak.solid(2, 2));
        CHECK_FALSE(weak.dents().empty()); // cracks around the hole
        gone[0] += 384 - weak.solid_count();
        gone[1] += 384 - strong.solid_count();
    }
    CHECK(gone[0] >= 20 * 4); // big enough to look through
    CHECK(gone[1] > gone[0]);
    CHECK(gone[1] <= 20 * 384 / 8);
}

TEST_CASE("the last of a pane falls once most of it is gone") {
    PanelGrid g(Material::Glass, 16, 24, 0.01f);
    Hit last = Hit::None;
    int shots = 0, before = 384;
    for (; g.solid_count() > 0 && shots < 300; shots++) {
        before = g.solid_count();
        last = shoot(g, (shots * 7) % 16, (shots * 5) % 24, shots, RIFLE);
    }
    CHECK(last == Hit::Shattered);
    CHECK(before > 384 / 4); // no lone shards to shoot at
    CHECK(shots >= 6);
}

TEST_CASE("hits leave dents where they landed, on the side they came from") {
    PanelGrid g(Material::Brick, 28, 22, 0.25f);
    CHECK(g.dents().empty());
    g.hit({1.03f, 0.71f}, RIFLE, true, 1);
    REQUIRE(g.dents().size() == 1);
    CHECK(g.dents()[0].at.x == doctest::Approx(1.03));
    CHECK(g.dents()[0].at.y == doctest::Approx(0.71));
    CHECK(g.dents()[0].back);
    const float first = g.dents()[0].depth;
    g.hit({1.04f, 0.71f}, RIFLE, true, 2); // the same spot gets deeper
    REQUIRE(g.dents().size() == 1);
    CHECK(g.dents()[0].depth > first);
    g.hit({1.03f, 0.71f}, RIFLE, false, 3);
    CHECK(g.dents().size() == 2);
    for (int i = 0; i < 3000; i++) shoot(g, i % 28, (i / 28) % 22, i, PISTOL);
    CHECK(g.dents().size() <= size_t(tuning::MOST_DENTS)); // never grows without end
}

TEST_CASE("closing a ring of shots drops only the isolated wall section") {
    for (Material material : {Material::Wood, Material::Drywall, Material::Brick}) {
        PanelGrid g(material, 64, 48, 0.12f);
        BulletDef shot = SNIPER;
        shot.hole = 0.001f; // one cell per shot
        shot.wall_wear = 255;
        for (int i = 20; i <= 30; i++) {
            shoot(g, i, 20, 1, shot);
            if (i < 24 || i > 26) shoot(g, i, 30, 1, shot);
            shoot(g, 20, i, 1, shot);
            shoot(g, 30, i, 1, shot);
        }
        CHECK(g.solid(25, 25));
        std::vector<Cell> fallen;
        g.take_removed(&fallen);
        CHECK(fallen.empty());
        for (int c = 24; c <= 26; c++) shoot(g, c, 30, 1, shot);
        CHECK_FALSE(g.solid(25, 25));
        const auto removed = g.take_removed(&fallen);
        CHECK(removed.size() > fallen.size()); // the struck bridge broke before the island fell
        CHECK(fallen.size() >= 77); // brick wear can take the inside corners before the last cut
        for (const Cell &c : fallen) {
            CHECK(c.c > 20);
            CHECK(c.c < 30);
            CHECK(c.r > 20);
            CHECK(c.r < 30);
        }
        CHECK(g.solid(0, 0));
        CHECK(g.take_removed(&fallen).empty());
        CHECK(fallen.empty());
    }
}

TEST_CASE("wood tears further along the grain than across it") {
    int along = 0, across = 0;
    for (uint32_t seed = 1; seed <= 24; seed++) {
        PanelGrid g(Material::Wood, 64, 48, 0.0625f);
        shoot(g, 20, 24, seed);
        for (int offset : {-2, -1, 1, 2}) {
            along += g.torn(20 + offset, 24);
            across += g.torn(20, 24 + offset);
        }
    }
    CHECK(along > across * 2);
}

TEST_CASE("a strip blast opens a doorway in drywall") {
    for (uint32_t seed = 1; seed < 12; seed++) {
        PanelGrid g(Material::Drywall, 64, 48, 0.12f);
        const size_t gone = g.blast({2.0f, 1.2f}, Blast::Strip, seed).size();
        CHECK(gone >= 500); // about 1.0 x 2.1 m
        CHECK(gone <= 800);
        CHECK(g.solid_count() == 3072 - (int)gone);
        // low enough to reach the floor, and a person fits through
        for (int r = 0; r * 0.0625f < 1.85f; r++) CHECK(open_width(g, 32, r) >= 0.7f);
        CHECK(g.solid(0, 0));
        CHECK(g.solid(32, 47));
    }
}

TEST_CASE("blast holes are ragged, not rectangular") {
    PanelGrid g(Material::Drywall, 64, 48, 0.12f);
    g.blast({2.0f, 1.2f}, Blast::Strip, 1);
    std::vector<float> widths;
    for (int r = 0; r < 33; r++) widths.push_back(open_width(g, 32, r));
    std::sort(widths.begin(), widths.end());
    CHECK(widths.back() - widths.front() >= 0.25f);
    CHECK(std::unique(widths.begin(), widths.end()) - widths.begin() >= 4);
}

TEST_CASE("a strip blast opens a crawl hole in brick and nothing in concrete") {
    for (uint32_t seed = 1; seed < 12; seed++) {
        PanelGrid brick(Material::Brick, 28, 22, 0.25f);
        const size_t gone = brick.blast({1.75f, 0.6f}, Blast::Strip, seed).size();
        CHECK(gone >= 52); // about 1.0 x 1.0 m
        CHECK(gone <= 110);
        for (int r = 0; r < 8; r++) CHECK(open_width(brick, 14, r) >= 0.62f); // someone crouching fits
    }
    PanelGrid concrete(Material::Concrete, 28, 22, 0.3f);
    CHECK(concrete.blast({1.75f, 1.0f}, Blast::Strip, 1).empty());
    CHECK(concrete.solid_count() == 616);
    CHECK_FALSE(concrete.scorches().empty()); // but it is blackened
}

TEST_CASE("a heavy charge opens a doorway in brick and a crawl hole in concrete") {
    PanelGrid brick(Material::Brick, 28, 22, 0.25f), concrete(Material::Concrete, 28, 22, 0.3f);
    CHECK(brick.blast({1.75f, 1.0f}, Blast::Heavy, 1).size() >= 125);
    auto crawl = concrete.blast({1.75f, 1.0f}, Blast::Heavy, 1).size();
    CHECK(crawl >= 52);
    CHECK(crawl <= 110);
}

TEST_CASE("blasts remove weak panels completely") {
    PanelGrid wood(Material::Wood, 16, 32, 0.05f), glass(Material::Glass, 8, 8, 0.01f), drywall(Material::Drywall, 64, 48, 0.12f);
    CHECK(wood.blast({0.5f, 1.0f}, Blast::Strip, 1).size() == 512);
    CHECK(glass.blast({0.25f, 0.25f}, Blast::Strip, 1).size() == 64);
    CHECK(drywall.blast({2.0f, 1.2f}, Blast::Heavy, 1).size() == 3072);
}

TEST_CASE("an opening near a corner is shifted, not cut off") {
    PanelGrid g(Material::Brick, 28, 22, 0.25f);
    CHECK(g.blast({0.0f, 2.75f}, Blast::Strip, 3).size() >= 48);
}

TEST_CASE("the same blast gives the same hole everywhere") {
    PanelGrid a(Material::Brick, 28, 22, 0.25f), b(Material::Brick, 28, 22, 0.25f), c(Material::Brick, 28, 22, 0.25f);
    a.blast({1.75f, 1.0f}, Blast::Heavy, 42);
    b.blast({1.75f, 1.0f}, Blast::Heavy, 42);
    c.blast({1.75f, 1.0f}, Blast::Heavy, 43);
    CHECK(a.to_bits() == b.to_bits());
    CHECK(a.to_bits() != c.to_bits()); // a different seed tears differently
}

TEST_CASE("a full wall's damage fits in 384 bytes and restores exactly") {
    PanelGrid a(Material::Drywall, 64, 48, 0.12f), b(Material::Drywall, 64, 48, 0.12f);
    shoot(a, 1, 1, 5);
    a.blast({2, 1}, Blast::Strip, 7);
    CHECK(a.to_bits().size() == 384);
    b.from_bits(a.to_bits());
    CHECK(b.solid_count() == a.solid_count());
    CHECK_FALSE(b.solid(1, 1));
    CHECK(b.to_bits() == a.to_bits());
}

TEST_CASE("damage data of the wrong size is ignored") {
    PanelGrid g(Material::Brick, 28, 22, 0.25f);
    g.from_bits({0, 0});
    CHECK(g.solid_count() == 616);
}

TEST_CASE("removed pieces are handed over once") {
    PanelGrid g(Material::Drywall, 64, 48, 0.12f);
    auto gone = g.blast({2.0f, 1.2f}, Blast::Strip, 1).size();
    CHECK(g.take_removed().size() == gone);
    CHECK(g.take_removed().empty());
}

TEST_CASE("a blind hangs from its top: what is cut off below falls") {
    PanelGrid blind(Material::Blind, 32, 32, 0.01f);
    for (int c = 0; c < 32; c++) blind.remove(c, 16);
    BulletDef shot = RIFLE;
    blind.hit({0.5f, 0.9f}, shot, false, 1);
    CHECK_FALSE(blind.solid(3, 5));
    CHECK(blind.solid(3, 25));
}
