#include "core/panel_mesh.h"

#include "core/noise.h"

#include <algorithm>
#include <cmath>

namespace core {
namespace {

constexpr float BORDER = 1; // texels around each face in the baked-light picture
constexpr float FINE = 0.03125f; // meters: pieces next to damage are divided this far
constexpr uint32_t SHAPE = 77;   // outlines depend only on where they are, so they hold still while a hole grows

// How a material breaks, as shares of a piece.
struct Break {
    float recess; // the surface gives way this much further than the core
    float lip;    // the core sticks out this far
    float smooth; // how strongly steps are rounded off, 0..1
    float jagged; // how rough the outline is, as a share of FINE
};

Break break_of(Material m) {
    switch (m) {
        case Material::Wood: return {0.08f, 0.30f, 0.40f, 0.35f};
        case Material::Drywall: return {0.10f, 0.14f, 0.55f, 0.30f};
        case Material::Blind: return {0.0f, 0.0f, 0.10f, 0.40f};
        case Material::Brick: return {0.08f, 0.14f, 0.35f, 0.32f};
        case Material::Concrete: return {0.08f, 0.16f, 0.50f, 0.35f};
        default: return {0.0f, 0.0f, 0.15f, 0.60f}; // glass: sharp corners
    }
}

Vec3 cross(Vec3 a, Vec3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }

void add_vertex(MeshPart &m, Vec3 pos, Vec3 normal, Vec3 tangent, Vec2 uv, Vec2 uv2, Wear wear) {
    m.pos.push_back(pos);
    m.normal.push_back(normal);
    m.tangent.push_back(tangent);
    m.uv.push_back(uv);
    m.uv2.push_back(uv2);
    m.wear.push_back(wear);
}

// Corners run clockwise when seen from the front.
void add_quad(MeshPart &m, const Vec3 (&p)[4], Vec3 normal, Vec3 tangent, const Vec2 (&uv)[4], const Vec2 (&uv2)[4], const Wear (&wear)[4]) {
    const int s = int(m.pos.size());
    for (int i = 0; i < 4; i++) add_vertex(m, p[i], normal, tangent, uv[i], uv2[i], wear[i]);
    for (int i : {0, 1, 2, 0, 2, 3}) m.index.push_back(s + i);
}

void reserve(MeshPart &m, size_t vertices) {
    m.pos.reserve(vertices);
    m.normal.reserve(vertices);
    m.tangent.reserve(vertices);
    m.uv.reserve(vertices);
    m.uv2.reserve(vertices);
    m.wear.reserve(vertices);
    m.index.reserve(vertices * 4);
}

// Covers every marked cell with few rectangles.
std::vector<Rect> cover(int cols, int rows, std::vector<uint8_t> marked) {
    auto at = [&](int c, int r) -> uint8_t & { return marked[size_t(r) * cols + c]; };
    std::vector<Rect> rects;
    for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
            if (!at(c, r)) continue;
            int w = 1, h = 1;
            while (c + w < cols && at(c + w, r)) w++;
            auto row_free = [&](int y) {
                for (int x = c; x < c + w; x++)
                    if (!at(x, y)) return false;
                return true;
            };
            while (r + h < rows && row_free(r + h)) h++;
            for (int y = r; y < r + h; y++)
                for (int x = c; x < c + w; x++) at(x, y) = 0;
            rects.push_back({c, r, w, h});
        }
    }
    return rects;
}

enum Ring { FRONT, BACK, LIP }; // the outline on either face, and halfway through the wall
enum Detail : uint8_t { OPEN, WHOLE, TINTED, ROUGH };

class Builder {
public:
    Builder(const PanelGrid &grid, Vec2 texture_offset)
            : g(grid), offset(texture_offset), cols(g.cols()), rows(g.rows()), p(g.piece()), depth(g.thickness()),
              n(int(std::lround(p / FINE))), fine(p / n), w(cols * n + 1), h(rows * n + 1),
              breaks(break_of(g.material())) {
        face_w = std::ceil(cols * p * LIGHT_TEXELS_PER_M);
        atlas = lightmap_size(g);
    }

