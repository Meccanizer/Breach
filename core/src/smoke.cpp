#include "core/smoke.h"

#include "core/noise.h"
#include "core/world.h"

#include <algorithm>
#include <cmath>

namespace core {
namespace {

using namespace tuning;

constexpr float LARGE = 0.5f;     // puffs this big push each other
constexpr float HIDES_FROM = 0.28f; // smaller ones are only for show
constexpr float SHOOTS = 1.5f;    // m/s: gun smoke faster than this is still on its way out of the barrel
constexpr float APART = 0.52f;    // they settle at this share of their two radii together
constexpr float CUBE = 1.4f;      // at least as wide as two puffs push
constexpr int BUCKETS = 512;

float smooth(float x) {
    x = std::clamp(x, 0.0f, 1.0f);
    return x * x * (3 - 2 * x);
}

float &axis(Vec3 &v, int i) { return i == 0 ? v.x : i == 1 ? v.y : v.z; }
float axis(const Vec3 &v, int i) { return i == 0 ? v.x : i == 1 ? v.y : v.z; }

bool within(const Vec3 &p, const Vec3 &low, const Vec3 &high, float slack) {
    return p.x > low.x - slack && p.y > low.y - slack && p.z > low.z - slack && p.x < high.x + slack && p.y < high.y + slack && p.z < high.z + slack;
}

int bucket(int x, int y, int z) { return int((uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u) % BUCKETS); }

// The nearest the segment comes to p, and where along it (0 to 1).
float distance_to(Vec3 p, Vec3 a, Vec3 way, float length_squared, float &t) {
    t = length_squared > 0 ? std::clamp((p - a).dot(way) / length_squared, 0.0f, 1.0f) : 0.0f;
    return (a + way * t - p).length();
}

} // namespace

void Puff::grow() {
    if (kind == Cloud::Gun) { // a narrow jet that opens up
        const float left = 1 - std::min(1.0f, age / std::min(life * 0.5f, GUN_SMOKE_GROWS));
        radius = full * (0.2f + 0.8f * (1 - left * left));
        return;
    }
    const float grown = std::min(1.0f, age / std::min(life * 0.5f, SMOKE_SPREAD_TIME));
    radius = full * (0.35f + 0.65f * (1 - (1 - grown) * (1 - grown) * (1 - grown)));
}

float Puff::density() const {
    if (kind == Cloud::Gun) // nothing yet at the muzzle, where the sights are
        return strength * smooth(age / std::min(0.25f, life * 0.3f)) * smooth((life - age) / (life * 0.6f)) * (1 - thin);
    const float fade = kind == Cloud::Smoke ? std::min(SMOKE_FADE, life * 0.5f) : life * (full >= LARGE ? 0.6f : 0.8f);
    return strength * smooth(age / 0.12f + 0.3f) * smooth((life - age) / fade) * (1 - thin);
}

const Puff &Smoke::add(Puff p, const World &world, const Puff *like) {
    Puff *gone = nullptr;
    if (int(puffs_.size()) >= MOST) {
        // small clouds take turns; only when there are none does thick smoke have to go
        size_t victim = oldest_ % puffs_.size();
        for (size_t i = 0; i < puffs_.size() && puffs_[victim].kind == Cloud::Smoke; i++) victim = (victim + 1) % puffs_.size();
        oldest_ = victim + 1;
        gone = &puffs_[victim];
    }
    p.grow();
    p.low = p.high = p.pos;
    for (int side = 0; side < 6; side++) {
        if (!like || p.full > like->full) {
            look_around(p, side, world);
            continue;
        }
        const int a = side / 2;
        const float far = p.full * 1.1f;
        if (side % 2) axis(p.high, a) = std::min(axis(like->high, a), axis(p.pos, a) + far);
        else axis(p.low, a) = std::max(axis(like->low, a), axis(p.pos, a) - far);
    }
    p.light = around_;
    for (int i = 0; i < int(lamps_.size()); i++) shine(p, world, uint32_t(i));
    any_large_ |= p.full >= LARGE;
    if (gone) return *gone = p;
    puffs_.push_back(p);
    return puffs_.back();
}

void Smoke::light(Vec3 around, std::vector<Lamp> lamps) {
    around_ = around;
    lamps_ = std::move(lamps);
    if (lamps_.size() > size_t(Puff::LAMPS)) lamps_.resize(Puff::LAMPS);
    for (Puff &p : puffs_) std::fill(std::begin(p.seen), std::end(p.seen), 0.0f);
}

void Smoke::step(const World &world, const Workers &workers) {
    tick_++;
    spread();
    // A long fight must not fill the air with more and more puffs: the more there are, the sooner they go.
    const float much = float(std::count_if(puffs_.begin(), puffs_.end(), [](const Puff &p) { return p.kind == Cloud::Gun; })) / GUN_PUFFS;
    const float hurry = std::max(1.0f, much * much);
    for_each(workers, int(puffs_.size()), [&](int i) {
        Puff &p = puffs_[i];
        p.age += p.kind == Cloud::Gun && p.age > GUN_SMOKE_GROWS ? TICK * hurry : TICK;
        if (p.age >= p.life) return;
        p.grow();
        p.thin = std::max(0.0f, p.thin - TICK / SMOKE_HEALS);
        const uint32_t turn = tick_ + p.seed;
        move(p, world);
        const bool often = p.full >= LARGE && !is_dust(p.kind);
        if (p.kind == Cloud::Gun && p.vel.dot(p.vel) > SHOOTS * SHOOTS) {
            // Refresh opposite sets of bounds on alternating ticks. Movement still sweeps against walls every tick.
            for (int side = int(turn % 2); side < 6; side += 2) look_around(p, side, world);
        } else if (often || turn % 3 == 0) {
            look_around(p, int(turn / (often ? 1 : 3) % 6), world);
        }
        // Small clouds and dust need less frequent lighting checks.
        if (turn % (often ? 2 : 5) == 0) shine(p, world, turn / (often ? 2 : 5));
    });
    size_t kept = 0;
    any_large_ = false;
    for (size_t i = 0; i < puffs_.size(); i++) {
        Puff &p = puffs_[i];
        if (p.age >= p.life) continue;
        any_large_ |= p.full >= LARGE;
        if (kept != i) puffs_[kept] = p;
        kept++;
    }
    puffs_.resize(kept);
}

void Smoke::spread() {
    if (!any_large_) return;
    first_.assign(BUCKETS, -1);
    places_.resize(puffs_.size());
    auto cube = [](float v) { return int(std::floor(v / CUBE)); };
    for (int i = 0; i < int(puffs_.size()); i++) {
        const Puff &a = puffs_[i];
        if (a.full < LARGE) continue;
        Place &here = places_[i];
        here = {a.pos, a.radius, cube(a.pos.x), cube(a.pos.y), cube(a.pos.z), -1, {}, 0};
        // Against everything sorted in so far, so each pair meets once. Half of the puffs take their turn each tick.
        for (int k = (a.seed + tick_) % 2 ? 27 : 0; k < 27; k++) {
            const int x = here.x + k % 3 - 1, y = here.y + k / 3 % 3 - 1, z = here.z + k / 9 - 1;
            for (int j = first_[bucket(x, y, z)]; j >= 0; j = places_[j].next) {
                Place &other = places_[j];
                Vec3 way = here.pos - other.pos;
                const float want = APART * (here.radius + other.radius), square = way.dot(way);
                if (square >= want * want || other.x != x || other.y != y || other.z != z || !within(other.pos, a.low, a.high, 0.05f)) continue;
                float gap = std::sqrt(square);
                if (gap < 1e-3f) { // on top of each other: part in some direction
                    way = Vec3{chance(a.seed, 1, 7) - 0.5f, chance(a.seed, 2, 7) - 0.5f, chance(a.seed, 3, 7) - 0.5f};
                    gap = std::max(1e-3f, way.length());
                }
                const Vec3 shove = way * (SMOKE_PRESSURE * 2 * TICK * (1 - std::min(1.0f, gap / want)) / gap);
                here.crowd += 2; // each pair meets every other tick
                other.crowd += 2;
                here.shove = here.shove + shove;
                other.shove = other.shove - shove;
            }
        }
        int &home = first_[bucket(here.x, here.y, here.z)];
        here.next = home;
        home = i;
    }
    for (int i = 0; i < int(puffs_.size()); i++)
        if (puffs_[i].full >= LARGE) {
            puffs_[i].vel = puffs_[i].vel + places_[i].shove * (is_dust(puffs_[i].kind) ? DUST_PRESSURE : puffs_[i].kind == Cloud::Gun ? GUN_SMOKE_PRESSURE : 1.0f);
            puffs_[i].crowd += (places_[i].crowd - puffs_[i].crowd) * 0.06f;
        }
}

void Smoke::look_around(Puff &p, int side, const World &world) const {
    const int a = side / 2;
    const float sign = side % 2 ? 1.0f : -1.0f, far = p.full * 1.1f;
    Vec3 way;
    axis(way, a) = sign * far;
    const float free = std::min(1.0f, world.touch(p.pos, way).share) * far;
    axis(side % 2 ? p.high : p.low, a) = axis(p.pos, a) + sign * free;
}

void Smoke::move(Puff &p, const World &world) const {
    const bool large = p.full >= LARGE;
    if (p.kind == Cloud::Gun && p.vel.dot(p.vel) > 0.25f) p.vel = p.vel * std::exp(-GUN_SMOKE_DRAG * TICK);
    else p.vel = p.vel * (large ? 1 - 1.7f * TICK : 1 - 2.6f * TICK);
    if (p.kind != Cloud::Smoke) p.vel.y += (p.kind == Cloud::Gun ? GUN_SMOKE_RISES : p.age > DUST_HANGS ? -DUST_SINKS : 0.0f) * TICK; // warm smoke rises, dust settles
    if (large) {
        // slow stirring, and some room between its middle and the walls
        const int beat = int(p.age * 0.8f);
        p.vel = p.vel + Vec3{chance(p.seed, beat, 1) - 0.5f, (chance(p.seed, beat, 2) - 0.5f) * 0.6f, chance(p.seed, beat, 3) - 0.5f} * (0.35f * TICK);
        const float room = 0.45f * p.radius;
        for (int a = 0; a < 3; a++) {
            const float below = axis(p.pos, a) - axis(p.low, a), above = axis(p.high, a) - axis(p.pos, a);
            if (below < room) axis(p.vel, a) += SMOKE_PRESSURE * 0.5f * TICK * (1 - below / room);
            if (above < room) axis(p.vel, a) -= SMOKE_PRESSURE * 0.5f * TICK * (1 - above / room);
        }
    }
    const Vec3 step = p.vel * TICK;
    const float length = step.length();
    if (length < 1e-5f) return;
    constexpr float SKIN = 0.04f;
    const Touch hit = world.touch(p.pos, step * ((length + SKIN) / length));
    if (hit.share > 1) {
        p.pos = p.pos + step;
    } else {
        p.pos = p.pos + step * (std::max(0.0f, hit.share * (length + SKIN) - SKIN) / length);
        const float into = p.vel.dot(hit.normal);
        if (into < 0) p.vel = p.vel - hit.normal * (into * 1.1f);
    }
}

void Smoke::shine(Puff &p, const World &world, uint32_t dice) const {
    if (lamps_.empty()) {
        p.light = around_;
        return;
    }
    const int which = int(dice % lamps_.size());
    const Lamp &lamp = lamps_[which];
    // a different spot of the puff every time, so half a puff in a sunbeam ends up half lit
    const float r = p.radius * 1.1f;
    const Vec3 spot = p.pos + Vec3{chance(p.seed, int(dice), 4) - 0.5f, chance(p.seed, int(dice), 5) - 0.5f, chance(p.seed, int(dice), 6) - 0.5f} * r;
    const Vec3 from = within(spot, p.low, p.high, -0.02f) ? spot : p.pos;
    const bool lit = lamp.sun ? world.lets_light(from, from + lamp.at.normalized() * 40) : (lamp.at - from).length() < lamp.range && world.lets_light(from, lamp.at);
    const float share = p.age < 0.05f ? 1.0f : 0.3f;
    p.seen[which] += ((lit ? 1.0f : 0.0f) - p.seen[which]) * share;
    if (dice % 3 == 0) p.sky += ((world.lets_light(from, from + Vec3{0, 40, 0}) ? 1.0f : 0.0f) - p.sky) * share;
    p.light = around_ + Vec3{0.96f, 1, 1.04f} * (SKY_LIGHT * p.sky);
    for (int i = 0; i < int(lamps_.size()); i++) {
        if (p.seen[i] < 0.004f) continue;
        float fall = 1;
        if (!lamps_[i].sun) {
            const float far = std::min(1.0f, (lamps_[i].at - p.pos).length() / lamps_[i].range);
            fall = (1 - far) * (1 - far);
        }
        p.light = p.light + lamps_[i].color * (p.seen[i] * fall);
    }
}

Vec3 Smoke::light_at(Vec3 pos, const World &world) const {
    Vec3 sum = around_;
    for (const Lamp &lamp : lamps_) {
        const Vec3 way = lamp.sun ? lamp.at.normalized() * 40 : lamp.at - pos;
        const float far = lamp.sun ? 0 : way.length() / lamp.range;
        if (far < 1 && world.lets_light(pos, pos + way)) sum = sum + lamp.color * ((1 - far) * (1 - far));
    }
    return sum;
}

void Smoke::cut(Vec3 from, Vec3 to) {
    if (!any_large_) return;
    const Vec3 way = to - from;
    const float square = way.dot(way);
    for (Puff &p : puffs_) {
        if (p.full < LARGE) continue;
        const float reach = 0.95f * p.radius;
        float t;
        const float gap = distance_to(p.pos, from, way, square, t);
        if (gap >= reach || !within(from + way * t, p.low, p.high, 0.05f)) continue;
        const float share = 1 - gap / reach;
        const float much = is_dust(p.kind) ? DUST_CUT : p.kind == Cloud::Gun ? GUN_SMOKE_CUT : 1.0f;
        p.thin = std::min(0.95f, p.thin + SMOKE_CUT * much * (0.35f + 0.65f * share));
        if (gap > 0.01f) p.vel = p.vel + (p.pos - (from + way * t)) * (0.5f * much * share / gap);
    }
}

float Smoke::dust_near(Vec3 at, float reach) const {
    float sum = 0;
    for (const Puff &p : puffs_) {
        if (!is_dust(p.kind) || p.full < HIDES_FROM) continue;
        const Vec3 off = p.pos - at;
        if (off.dot(off) < reach * reach && within(at, p.low, p.high, 0.1f)) sum += p.density();
        if (sum >= DUST_HEAP) break; // more makes no difference
    }
    return sum;
}

void Smoke::push(Vec3 at, float reach, const World &world) {
    for (Puff &p : puffs_) {
        const Vec3 way = p.pos - at;
        const float gap = way.length();
        if (gap >= reach || (gap > 0.1f && world.touch(at, way).share <= 1)) continue;
        const float share = 1 - gap / reach;
        p.thin = std::min(0.95f, p.thin + share * 0.9f);
        p.vel = p.vel + (gap > 0.01f ? way * (1 / gap) : Vec3{0, 1, 0}) * (SMOKE_BLAST * share);
    }
}

float Smoke::between(Vec3 a, Vec3 b) const {
    const Vec3 way = b - a;
    const float square = way.dot(way), length = std::sqrt(square);
    float thick = 0;
    for (const Puff &p : puffs_) {
        if (p.full < HIDES_FROM) continue;
        const float r = p.radius;
        float t;
        const float gap = distance_to(p.pos, a, way, square, t);
        if (gap >= r || !within(a + way * t, p.low, p.high, 0.05f)) continue;
        // the part of the ball the line goes through, as a share of its full width
        const float half = std::sqrt(r * r - gap * gap), middle = length > 0 ? (p.pos - a).dot(way) / length : 0;
        const float inside = std::max(0.0f, std::min(length, middle + half) - std::max(0.0f, middle - half)) / (2 * r);
        thick += SMOKE_THICK * p.density() * inside * std::sqrt(std::max(0.0f, 1 - gap * gap / (r * r)));
        if (thick > 8) break;
    }
    return 1 - std::exp(-thick);
}

Smoke::Inside Smoke::at(Vec3 pos) const {
    Inside sum;
    float most = 0;
    for (const Puff &p : puffs_) {
        const float r = p.radius, gap = (p.pos - pos).length();
        if (gap >= r || !within(pos, p.low, p.high, 0.05f)) continue;
        const float here = SMOKE_THICK * p.density() * (1 - gap * gap / (r * r)) / (2 * r);
        sum.thickness += here;
        sum.light = sum.light + p.light * here;
        if (here > most) {
            most = here;
            sum.kind = p.kind;
        }
    }
    if (sum.thickness > 0) sum.light = sum.light * (1 / sum.thickness);
    return sum;
}

} // namespace core
