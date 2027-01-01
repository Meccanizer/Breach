#include "core/bits.h"

#include "core/noise.h"
#include "core/world.h"

#include <algorithm>
#include <cmath>

namespace core {
namespace {

struct Flight {
    float pull;   // m/s^2
    float air;    // share of its speed lost per second
    float bounce; // share of the speed it comes back with
    float slide;  // share of the speed along the surface it keeps at each touch
};
constexpr Flight FLIGHTS[FORMS] = {
        {9.8f, 0.9f, 0.30f, 0.6f},  // grit
        {9.8f, 1.6f, 0.45f, 0.8f},  // spark
        {9.8f, 1.1f, 0.25f, 0.55f}, // splinter
        {4.0f, 3.6f, 0.0f, 0.4f},   // flake: paper, which the air carries
        {2.2f, 2.0f, 0.15f, 0.5f},  // ember
        {9.8f, 0.6f, 0.35f, 0.65f}, // glint
        {9.8f, 0.15f, 0.28f, 0.6f}, // chunk
};
constexpr float FLAT = 0.6f;    // on anything steeper it goes on sliding
constexpr float CALM = 0.35f;   // m/s: slower than this it comes to rest
constexpr int LOOKS = 10;       // ticks between two looks at what holds it up
constexpr float DEEPEST = -40;  // meters: below every house

} // namespace

float Bit::radius() const { return std::clamp(size * high * 0.5f, 0.004f, 0.08f); }

void Bits::add(Bit b, const World &world) {
    b.seed = next_++;
    b.was = b.pos;
    b.age = std::min(b.age, 0.0f);
    const Touch here = world.touch(b.pos, {0, -1e-4f, 0});
    if (here.within) { // it came out of a wall: put it in front of the nearest side
        b.pos = b.was = b.pos + here.out * (here.deep + b.radius());
        if (world.touch(b.pos, {0, -1e-4f, 0}).within) return;
    }
    std::vector<Bit> &all = b.form == Form::Chunk ? chunks_ : small_;
    size_t &oldest = b.form == Form::Chunk ? oldest_chunk_ : oldest_;
    if (int(all.size()) < (b.form == Form::Chunk ? MOST_CHUNKS : MOST)) {
        all.push_back(b);
        return;
    }
    oldest %= all.size();
    all[oldest++] = b;
}

void Bits::step(const World &world, const Workers &workers) {
    tick_++;
    step(small_, world, workers);
    step(chunks_, world, workers);
}

void Bits::step(std::vector<Bit> &all, const World &world, const Workers &workers) {
    stays_.resize(all.size());
    for_each(workers, int(all.size()), [&](int i) {
        Bit &b = all[i];
        b.age += TICK;
        stays_[i] = b.age < b.life && (b.age <= 0 || move(b, world)) && b.pos.y >= DEEPEST;
    });
    size_t kept = 0;
    for (size_t i = 0; i < all.size(); i++) {
        if (!stays_[i]) continue;
        if (kept != i) all[kept] = all[i];
        kept++;
    }
    all.resize(kept);
}

bool Bits::move(Bit &b, const World &world) const {
    b.was = b.pos;
    const float radius = b.radius();
    if (b.rests) {
        if ((tick_ + b.seed) % LOOKS) return true;
        const Touch under = world.touch(b.pos, {0, -(radius + 0.02f), 0});
        if (under.within) { // a door or something else was pushed into it
            b.pos = b.pos + under.out * (under.deep + radius);
            if (world.touch(b.pos, {0, -1e-4f, 0}).within) return false;
        } else if (under.share <= 1) {
            return true;
        }
        b.rests = false;
    }
    const Flight &how = FLIGHTS[int(b.form)];
    b.vel.y -= how.pull * TICK;
    b.vel = b.vel * (1 - how.air * TICK);
    if (b.form == Form::Flake || b.form == Form::Ember) { // it sways on its way down
        const float way = b.age * (3 + 2 * chance(b.seed, 1, 5)) + 6.2831853f * chance(b.seed, 2, 5);
        b.vel = b.vel + Vec3{std::sin(way), 0, std::cos(way * 0.9f)} * (1.3f * TICK);
    }
    b.turn += b.spin * TICK;
    float left = TICK;
    for (int i = 0; i < 3 && left > 1e-5f; i++) {
        const Vec3 step = b.vel * left;
        const float length = step.length();
        if (length < 1e-6f) break;
        const Touch hit = world.touch(b.pos, step * ((length + radius) / length));
        if (hit.share > 1) {
            b.pos = b.pos + step;
            break;
        }
        if (hit.within) { // something moved over it
            b.pos = b.pos + hit.out * (hit.deep + radius);
            return !world.touch(b.pos, {0, -1e-4f, 0}).within;
        }
        // it stops a radius in front of the surface, unless something else is there
        const float way = hit.share * (length + radius);
        const Vec3 there = b.pos + step * (way / length) + hit.normal * radius, off = there - b.pos;
        if (world.touch(b.pos, off).share > 1) b.pos = there;
        left *= 1 - std::min(1.0f, std::max(0.0f, way - radius) / length);
        const float into = b.vel.dot(hit.normal);
        if (into >= 0) break;
        const Vec3 along = b.vel - hit.normal * into;
        const float back = -into > 0.5f ? -into * how.bounce : 0;
        b.vel = along * (-into > 0.5f ? how.slide : 0.9f) + hit.normal * back;
        b.spin *= 0.6f;
        if (hit.normal.y > FLAT && back < CALM && along.length() * how.slide < CALM) {
            b.vel = {};
            b.spin = 0;
            b.rests = true;
            b.light = world.light_at(b.pos + Vec3{0, 0.03f, 0});
            break;
        }
    }
    // the light changes on a long way
    if (b.form == Form::Chunk && !b.rests && (tick_ + b.seed) % 12 == 0) b.light = world.light_at(b.pos);
    return true;
}

} // namespace core
