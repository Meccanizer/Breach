#pragma once
#include "core/tuning.h"
#include "core/types.h"

#include <cstdint>
#include <utility>
#include <vector>

namespace core {

enum class Material : uint8_t { Glass, Wood, Drywall, Brick, Concrete, Blind };

// What a bullet did to the piece it struck.
enum class Hit : uint8_t { None, Mark, Opened, Shattered };

enum class Blast : uint8_t { Strip, Heavy };

float piece_size(Material m);

// Where something struck a wall without going all the way: a shallow crater, or torn paper around a hole. For looks only.
struct Dent {
    Vec2 at; // meters from the lower-left corner
    float radius = 0, depth = 0;
    bool back = false; // on the back face
};

struct Area {
    Vec2 low, high;
};

// A block of pieces: column, row, width and height.
struct Rect {
    int c, r, w, h;
};

// The middle and half the size of a spot blackened by an explosion.
struct Scorch {
    Vec2 at, half;
};

// One breakable wall, floor or ceiling, divided into square pieces.
// Column 0, row 0 is the lower-left piece seen from the front.
class PanelGrid {
public:
    PanelGrid(Material m, int cols, int rows, float thickness);

    Material material() const { return material_; }
    int cols() const { return cols_; }
    int rows() const { return rows_; }
    float thickness() const { return thickness_; }
    float piece() const { return piece_size(material_); }
    int solid_count() const { return solid_count_; }
    int missing() const { return cols_ * rows_ - left_out_ - solid_count_; } // pieces that are broken
    bool is_frame() const { return left_out_ > 0; }
    // Pieces that were never there, as between the bars of a window frame. Only before anything breaks.
    void leave_out(const Rect &gap);
    void hang(bool right_hinge) { hinge_ = right_hinge ? cols_ - 1 : 0; } // a door: only its hinges hold it
    void lay_flat() { slab_ = true; } // a single floor and ceiling share this grid
    bool torn(int c, int r) const { return inside(c, r) && !pieces_[index(c, r)] && (never_.empty() || !never_[index(c, r)]); }
    bool any_torn(Area within) const; // is a piece gone there?
    bool solid(int c, int r) const { return inside(c, r) && pieces_[index(c, r)]; }

    // at is measured in meters from the lower-left corner; from_back: the bullet struck the back face.
    // seed decides how the hole tears; the same seed always gives the same hole.
    Hit hit(Vec2 at, const BulletDef &gun, bool from_back, uint32_t seed);
    bool stops(const BulletDef &gun) const { return material_ == Material::Concrete || (material_ == Material::Brick && !gun.through_brick); }
    bool remove(int c, int r); // takes out one piece
    std::vector<Cell> remove_all();
    std::vector<Cell> remove_inside(); // all but the border

    // center is measured from the lower-left corner. Returns the pieces that were removed.
    // The same seed always tears the same hole. The opening is kept within `within`, or within this panel if it's empty.
    std::vector<Cell> blast(Vec2 center, Blast kind, uint32_t seed, Area within = {});
    // The part of a neighbor's blast that reaches this panel. middle comes from blast_middle().
    std::vector<Cell> blast_beside(Vec2 middle, Blast kind, uint32_t seed);
    // Half the size of the opening a blast makes; {0, 0} if none.
    Vec2 blast_half(Blast kind) const;
    Vec2 blast_middle(Vec2 center, Vec2 half, Area within) const;
    float blast_rim() const { return slab_ ? tuning::RAGGED * tuning::SLAB_SCALE : tuning::RAGGED; }

    const std::vector<Dent> &dents() const { return dents_; }
    const std::vector<Scorch> &scorches() const { return scorches_; }

    // Every piece that went since the last call, for throwing debris.
    bool any_removed() const { return !removed_.empty(); }
    std::vector<Cell> take_removed() { return std::exchange(removed_, {}); }

    // One bit per piece, for sending the whole wall at once.
    std::vector<uint8_t> to_bits() const;
    void from_bits(const std::vector<uint8_t> &bits);

private:
    bool inside(int c, int r) const { return c >= 0 && r >= 0 && c < cols_ && r < rows_; }
    size_t index(int c, int r) const { return size_t(r) * cols_ + c; }
    std::vector<Cell> break_open(Vec2 middle, Vec2 half, uint32_t seed);
    void blacken(Vec2 middle, Vec2 half);
    void tear(Vec2 at, float radius, uint32_t seed);
    bool wear_down(int c, int r, int amount); // true when the piece gives way
    void dent(Vec2 at, float radius, float depth, float deepest, bool back);
    void drop_loose(); // takes out whatever no longer hangs on to the panel's border, a blind's top or a door's hinges
    bool give_way();   // true when so little of a pane or a door was left that the rest fell too

    Material material_;
    int cols_, rows_;
    float thickness_;
    int solid_count_;
    int left_out_ = 0;
    bool slab_ = false;
    int hinge_ = -1; // the column a door hangs by
    std::vector<uint8_t> never_; // left out; empty when nothing is
    std::vector<uint8_t> pieces_;
    std::vector<Cell> removed_;
    std::vector<uint8_t> wear_; // for materials that need several hits
    std::vector<Dent> dents_;
    size_t oldest_dent_ = 0;
    std::vector<Scorch> scorches_;
};

} // namespace core