    PanelMesh build() {
        damaged = g.solid_count() < cols * rows || !g.dents().empty() || !g.scorches().empty();
        if (damaged) {
            find_outline();
            press_dents();
            blacken();
            reserve(out.skin, 9000);
            reserve(out.edge, 9000);
        }
        for (int side = 0; side < 2; side++) add_face(side);
        if (damaged) add_broken_edges();
        add_outer_sides();
        return std::move(out);
    }

private:
    const PanelGrid &g;
    const Vec2 offset;
    const int cols, rows;
    const float p, depth;
    const int n;      // fine steps per piece
    const float fine; // their size
    const int w, h;   // fine corners across and up
    const Break breaks;
    bool damaged = false;
    float face_w = 0;
    Cell atlas;
    PanelMesh out;

    // for every corner between pieces
    std::vector<uint8_t> mixed;  // touches both open and solid pieces
    std::vector<Vec2> rounded;   // how far the outline moves from here
    std::vector<Vec2> way_open;  // which way the hole lies
    std::vector<Vec2> shift[3];  // where that corner goes on each ring, in meters
    std::vector<float> clean;
    // for every fine corner of each face
    std::vector<float> dent[2], bare[2];
    std::vector<int> made[2]; // the vertex already there, or -1
    std::vector<uint8_t> detail[2]; // for every piece

    size_t corner(int c, int r) const { return size_t(r) * (cols + 1) + c; }
    size_t spot(int i, int j) const { return size_t(j) * w + i; }

    // Is the line from this corner toward a side part of a hole's outline?
    bool outlined(int c, int r, int dc, int dr) const {
        if (dc) {
            const int x = dc > 0 ? c : c - 1;
            return x >= 0 && x < cols && r > 0 && r < rows && g.solid(x, r - 1) != g.solid(x, r);
        }
        const int y = dr > 0 ? r : r - 1;
        return y >= 0 && y < rows && c > 0 && c < cols && g.solid(c - 1, y) != g.solid(c, y);
    }

