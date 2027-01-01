#pragma once
#include "core/parallel.h"
#include "core/types.h"

#include <cstdint>
#include <vector>

namespace core {

class World;

// How a small loose piece flies and looks. Chunks are the larger ones, which stay on the floor for a while.
enum class Form : uint8_t { Grit, Spark, Splinter, Flake, Ember, Glint, Chunk };
constexpr int FORMS = 7;

// A chip, a splinter, a spark: drawn as a flat picture that faces the viewer.
struct Bit {
    Vec3 pos, vel;
    Vec3 tone;         // its color
    Vec3 light;        // that falls on it
    float size = 0.02f, high = 1; // meters across, and how high that is as a share of it
    float life = 1, age = 0;      // seconds; below 0 it hasn't started yet
    float turn = 0, spin = 0;     // in the picture, radians
    Form form = Form::Grit;
    uint8_t look = 0;  // what it is made of
    uint32_t seed = 0;
    bool rests = false;
    Vec3 was;          // one step ago

    float radius() const; // how far its middle stays off everything
};

// Small things that fly off walls and furniture. All of them fall, bounce off whatever is in the way, slide and come to
// rest, and fall again when what they lie on is gone. Only for show: every computer has its own.
class Bits {
public:
    static constexpr int MOST = 2048, MOST_CHUNKS = 512;

    void add(Bit bit, const World &world); // when full, the oldest goes
    void step(const World &world, const Workers &workers = {});
    const std::vector<Bit> &small() const { return small_; }
    const std::vector<Bit> &chunks() const { return chunks_; }

private:
    bool move(Bit &b, const World &world) const; // false when there is no place for it
    void step(std::vector<Bit> &all, const World &world, const Workers &workers);

    std::vector<Bit> small_, chunks_;
    std::vector<uint8_t> stays_; // which of them are still there after this step
    size_t oldest_ = 0, oldest_chunk_ = 0;
    uint32_t tick_ = 0, next_ = 1;
};

} // namespace core
