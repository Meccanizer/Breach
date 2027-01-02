#include "core/panel_grid.h"

#include "core/noise.h"
#include "core/tuning.h"

#include <algorithm>
#include <cmath>

namespace core {
namespace {

enum class Opening { None, CrawlHole, Doorway, Everything };

Opening opening_for(Material m, Blast kind) {
    const bool heavy = kind == Blast::Heavy;
    switch (m) {
        case Material::Glass:
        case Material::Blind:
        case Material::Wood: return Opening::Everything;
        case Material::Drywall: return heavy ? Opening::Everything : Opening::Doorway;
        case Material::Brick: return heavy ? Opening::Doorway : Opening::CrawlHole;
        case Material::Concrete: return heavy ? Opening::CrawlHole : Opening::None;
    }
    return Opening::None;
}

} // namespace

float piece_size(Material m) {
    if (m == Material::Blind) return tuning::SLAT;
    return m == Material::Brick || m == Material::Concrete ? tuning::LARGE_PIECE : tuning::SMALL_PIECE;
}

PanelGrid::PanelGrid(Material m, int cols, int rows, float thickness)
        : material_(m), cols_(std::max(cols, 1)), rows_(std::max(rows, 1)), thickness_(thickness),
          solid_count_(cols_ * rows_), pieces_(size_t(cols_) * rows_, 1), wear_(size_t(cols_) * rows_, 0) {}

bool PanelGrid::remove(int c, int r) {
    if (!solid(c, r)) return false;
    pieces_[index(c, r)] = 0;
    solid_count_--;
    removed_.push_back({c, r});
    return true;
}

std::vector<Cell> PanelGrid::take_removed(std::vector<Cell> *fallen) {
    if (fallen) *fallen = std::move(fallen_);
    fallen_.clear();
    return std::exchange(removed_, {});
}

std::vector<Cell> PanelGrid::remove_all() {
    std::vector<Cell> gone;
    for (int r = 0; r < rows_; r++)
        for (int c = 0; c < cols_; c++)
            if (remove(c, r)) gone.push_back({c, r});
    return gone;
}

std::vector<Cell> PanelGrid::remove_inside() {
    std::vector<Cell> gone;
    for (int r = 1; r < rows_ - 1; r++)
        for (int c = 1; c < cols_ - 1; c++)
            if (remove(c, r)) gone.push_back({c, r});
    return gone;
}

void PanelGrid::leave_out(const Rect &gap) {
    never_.resize(pieces_.size(), 0);
    for (int r = std::max(gap.r, 0); r < std::min(gap.r + gap.h, rows_); r++) {
        for (int c = std::max(gap.c, 0); c < std::min(gap.c + gap.w, cols_); c++) {
            if (!solid(c, r)) continue;
            pieces_[index(c, r)] = 0;
            never_[index(c, r)] = 1;
            solid_count_--;
            left_out_++;
        }
    }
}

bool PanelGrid::any_torn(Area within) const {
    const float p = piece();
    const int c0 = std::clamp(int(std::floor(within.low.x / p)), 0, cols_ - 1), c1 = std::clamp(int(std::floor(within.high.x / p)), 0, cols_ - 1);
    const int r0 = std::clamp(int(std::floor(within.low.y / p)), 0, rows_ - 1), r1 = std::clamp(int(std::floor(within.high.y / p)), 0, rows_ - 1);
    for (int r = r0; r <= r1; r++)
        for (int c = c0; c <= c1; c++)
            if (torn(c, r)) return true;
    return false;
}

Hit PanelGrid::hit(Vec2 at, const BulletDef &gun, bool from_back, uint32_t seed) {
    const int c = int(std::floor(at.x / piece())), r = int(std::floor(at.y / piece()));
    if (!solid(c, r)) return Hit::None;
    switch (material_) {
        case Material::Glass: {
            const float hole = gun.hole * tuning::GLASS_HOLE + 0.03f;
            tear(at, hole, seed);
            dent(at, hole * 1.5f + 0.06f, 0, 0, false); // cracks, seen from both sides
            dent(at, hole * 1.5f + 0.06f, 0, 0, true);
            drop_loose();
            return give_way() ? Hit::Shattered : Hit::Opened;
        }
        case Material::Blind:
            tear(at, gun.hole * 0.75f, seed);
            drop_loose();
            return Hit::Opened;
        case Material::Wood:
        case Material::Drywall:
            tear(at, gun.hole, seed);
            // the surface comes off around the hole, more where the bullet leaves
            dent(at, gun.hole * 1.25f + 0.02f, 0, 0, from_back);
            dent(at, gun.hole * 1.7f + 0.03f, 0, 0, !from_back);
            drop_loose();
            return give_way() ? Hit::Shattered : Hit::Opened;
        case Material::Brick: {
            const float strength = std::min(1.0f, std::sqrt(gun.wall_wear / 120.0f));
            dent(at, 0.045f + 0.07f * strength, 0.008f + 0.03f * strength, tuning::BRICK_DENT, from_back);
            if (!stops(gun)) dent(at, 0.16f, 0.045f, tuning::BRICK_DENT, !from_back);
            if (!wear_down(c, r, gun.wall_wear)) return Hit::Mark;
            const Vec2 middle{(c + 0.5f) * piece(), (r + 0.5f) * piece()};
            dent(middle, 0.15f, 0.04f, tuning::BRICK_DENT, from_back);
            dent(middle, 0.17f, 0.05f, tuning::BRICK_DENT, !from_back);
            drop_loose();
            return Hit::Opened;
        }
        default: {
            const float strength = std::min(1.0f, std::sqrt(gun.wall_wear / 120.0f));
            dent(at, 0.03f + 0.05f * strength, 0.006f + 0.012f * strength, tuning::CONCRETE_DENT, from_back);
            return Hit::Mark;
        }
    }
}

// Takes the struck piece and, by chance, those around it.
void PanelGrid::tear(Vec2 at, float radius, uint32_t seed) {
    const float p = piece(), reach = radius * 1.4f;
    const bool wood = material_ == Material::Wood;
    const bool upright = hinge_ >= 0 || cols_ * 2 < rows_;
    const float along = wood ? 1.52f : 1.0f, across = wood ? 0.78f : 1.0f;
    const float stretch_x = upright ? across : along, stretch_y = upright ? along : across;
    const int hit_c = int(std::floor(at.x / p)), hit_r = int(std::floor(at.y / p));
    for (int r = int(std::floor((at.y - reach * stretch_y) / p)); r <= int(std::floor((at.y + reach * stretch_y) / p)); r++) {
        for (int c = int(std::floor((at.x - reach * stretch_x) / p)); c <= int(std::floor((at.x + reach * stretch_x) / p)); c++) {
            const float dx = ((c + 0.5f) * p - at.x) / stretch_x, dy = ((r + 0.5f) * p - at.y) / stretch_y;
            const float limit = radius * (0.6f + 0.8f * chance(seed, c, r));
            if ((c == hit_c && r == hit_r) || dx * dx + dy * dy < limit * limit) remove(c, r);
        }
    }
    remove(hit_c, hit_r);
}

bool PanelGrid::wear_down(int c, int r, int amount) {
    static constexpr int SIDE[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
    auto wear = [&](int x, int y, int more) {
        if (solid(x, y)) wear_[index(x, y)] = uint8_t(std::min(255, wear_[index(x, y)] + more));
    };
    wear(c, r, amount);
    for (const int *side : SIDE) wear(c + side[0], r + side[1], amount / 2);
    if (wear_[index(c, r)] < tuning::BRICK_TOUGHNESS) return false;
    remove(c, r);
    for (const int *side : SIDE) {
        const int x = c + side[0], y = r + side[1];
        if (solid(x, y) && wear_[index(x, y)] >= tuning::BRICK_TOUGHNESS * tuning::WEAKENED) remove(x, y);
    }
    return true;
}

// Hits close together share one crater that grows, so the list stays short.
void PanelGrid::dent(Vec2 at, float radius, float depth, float deepest, bool back) {
    for (Dent &d : dents_) {
        const float dx = d.at.x - at.x, dy = d.at.y - at.y, near = 0.45f * std::max(d.radius, radius);
        if (d.back != back || dx * dx + dy * dy > near * near) continue;
        d.depth = std::min(deepest, std::max(d.depth, depth) + depth * 0.35f);
        d.radius = std::min(std::max(d.radius, radius) * 1.06f, std::max(d.radius, 0.2f));
        return;
    }
    const Dent fresh{at, radius, depth, back};
    if (int(dents_.size()) < tuning::MOST_DENTS) {
        dents_.push_back(fresh);
    } else {
        dents_[oldest_dent_] = fresh;
        oldest_dent_ = (oldest_dent_ + 1) % dents_.size();
    }
}

void PanelGrid::drop_loose() {
    if (solid_count_ == 0) return;
    std::vector<uint8_t> held(pieces_.size(), 0);
    std::vector<int> queue;
    queue.reserve(pieces_.size());
    auto reach = [&](int c, int r) {
        if (!solid(c, r) || held[index(c, r)]) return;
        held[index(c, r)] = 1;
        queue.push_back(int(index(c, r)));
    };
    const bool blind = material_ == Material::Blind, door = hinge_ >= 0 && material_ != Material::Glass; // a pane sits in the door's frame
    for (int c = 0; c < cols_ && !door; c++) {
        if (!blind) reach(c, 0);
        reach(c, rows_ - 1);
    }
    for (int r = 0; r < rows_ && !blind && !post_; r++) {
        if ((!door || hinge_ == 0) && free_end_ != 0) reach(0, r);
        if ((!door || hinge_ > 0) && free_end_ != cols_ - 1) reach(cols_ - 1, r);
    }
    for (size_t i = 0; i < queue.size(); i++) {
        const int c = queue[i] % cols_, r = queue[i] / cols_;
        reach(c + 1, r);
        reach(c - 1, r);
        reach(c, r + 1);
        reach(c, r - 1);
    }
    if (int(queue.size()) == solid_count_) return;
    for (int r = 0; r < rows_; r++)
        for (int c = 0; c < cols_; c++)
            if (!held[index(c, r)] && remove(c, r)) fallen_.push_back({c, r});
}

void PanelGrid::drop_end(bool right) {
    free_end_ = right ? cols_ - 1 : 0;
    drop_loose();
    free_end_ = -1;
}

bool PanelGrid::give_way() {
    const int total = cols_ * rows_;
    if (hinge_ >= 0) { // wood or glass
        if (100LL * missing() < int64_t(total - left_out_) * tuning::DOOR_BREAK_PERCENT) return false;
    } else if (material_ != Material::Glass || solid_count_ >= total * tuning::GLASS_HOLDS) {
        return false;
    }
    const auto rest = remove_all();
    fallen_.insert(fallen_.end(), rest.begin(), rest.end());
    return true;
}

Vec2 PanelGrid::blast_half(Blast kind) const {
    if (slab_) {
        const Vec2 wall = kind == Blast::Heavy ? tuning::DOORWAY : tuning::CRAWL_HOLE;
        const float radius = std::sqrt(wall.x * wall.y) * 0.5f * tuning::SLAB_SCALE;
        return {radius, radius};
    }
    switch (opening_for(material_, kind)) {
        case Opening::Doorway: return tuning::DOORWAY * 0.5f;
        case Opening::CrawlHole: return tuning::CRAWL_HOLE * 0.5f;
        default: return {};
    }
}

Vec2 PanelGrid::blast_middle(Vec2 center, Vec2 half, Area within) const {
    if (slab_) return center; // no sill to snap to, clip against the structural rim
    auto fit = [](float at, float half_size, float low, float high) { return high - low <= 2 * half_size ? (low + high) * 0.5f : std::clamp(at, low + half_size, high - half_size); };
    Vec2 middle{fit(center.x, half.x, within.low.x, within.high.x), fit(center.y, half.y, within.low.y, within.high.y)};
    if (middle.y - half.y <= within.low.y + tuning::FLOOR_SNAP) middle.y = within.low.y + half.y;
    return middle;
}

std::vector<Cell> PanelGrid::blast(Vec2 center, Blast kind, uint32_t seed, Area within) {
    if (slab_) return break_open(center, blast_half(kind), seed);
    const Opening opening = opening_for(material_, kind);
    if (opening == Opening::Everything) return remove_all();
    if (within.high.x <= within.low.x) within = {{0, 0}, {cols_ * piece(), rows_ * piece()}};
    if (opening == Opening::None) {
        const Vec2 half = tuning::CRAWL_HOLE * 0.4f;
        blacken(blast_middle(center, half, within), half);
        return {};
    }
    const Vec2 half = blast_half(kind);
    return break_open(blast_middle(center, half, within), half, seed);
}

Vec2 PanelGrid::beside_half(Blast kind) const {
    const Vec2 half = blast_half(kind);
    if (half.x > 0 || material_ == Material::Concrete) return half;
    return tuning::DOORWAY * 0.5f; // only the wall that was hit itself is blown away whole
}

std::vector<Cell> PanelGrid::blast_beside(Vec2 middle, Blast kind, uint32_t seed) {
    const Vec2 half = beside_half(kind);
    if (half.x == 0) {
        blacken(middle, tuning::CRAWL_HOLE * 0.4f);
        return {};
    }
    return break_open(middle, half, seed);
}

void PanelGrid::blacken(Vec2 middle, Vec2 half) {
    scorches_.push_back({middle, half});
    if (scorches_.size() > 8) scorches_.erase(scorches_.begin());
}

std::vector<Cell> PanelGrid::break_open(Vec2 middle, Vec2 half, uint32_t seed) {
    return tear_out(middle, {middle, half, blast_rim(), piece()}, seed, [](Vec2 at) { return at; });
}

std::vector<Cell> PanelGrid::blast_on(Vec2 mark, const Hole &hole, uint32_t seed, const std::function<Vec2(Vec2)> &onto) {
    return tear_out(mark, hole, seed, onto);
}

std::vector<Cell> PanelGrid::tear_out(Vec2 mark, const Hole &hole, uint32_t seed, const std::function<Vec2(Vec2)> &onto) {
    const Vec2 half = hole.half, middle = mark;
    blacken(middle, half);
    const bool on_floor = !slab_ && hole.middle.y - half.y <= 0.01f;
    // A rounded box whose rim wanders in and out.
    const size_t before = removed_.size();
    const float p = piece();
    for (int r = 0; r < rows_; r++) {
        for (int c = 0; c < cols_; c++) {
            const Vec2 at = onto({(c + 0.5f) * p, (r + 0.5f) * p});
            const float x = at.x - hole.middle.x, y = at.y - hole.middle.y;
            const float out = hole.rim * (0.65f * wander(seed, x * 4, y * 4) +
                0.35f * chance(seed + 1, int(std::floor(at.x / hole.piece)), int(std::floor(at.y / hole.piece))));
            const float dx = std::max(0.0f, std::abs(x) - out) / half.x;
            float dy = std::max(0.0f, std::abs(y) - out) / half.y;
            if (on_floor && y < 0) dy *= 0.5f; // as wide at the bottom as in the middle
            if (dx * dx * dx * dx + dy * dy * dy * dy < 1) remove(c, r);
        }
    }
    if (material_ == Material::Glass && hinge_ < 0 && removed_.size() > before) remove_all(); // a door's glass goes by the doors' rule
    // the surface breaks off in patches along the rim
    const float deepest = material_ == Material::Brick ? tuning::BRICK_DENT : material_ == Material::Concrete ? tuning::CONCRETE_DENT : 0;
    static constexpr float WAY[16][2] = {{1, 0}, {.92f, .38f}, {.71f, .71f}, {.38f, .92f}, {0, 1}, {-.38f, .92f}, {-.71f, .71f}, {-.92f, .38f},
            {-1, 0}, {-.92f, -.38f}, {-.71f, -.71f}, {-.38f, -.92f}, {0, -1}, {.38f, -.92f}, {.71f, -.71f}, {.92f, -.38f}};
    for (int i = 0; i < 16; i++) {
        for (int back = 0; back < 2; back++) {
            const float out = 1.1f + 0.25f * chance(seed + 2, i, back), size = 0.09f + 0.16f * chance(seed + 3, i, back);
            const float square = std::max(std::abs(WAY[i][0]), std::abs(WAY[i][1])); // from a circle out to the box
            const Vec2 at{middle.x + WAY[i][0] / square * half.x * out, middle.y + WAY[i][1] / square * half.y * out};
            if (at.x > -size && at.y > -size && at.x < cols_ * p + size && at.y < rows_ * p + size) dent(at, size, deepest * 0.8f, deepest, back == 1);
        }
    }
    if (post_) drop_slivers();
    drop_loose();
    give_way();
    return std::vector<Cell>(removed_.begin() + before, removed_.end());
}

void PanelGrid::drop_slivers() {
    for (int r = 0; r < rows_ && cols_ > 1; r++)
        for (int c = 0; c < cols_; c++)
            if (solid(c, r) && !solid(c - 1, r) && !solid(c + 1, r)) remove(c, r);
}

std::vector<uint8_t> PanelGrid::to_bits() const {
    std::vector<uint8_t> bits((pieces_.size() + 7) / 8, 0);
    for (size_t i = 0; i < pieces_.size(); i++)
        if (pieces_[i]) bits[i / 8] |= uint8_t(1u << (i % 8));
    return bits;
}

void PanelGrid::from_bits(const std::vector<uint8_t> &bits) {
    if (bits.size() != (pieces_.size() + 7) / 8) return;
    solid_count_ = 0;
    for (size_t i = 0; i < pieces_.size(); i++) {
        pieces_[i] = (bits[i / 8] >> (i % 8)) & 1;
        solid_count_ += pieces_[i];
    }
}

} // namespace core
