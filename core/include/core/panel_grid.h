#pragma once
#include "core/tuning.h"
#include "core/types.h"

#include <cstdint>
#include <functional>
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

// An opening as a blast tears it into a wall, in that wall's measures.
struct Hole {
    Vec2 middle, half;
    float rim = 0, piece = 0; // how far its edge wanders, and the size of the pieces it breaks along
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
    void stand_as_post() { post_ = true; } // a corner post: only floor and ceiling hold it
    bool is_post() const { return post_; }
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
    // Tears a neighbor's hole on into this post, so that the edge runs on over the seam. onto takes a spot on this panel
    // into the hole's measures. mark is the middle of the opening as seen here, for the soot and the broken surface.
    std::vector<Cell> blast_on(Vec2 mark, const Hole &hole, uint32_t seed, const std::function<Vec2(Vec2)> &onto);
    // Half the size of the opening a blast makes; {0, 0} if none.
    Vec2 blast_half(Blast kind) const;
    void drop_end(bool right); // where the post at this end has opened, that side holds nothing any more
    Vec2 beside_half(Blast kind) const; // of the part of a neighbor's blast that reaches this panel
    Vec2 blast_middle(Vec2 center, Vec2 half, Area within) const;
    float blast_rim() const { return slab_ ? tuning::RAGGED * tuning::SLAB_SCALE : tuning::RAGGED; }

    const std::vector<Dent> &dents() const { return dents_; }
    const std::vector<Scorch> &scorches() const { return scorches_; }

    // Every piece that went since the last call, for throwing debris.
    bool any_removed() const { return !removed_.empty(); }
    // fallen receives the subset that lost support in this damage batch, if requested.
    std::vector<Cell> take_removed(std::vector<Cell> *fallen = nullptr);

    // One bit per piece, for sending the whole wall at once.
    std::vector<uint8_t> to_bits() const;
    void from_bits(const std::vector<uint8_t> &bits);

private:
    bool inside(int c, int r) const { return c >= 0 && r >= 0 && c < cols_ && r < rows_; }
    size_t index(int c, int r) const { return size_t(r) * cols_ + c; }
    std::vector<Cell> break_open(Vec2 middle, Vec2 half, uint32_t seed);
    // Takes out what lies within the hole. mark and half are the opening as seen here.
    std::vector<Cell> tear_out(Vec2 mark, const Hole &hole, uint32_t seed, const std::function<Vec2(Vec2)> &onto);
    void drop_slivers(); // what is left of a post only one piece wide goes too
    void blacken(Vec2 middle, Vec2 half);
    void tear(Vec2 at, float radius, uint32_t seed);
    bool wear_down(int c, int r, int amount); // true when the piece gives way
    void dent(Vec2 at, float radius, float depth, float deepest, bool back);
    void drop_loose(); // takes out whatever no longer hangs on to the panel's border, a blind's top, a door's hinges or a post's floor and ceiling
    bool give_way();   // true when so little of a pane or a door was left that the rest fell too

    Material material_;
    int cols_, rows_;
    float thickness_;
    int solid_count_;
    int left_out_ = 0;
    bool slab_ = false;
    bool post_ = false;
    int free_end_ = -1; // only while drop_end() looks: the column whose side doesn't hold
    int hinge_ = -1; // the column a door hangs by
    std::vector<uint8_t> never_; // left out; empty when nothing is
    std::vector<uint8_t> pieces_;
    std::vector<Cell> removed_;
    std::vector<Cell> fallen_;
    std::vector<uint8_t> wear_; // for materials that need several hits
    std::vector<Dent> dents_;
    size_t oldest_dent_ = 0;
    std::vector<Scorch> scorches_;
};

} // namespace core