    // Rounds off the steps between pieces.
    void find_outline() {
        const size_t corners = size_t(cols + 1) * (rows + 1);
        mixed.assign(corners, 0);
        rounded.assign(corners, {});
        way_open.assign(corners, {});
        static constexpr int SIDE[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
        struct Turn {
            int c, r;
            size_t at, a, b;
            Vec2 away; // from this corner to the middle of its two neighbors, in pieces
        };
        std::vector<Turn> turns;
        for (int r = 0; r <= rows; r++) {
            for (int c = 0; c <= cols; c++) {
                int open = 0, solid = 0;
                Vec2 way;
                for (int k = 0; k < 4; k++) {
                    const int x = c - (k & 1), y = r - (k >> 1);
                    if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
                    const bool full = g.solid(x, y);
                    if (!full && !g.torn(x, y)) continue; // the straight side of a bar
                    (full ? solid : open)++;
                    const float sign = full ? -1.0f : 1.0f;
                    way.x += k & 1 ? -sign : sign;
                    way.y += k >> 1 ? -sign : sign;
                }
                if (!open || !solid) continue;
                const size_t at = corner(c, r);
                mixed[at] = 1;
                const float length = std::sqrt(way.x * way.x + way.y * way.y);
                if (length > 0) way_open[at] = {way.x / length, way.y / length};
                int next[4], count = 0;
                for (int k = 0; k < 4; k++)
                    if (outlined(c, r, SIDE[k][0], SIDE[k][1])) next[count++] = k;
                if (count != 2) continue; // on the panel's border, or where two holes touch
                const int *a = SIDE[next[0]], *b = SIDE[next[1]];
                turns.push_back({c, r, at, corner(c + a[0], r + a[1]), corner(c + b[0], r + b[1]), {(a[0] + b[0]) * 0.5f, (a[1] + b[1]) * 0.5f}});
            }
        }
        std::vector<Vec2> next(turns.size());
        for (int pass = 0; pass < 2; pass++) {
            for (size_t i = 0; i < turns.size(); i++) {
                const Turn &t = turns[i];
                const Vec2 here = rounded[t.at], a = rounded[t.a], b = rounded[t.b];
                next[i] = {here.x + breaks.smooth * (t.away.x + (a.x + b.x) * 0.5f - here.x), here.y + breaks.smooth * (t.away.y + (a.y + b.y) * 0.5f - here.y)};
            }
            for (size_t i = 0; i < turns.size(); i++) rounded[turns[i].at] = next[i];
        }
        for (int ring = 0; ring < 3; ring++) {
            shift[ring].assign(corners, {});
            for (int r = 0; r <= rows; r++) {
                for (int c = 0; c <= cols; c++) {
                    const size_t k = corner(c, r);
                    if (!mixed[k]) continue;
                    const float dice = 0.3f + 1.4f * chance(SHAPE + 11 * ring, c, r), push = ring == LIP ? breaks.lip * dice : -breaks.recess * dice;
                    shift[ring][k] = {p * std::clamp(rounded[k].x + way_open[k].x * push, -0.32f, 0.32f), p * std::clamp(rounded[k].y + way_open[k].y * push, -0.32f, 0.32f)};
                }
            }
        }
    }

    void press_dents() {
        for (int side = 0; side < 2; side++) {
            dent[side].assign(size_t(w) * h, 0);
            bare[side].assign(size_t(w) * h, 0);
        }
        for (const Dent &d : g.dents()) {
            const float reach = d.radius * 1.25f;
            const int i0 = std::max(0, int((d.at.x - reach) / fine)), i1 = std::min(w - 1, int((d.at.x + reach) / fine) + 1);
            const int j0 = std::max(0, int((d.at.y - reach) / fine)), j1 = std::min(h - 1, int((d.at.y + reach) / fine) + 1);
            for (int j = j0; j <= j1; j++) {
                for (int i = i0; i <= i1; i++) {
                    const float x = i * fine - d.at.x, y = j * fine - d.at.y;
                    const float away = x * x + y * y;
                    if (away >= reach * reach) continue;
                    const float radius = d.radius * (0.75f + 0.5f * wander(SHAPE + d.back, i * 0.45f, j * 0.45f));
                    const float share = 1 - away / (radius * radius);
                    if (share <= 0) continue;
                    float &deep = dent[d.back][spot(i, j)], &skinned = bare[d.back][spot(i, j)];
                    deep = std::max(deep, d.depth * share * (0.7f + 0.6f * chance(SHAPE, i, j)));
                    skinned = std::max(skinned, std::min(1.0f, share * 1.6f));
                }
            }
        }
    }

    void blacken() {
        if (g.scorches().empty()) return;
        clean.assign(size_t(cols + 1) * (rows + 1), 1);
        for (const Scorch &s : g.scorches()) {
            for (int r = 0; r <= rows; r++) {
                for (int c = 0; c <= cols; c++) {
                    const float x = std::max(0.0f, std::abs(c * p - s.at.x) - s.half.x * 0.9f), y = std::max(0.0f, std::abs(r * p - s.at.y) - s.half.y * 0.9f);
                    const float reach = tuning::SCORCH * (0.45f + 0.9f * wander(SHAPE + 5, c * p * 5, r * p * 5));
                    const float soot = 1 - std::sqrt(x * x + y * y) / reach;
                    if (soot > 0.03f) clean[corner(c, r)] = std::min(clean[corner(c, r)], 1 - 0.8f * soot);
                }
            }
        }
    }

    // Mixes the values of the four piece corners around a fine corner.
    template <typename Value>
    float between(int i, int j, Value value) const {
        const int c = std::min(i / n, cols - 1), r = std::min(j / n, rows - 1);
        const float u = float(i - c * n) / n, v = float(j - r * n) / n;
        float sum = 0;
        if (u < 1 && v < 1) sum += value(c, r) * (1 - u) * (1 - v);
        if (u > 0 && v < 1) sum += value(c + 1, r) * u * (1 - v);
        if (u < 1 && v > 0) sum += value(c, r + 1) * (1 - u) * v;
        if (u > 0 && v > 0) sum += value(c + 1, r + 1) * u * v;
        return sum;
    }

    // Which way the hole lies from a fine corner on its outline; {0, 0} anywhere else.
    Vec2 outline_way(int i, int j) const {
        if ((i % n && j % n) || !damaged) return {};
        bool open = false, full = false;
        Vec2 way;
        for (int k = 0; k < 4; k++) {
            const int x = i - (k & 1), y = j - (k >> 1);
            if (x < 0 || y < 0 || x >= w - 1 || y >= h - 1) continue;
            const bool solid = g.solid(x / n, y / n);
            if (!solid && !g.torn(x / n, y / n)) continue;
            (solid ? full : open) = true;
            const float sign = solid ? -1.0f : 1.0f;
            way.x += k & 1 ? -sign : sign;
            way.y += k >> 1 ? -sign : sign;
        }
        if (!open || !full) return {};
        const float length = std::sqrt(way.x * way.x + way.y * way.y);
        return length > 0 ? Vec2{way.x / length, way.y / length} : Vec2{0, 1e-6f};
    }

    // Where a fine corner ends up on one of the three rings.
    Vec2 place(int i, int j, Ring ring) const {
        Vec2 at{i * fine, j * fine};
        if (!damaged) return at;
        const int c = std::min(i / n, cols - 1), r = std::min(j / n, rows - 1);
        const size_t k = corner(c, r), above = k + cols + 1;
        if (!(mixed[k] | mixed[k + 1] | mixed[above] | mixed[above + 1])) return at;
        const float u = float(i - c * n) / n, v = float(j - r * n) / n;
        const Vec2 *move = shift[ring].data();
        const float ww[4] = {(1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v};
        // in and out of the hole only, never along its outline, so the steps can't fold over each other
        const Vec2 way = outline_way(i, j);
        const float jag = way.x != 0 || way.y != 0 ? breaks.jagged * fine * (2 * chance(SHAPE + 1 + (g.material() == Material::Glass ? 0 : int(ring)), i, j) - 1) : 0;
        if (i > 0 && i < w - 1) at.x += move[k].x * ww[0] + move[k + 1].x * ww[1] + move[above].x * ww[2] + move[above + 1].x * ww[3] + way.x * jag;
        if (j > 0 && j < h - 1) at.y += move[k].y * ww[0] + move[k + 1].y * ww[1] + move[above].y * ww[2] + move[above + 1].y * ww[3] + way.y * jag;
        return {std::clamp(at.x, 0.0f, cols * p), std::clamp(at.y, 0.0f, rows * p)};
    }

    float clean_at(int i, int j) const {
        return clean.empty() ? 1.0f : between(i, j, [&](int c, int r) { return clean[corner(c, r)]; });
    }

    Vec3 on_face(int i, int j, int side) const {
        const Vec2 at = place(i, j, side ? BACK : FRONT);
        const float deep = damaged ? std::min(dent[side][spot(i, j)], depth * 0.4f) : 0;
        return {at.x, at.y, side ? deep - depth : -deep};
    }

    Vec2 light(float x, float y, bool front) const {
        const float start = front ? BORDER : face_w + 3 * BORDER;
        return {(start + x * LIGHT_TEXELS_PER_M) / atlas.c, (BORDER + y * LIGHT_TEXELS_PER_M) / atlas.r};
    }

    int face_vertex(int i, int j, int side) {
        int &known = made[side][spot(i, j)];
        if (known >= 0) return known;
        const Vec3 at = on_face(i, j, side);
        const std::vector<float> &deep = dent[side];
        const float right = deep[spot(std::min(i + 1, w - 1), j)], left = deep[spot(std::max(i - 1, 0), j)];
        const float above = deep[spot(i, std::min(j + 1, h - 1))], below = deep[spot(i, std::max(j - 1, 0))];
        const float facing = side ? -1.0f : 1.0f;
        const Vec3 normal = right != left || above != below ? Vec3{(right - left) / (2 * fine), (above - below) / (2 * fine), facing}.normalized() : Vec3{0, 0, facing};
        Wear wear{clean_at(i, j), bare[side][spot(i, j)]};
        const Vec2 way = outline_way(i, j);
        if (way.x != 0 || way.y != 0) wear.bare = std::max(wear.bare, 0.8f);
        known = int(out.skin.pos.size());
        add_vertex(out.skin, at, normal, {facing, 0, 0}, {offset.x + facing * at.x, offset.y - at.y}, light(at.x, at.y, !side), wear);
        return known;
    }

    Detail detail_of(int c, int r, int side) const {
        if (!g.solid(c, r)) return OPEN;
        if (!damaged) return WHOLE;
        for (int k = 0; k < 4; k++)
            if (mixed[corner(c + (k & 1), r + (k >> 1))]) return ROUGH;
        for (int j = r * n; j <= r * n + n; j++)
            for (int i = c * n; i <= c * n + n; i++)
                if (bare[side][spot(i, j)] > 0) return ROUGH;
        for (int k = 0; k < 4 && !clean.empty(); k++)
            if (clean[corner(c + (k & 1), r + (k >> 1))] < 1) return TINTED;
        return WHOLE;
    }

    void add_face(int side) {
        std::vector<uint8_t> &kind = detail[side];
        std::vector<uint8_t> whole(size_t(cols) * rows, 0);
        kind.resize(whole.size());
        if (damaged) made[side].assign(size_t(w) * h, -1);
        for (int r = 0; r < rows; r++) {
            for (int c = 0; c < cols; c++) {
                const Detail d = detail_of(c, r, side);
                kind[size_t(r) * cols + c] = d;
                whole[size_t(r) * cols + c] = d == WHOLE;
                if (d != TINTED && d != ROUGH) continue;
                const int step = d == ROUGH ? 1 : n;
                for (int j = r * n; j < r * n + n; j += step) {
                    for (int i = c * n; i < c * n + n; i += step) {
                        const int a = face_vertex(i, j, side), b = face_vertex(i, j + step, side), e = face_vertex(i + step, j + step, side), f = face_vertex(i + step, j, side);
                        // cut along whichever diagonal keeps both halves the right way round
                        const std::vector<Vec3> &at = out.skin.pos;
                        auto turn = [&](int x, int y, int z) { return (at[y].x - at[x].x) * (at[z].y - at[x].y) - (at[y].y - at[x].y) * (at[z].x - at[x].x); };
                        const bool first = std::max(turn(a, b, e), turn(a, e, f)) <= std::max(turn(a, b, f), turn(b, e, f));
                        const int t[2][6] = {{a, b, e, a, e, f}, {a, b, f, b, e, f}};
                        for (int k = 0; k < 6; k += 3) {
                            const int *v = t[first ? 0 : 1] + k;
                            out.skin.index.push_back(v[0]);
                            out.skin.index.push_back(v[side ? 2 : 1]);
                            out.skin.index.push_back(v[side ? 1 : 2]);
                        }
                    }
                }
            }
        }
        for (const Rect &r : cover(cols, rows, std::move(whole))) {
            const float x0 = r.c * p, x1 = (r.c + r.w) * p, y0 = r.r * p, y1 = (r.r + r.h) * p, z = -depth;
            const float u = offset.x, v = offset.y;
            if (!side)
                add_quad(out.skin, {{x0, y0, 0}, {x0, y1, 0}, {x1, y1, 0}, {x1, y0, 0}}, {0, 0, 1}, {1, 0, 0},
                        {{u + x0, v - y0}, {u + x0, v - y1}, {u + x1, v - y1}, {u + x1, v - y0}},
                        {light(x0, y0, true), light(x0, y1, true), light(x1, y1, true), light(x1, y0, true)}, {});
            else
                add_quad(out.skin, {{x1, y0, z}, {x1, y1, z}, {x0, y1, z}, {x0, y0, z}}, {0, 0, -1}, {-1, 0, 0},
                        {{u - x1, v - y0}, {u - x1, v - y1}, {u - x0, v - y1}, {u - x0, v - y0}},
                        {light(x1, y0, false), light(x1, y1, false), light(x0, y1, false), light(x0, y0, false)}, {});
        }
    }

    // A strip of the wall's inside from a-b to c-d, facing the way given.
    void add_strip(Vec3 a, Vec3 b, Vec3 c, Vec3 d, Vec3 facing, Vec2 light_a, Vec2 light_b, Wear wear_a, Wear wear_b) {
        const Vec3 one = cross(b - a, c - a), two = cross(c - a, d - a);
        const float side_one = one.dot(facing), side_two = two.dot(facing);
        const bool level = std::abs(facing.y) > 0.5f;
        auto uv = [&](Vec3 v) { return level ? Vec2{v.x, v.z} : Vec2{-v.z, -v.y}; };
        const Vec3 tangent = level ? Vec3{1, 0, 0} : Vec3{0, 0, facing.x > 0 ? -1.0f : 1.0f};
        // clockwise as seen from where it faces
        const bool flat = one.dot(two) > 1e-12f;
        if (flat && side_one < 0 && side_two < 0) {
            add_quad(out.edge, {a, b, c, d}, ((one + two) * -1).normalized(), tangent, {uv(a), uv(b), uv(c), uv(d)}, {light_a, light_b, light_b, light_a}, {wear_a, wear_b, wear_b, wear_a});
        } else if (flat && side_one > 0 && side_two > 0) {
            add_quad(out.edge, {a, d, c, b}, (one + two).normalized(), tangent, {uv(a), uv(d), uv(c), uv(b)}, {light_a, light_a, light_b, light_b}, {wear_a, wear_a, wear_b, wear_b});
        } else { // a sharply bent one: each half gets its own direction
            add_half(a, b, c, one, side_one, tangent, uv(a), uv(b), uv(c), light_a, light_b, light_b, wear_a, wear_b, wear_b);
            add_half(a, c, d, two, side_two, tangent, uv(a), uv(c), uv(d), light_a, light_b, light_a, wear_a, wear_b, wear_a);
        }
    }

    void add_half(Vec3 a, Vec3 b, Vec3 c, Vec3 normal, float side, Vec3 tangent, Vec2 ua, Vec2 ub, Vec2 uc, Vec2 la, Vec2 lb, Vec2 lc, Wear wa, Wear wb, Wear wc) {
        if (normal.dot(normal) < 1e-13f) return; // too thin to see
        normal = normal.normalized() * (side > 0 ? 1.0f : -1.0f);
        const int s = int(out.edge.pos.size());
        add_vertex(out.edge, a, normal, tangent, ua, la, wa);
        add_vertex(out.edge, b, normal, tangent, ub, lb, wb);
        add_vertex(out.edge, c, normal, tangent, uc, lc, wc);
        for (int i : {0, side > 0 ? 2 : 1, side > 0 ? 1 : 2}) out.edge.index.push_back(s + i);
    }

    // One fine step of a hole's outline: where it lies on both faces and on the rough lip halfway through.
    struct Rim {
        Vec3 front, lip, back;
        Vec2 light;
        Wear wear;
    };

    Rim rim(int i, int j, Vec3 facing) const {
        const float in = 0.5f / LIGHT_TEXELS_PER_M; // light is taken half a texel onto the solid side
        const Vec2 at = place(i, j, LIP), way = outline_way(i, j);
        const float bare = way.x != 0 || way.y != 0 ? 1.0f : 0.0f; // the straight side of a bar still has its paint
        return {on_face(i, j, 0), {at.x, at.y, -depth * (0.3f + 0.4f * chance(SHAPE + 9, i, j))}, on_face(i, j, 1),
                light(i * fine - facing.x * in, j * fine - facing.y * in, true), {clean_at(i, j), bare}};
    }

    // Two strips of broken core along one piece.
    void add_broken_side(int i, int j, int di, int dj, Vec3 facing) {
        Rim a = rim(i, j, facing);
        for (int k = 0; k < n; k++) {
            const Rim b = rim(i += di, j += dj, facing);
            add_strip(a.front, b.front, b.lip, a.lip, facing, a.light, b.light, a.wear, b.wear);
            add_strip(a.lip, b.lip, b.back, a.back, facing, a.light, b.light, a.wear, b.wear);
            a = b;
        }
    }

    void add_broken_edges() {
        for (int r = 1; r < rows; r++) {
            for (int c = 0; c < cols; c++) {
                const bool below = g.solid(c, r - 1);
                if (below != g.solid(c, r)) add_broken_side(c * n, r * n, 1, 0, {0, below ? 1.0f : -1.0f, 0});
            }
        }
        for (int c = 1; c < cols; c++) {
            for (int r = 0; r < rows; r++) {
                const bool left = g.solid(c - 1, r);
                if (left != g.solid(c, r)) add_broken_side(c * n, r * n, 0, 1, {left ? 1.0f : -1.0f, 0, 0});
            }
        }
    }

    // The four sides of the whole panel, usually hidden by its neighbors.
    void add_outer_sides() {
        const float in = 0.5f / LIGHT_TEXELS_PER_M;
        for (int side = 0; side < 4; side++) {
            const bool level = side < 2, far = side & 1;
            const int length = level ? cols : rows, line = far ? (level ? rows : cols) : 0;
            const float sign = far ? 1.0f : -1.0f;
            const Vec3 facing = level ? Vec3{0, sign, 0} : Vec3{sign, 0, 0};
            auto kind = [&](int k) {
                const int c = level ? k : (far ? cols - 1 : 0), r = level ? (far ? rows - 1 : 0) : k;
                return std::max(detail[0][size_t(r) * cols + c], detail[1][size_t(r) * cols + c]);
            };
            auto step = [&](int a, int b) { // in fine steps along the side
                const int i0 = level ? a : line * n, j0 = level ? line * n : a, i1 = level ? b : line * n, j1 = level ? line * n : b;
                const Vec2 la = light(i0 * fine - facing.x * in, j0 * fine - facing.y * in, true), lb = light(i1 * fine - facing.x * in, j1 * fine - facing.y * in, true);
                add_strip(on_face(i0, j0, 0), on_face(i1, j1, 0), on_face(i1, j1, 1), on_face(i0, j0, 1), facing, la, lb, {clean_at(i0, j0), 1}, {clean_at(i1, j1), 1});
            };
            for (int k = 0; k < length;) {
                const int start = k, is = kind(k++);
                if (is == OPEN) continue;
                if (is == WHOLE) {
                    while (k < length && kind(k) == WHOLE) k++;
                    step(start * n, k * n);
                } else {
                    for (int f = 0; f < n; f++) step(start * n + f, start * n + f + 1);
                }
            }
        }
    }
};

} // namespace

std::vector<Rect> solid_rects(const PanelGrid &g) {
    std::vector<uint8_t> solid(size_t(g.cols()) * g.rows());
    for (int r = 0; r < g.rows(); r++)
        for (int c = 0; c < g.cols(); c++) solid[size_t(r) * g.cols() + c] = g.solid(c, r);
    return cover(g.cols(), g.rows(), std::move(solid));
}

Vec2 largest_opening(const PanelGrid &g) {
    const int cols = g.cols(), rows = g.rows();
    std::vector<uint8_t> seen(size_t(cols) * rows, 0);
    std::vector<Cell> queue;
    size_t most = 0;
    Vec2 middle;
    for (int start = 0; start < cols * rows; start++) {
        if (seen[start] || !g.torn(start % cols, start / cols)) continue;
        // spread out from here to every open neighbor
        queue.assign(1, {start % cols, start / cols});
        seen[start] = 1;
        float x = 0, y = 0;
        for (size_t i = 0; i < queue.size(); i++) {
            const Cell at = queue[i];
            x += at.c + 0.5f;
            y += at.r + 0.5f;
            const Cell next[4] = {{at.c - 1, at.r}, {at.c + 1, at.r}, {at.c, at.r - 1}, {at.c, at.r + 1}};
            for (const Cell &n : next) {
                if (n.c < 0 || n.r < 0 || n.c >= cols || n.r >= rows || !g.torn(n.c, n.r)) continue;
                uint8_t &mark = seen[size_t(n.r) * cols + n.c];
                if (!mark) queue.push_back(n);
                mark = 1;
            }
        }
        if (queue.size() > most) {
            most = queue.size();
            middle = {x / queue.size(), y / queue.size()};
        }
    }
    return middle;
}

Cell lightmap_size(const PanelGrid &g) {
    const int w = int(std::ceil(g.cols() * g.piece() * LIGHT_TEXELS_PER_M)), h = int(std::ceil(g.rows() * g.piece() * LIGHT_TEXELS_PER_M));
    return {2 * (w + 2), h + 2};
}

PanelMesh build_mesh(const PanelGrid &g, Vec2 texture_offset) {
    return Builder(g, texture_offset).build();
}

} // namespace core
