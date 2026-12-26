#include "doctest.h"

#include "core/panel_mesh.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <vector>

using namespace core;

namespace {

int covered(const std::vector<Rect> &rects) {
    int n = 0;
    for (const Rect &r : rects) n += r.w * r.h;
    return n;
}

// Godot draws triangles whose corners run clockwise when seen from the front.
bool faces_its_normal(const MeshPart &m) {
    for (size_t i = 0; i < m.index.size(); i += 3) {
        const Vec3 a = m.pos[m.index[i]], u = m.pos[m.index[i + 1]] - a, v = m.pos[m.index[i + 2]] - a;
        const Vec3 cross{u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x};
        if (cross.dot(m.normal[m.index[i]]) >= 0) return false;
    }
    return !m.index.empty();
}

} // namespace

TEST_CASE("a whole wall is one box and one hole splits it into four") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    CHECK(solid_rects(g).size() == 1);
    g.remove(5, 7);
    auto rects = solid_rects(g);
    CHECK(rects.size() == 4);
    CHECK(covered(rects) == 767);
}

TEST_CASE("boxes cover every solid piece exactly once") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    for (int i = 0; i < 60; i++) g.remove((i * 7) % 32, (i * 5) % 24);
    std::vector<int> seen(32 * 24, 0);
    for (const Rect &r : solid_rects(g))
        for (int y = r.r; y < r.r + r.h; y++)
            for (int x = r.c; x < r.c + r.w; x++) seen[y * 32 + x]++;
    bool exact = true;
    for (int r = 0; r < 24; r++)
        for (int c = 0; c < 32; c++) exact = exact && seen[r * 32 + c] == (g.solid(c, r) ? 1 : 0);
    CHECK(exact);
}

TEST_CASE("a destroyed panel has no boxes and no mesh") {
    PanelGrid g(Material::Glass, 8, 8, 0.01f);
    g.remove_all();
    CHECK(solid_rects(g).empty());
    auto m = build_mesh(g);
    CHECK(m.skin.pos.empty());
    CHECK(m.edge.pos.empty());
}

TEST_CASE("mesh size stays small") {
    PanelGrid g(Material::Drywall, 56, 44, 0.12f);
    auto m = build_mesh(g);
    CHECK(m.skin.pos.size() == 8);  // front and back
    CHECK(m.edge.pos.size() == 16); // four sides
    g.remove(5, 7);
    m = build_mesh(g);
    CHECK(m.skin.index.size() / 3 < 160); // only the pieces around the hole are drawn finely
    for (uint32_t i = 0; i < 150; i++) g.hit({(i * 37 % 350) * 0.01f, (i * 53 % 275) * 0.01f}, RIFLE, false, i);
    m = build_mesh(g);
    CHECK((m.skin.index.size() + m.edge.index.size()) / 3 < 24000);
}

TEST_CASE("every face points outward") {
    for (Material material : {Material::Glass, Material::Drywall, Material::Wood, Material::Brick, Material::Concrete}) {
        PanelGrid g(material, 28, 22, 0.12f);
        g.remove(5, 7);
        g.remove(6, 8);
        g.remove(0, 0);
        g.remove(12, 21);
        for (uint32_t i = 0; i < (material == Material::Glass ? 7u : 40u); i++) g.hit({(i * 37 % 170) * 0.01f, (i * 53 % 130) * 0.01f}, RIFLE, i % 3 == 0, i);
        if (material != Material::Wood && material != Material::Glass) g.blast({1.2f, 0.6f}, Blast::Strip, 5); // those would be gone
        auto m = build_mesh(g);
        CHECK(faces_its_normal(m.skin));
        CHECK(faces_its_normal(m.edge));
    }
}

TEST_CASE("the edge of a hole is ragged but stays close to its pieces") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    for (int r = 8; r < 14; r++)
        for (int c = 10; c < 16; c++) g.remove(c, r);
    auto m = build_mesh(g);
    int moved = 0;
    for (const Vec3 &p : m.edge.pos) {
        const float x = p.x / 0.03125f, y = p.y / 0.03125f;
        if (std::abs(x - std::round(x)) > 0.02f || std::abs(y - std::round(y)) > 0.02f) moved++;
    }
    CHECK(moved > 40);
    for (const Vec3 &p : m.skin.pos) { // nothing hangs far into the hole
        const bool deep = p.x > 0.6875f && p.x < 0.9375f && p.y > 0.5625f && p.y < 0.8125f;
        CHECK_FALSE(deep);
    }
}

TEST_CASE("whole walls end exactly at their border, so neighbors meet") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    for (int c = 0; c < 32; c += 3) {
        g.remove(c, 0);
        g.remove(c, 23);
    }
    for (int r = 0; r < 24; r += 3) {
        g.remove(0, r);
        g.remove(31, r);
    }
    auto m = build_mesh(g);
    for (const MeshPart *part : {&m.skin, &m.edge}) {
        for (const Vec3 &p : part->pos) {
            CHECK(p.x >= 0);
            CHECK(p.x <= 2.0f);
            CHECK(p.y >= 0);
            CHECK(p.y <= 1.5f);
            CHECK(p.z <= 0);
            CHECK(p.z >= -0.12f);
        }
    }
}

TEST_CASE("dents are pressed into brick and lay the core bare") {
    PanelGrid g(Material::Brick, 28, 22, 0.25f);
    g.hit({1.7f, 1.3f}, RIFLE, false, 1);
    auto m = build_mesh(g);
    float deepest = 0, bare = 0;
    for (size_t i = 0; i < m.skin.pos.size(); i++) {
        const Vec3 p = m.skin.pos[i];
        if (m.skin.normal[i].z < 0) { // the back stays flat and clean
            CHECK(p.z == -0.25f);
            CHECK(m.skin.wear[i].bare == 0);
            continue;
        }
        deepest = std::min(deepest, p.z);
        bare = std::max(bare, m.skin.wear[i].bare);
        if (std::abs(p.x - 1.7f) > 0.3f) CHECK(p.z == 0);
    }
    CHECK(deepest < -0.008f);
    CHECK(deepest > -0.08f);
    CHECK(bare > 0.6f);
}

TEST_CASE("an explosion blackens the wall around it") {
    PanelGrid g(Material::Drywall, 56, 44, 0.12f);
    g.blast({1.75f, 1.2f}, Blast::Strip, 3);
    auto m = build_mesh(g);
    float darkest = 1;
    for (size_t i = 0; i < m.skin.pos.size(); i++) {
        darkest = std::min(darkest, m.skin.wear[i].clean);
        if (m.skin.pos[i].x < 0.2f) CHECK(m.skin.wear[i].clean == 1); // far away it is clean
    }
    CHECK(darkest < 0.6f);
}

TEST_CASE("a wall shot to pieces is still rebuilt quickly") {
    PanelGrid g(Material::Drywall, 56, 44, 0.12f);
    for (uint32_t i = 0; i < 200; i++) g.hit({(i * 37 % 350) * 0.01f, (i * 53 % 275) * 0.01f}, RIFLE, false, i);
    std::vector<double> times;
    for (int i = 0; i < 31; i++) {
        auto t = std::chrono::steady_clock::now();
        auto m = build_mesh(g);
        times.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t).count());
        CHECK(!m.skin.pos.empty());
    }
    std::nth_element(times.begin(), times.begin() + 15, times.end());
    MESSAGE("mesh of a wall with 200 hits: " << times[15] << " ms");
    CHECK(times[15] < 3.0); // about 1.3 ms; a wall with a few holes takes a tenth of that
}

TEST_CASE("textures are measured in meters and continue across neighbors") {
    PanelGrid g(Material::Brick, 14, 11, 0.25f);
    auto m = build_mesh(g, {3.5f, 0});
    for (size_t i = 0; i < m.skin.pos.size(); i++) {
        if (m.skin.normal[i].z < 0) continue;
        CHECK(m.skin.uv[i].x == doctest::Approx(3.5f + m.skin.pos[i].x));
        CHECK(m.skin.uv[i].y == doctest::Approx(-m.skin.pos[i].y));
    }
}

TEST_CASE("baked light stays aligned when the wall changes") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    CHECK(lightmap_size(g).c == 68); // two faces of 32 texels, each with a border
    CHECK(lightmap_size(g).r == 26);
    for (int pass = 0; pass < 2; pass++) {
        auto m = build_mesh(g);
        for (size_t i = 0; i < m.skin.pos.size(); i++) {
            const Vec3 p = m.skin.pos[i];
            const bool front = m.skin.normal[i].z > 0;
            CHECK(m.skin.uv2[i].x * 68 == doctest::Approx((front ? 1 : 35) + p.x * 16));
            CHECK(m.skin.uv2[i].y * 26 == doctest::Approx(1 + p.y * 16));
        }
        for (Vec2 uv : m.edge.uv2) { // broken edges borrow light from the front face only
            CHECK(uv.x * 68 >= 1);
            CHECK(uv.x * 68 <= 33);
            CHECK(uv.y * 26 >= 1);
            CHECK(uv.y * 26 <= 25);
        }
        g.remove(5, 7);
    }
}

TEST_CASE("the largest opening is found and scattered holes are not averaged") {
    PanelGrid g(Material::Drywall, 32, 24, 0.12f);
    CHECK(largest_opening(g).x == 0);
    g.remove(2, 3);
    for (int c = 20; c < 24; c++) g.remove(c, 10);
    CHECK(largest_opening(g).x == doctest::Approx(22));
    CHECK(largest_opening(g).y == doctest::Approx(10.5));
}
