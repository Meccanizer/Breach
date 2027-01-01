#pragma once
#include "core/panel_grid.h"
#include "core/parallel.h"
#include "core/types.h"

#include <cstdint>
#include <vector>

namespace core {

class World;

// What a puff is made of. Dust takes the color of the wall it came from.
enum class Cloud : uint8_t { Smoke, Gun, Dust };

constexpr bool is_dust(Cloud c) { return c >= Cloud::Dust; }
constexpr Cloud dust_of(Material m) { return Cloud(int(Cloud::Dust) + int(m)); }

struct Lamp {
    Vec3 at; // for the sun: the way towards it
    Vec3 color;
    float range = 6;
    bool sun = false;
};

// One soft ball of smoke. It is drawn as a flat picture that faces the viewer.
struct Puff {
    static constexpr int LAMPS = 8;

    Vec3 pos, vel;
    float full = 1;           // radius once it has spread, in meters
    float strength = 1;       // how thick it is at its best, 0 to 1
    float age = 0, life = 1;  // seconds
    float thin = 0;           // share that bullets and explosions have blown away for a moment
    Cloud kind = Cloud::Smoke;
    uint32_t seed = 0;
    Vec3 low, high;           // the free space around it, so it never shows or hides anything on the far side of a wall
    Vec3 light;
    float seen[LAMPS] = {};   // how much of each lamp reaches it
    float sky = 0;            // how open it is above
    float crowd = 0;          // how many others are packed around it; the middle of a cloud is darker

    float radius = 0;         // right now
    void grow();
    float density() const; // strength as it is right now
};

// All smoke and dust. Puffs push each other apart, so they fill a room and flow out through its openings.
class Smoke {
public:
    static constexpr int MOST = 1024;

    // When full, the oldest small cloud makes room. like: a larger one added at the same spot, whose free room is known.
    const Puff &add(Puff puff, const World &world, const Puff *like = nullptr);
    void step(const World &world, const Workers &workers = {});
    void cut(Vec3 from, Vec3 to);                    // a bullet flew along here
    void push(Vec3 at, float reach, const World &world); // something exploded here
    // How much of the view between two points is hidden, 0 to 1.
    float between(Vec3 a, Vec3 b) const;
    // How thick the smoke is right here, per meter, and the average look of it.
    struct Inside {
        float thickness = 0;
        Vec3 light;
        Cloud kind = Cloud::Smoke;
    };
    Inside at(Vec3 pos) const;

    float dust_near(Vec3 at, float reach) const; // in fresh clouds

    void light(Vec3 around, std::vector<Lamp> lamps);
    Vec3 light_at(Vec3 pos, const World &world) const; // what the lamps give a small thing here
    const std::vector<Puff> &puffs() const { return puffs_; }

private:
    void spread(); // pressure between large puffs
    void move(Puff &p, const World &world) const;
    void look_around(Puff &p, int side, const World &world) const;
    void shine(Puff &p, const World &world, uint32_t dice) const;

    std::vector<Puff> puffs_;
    Vec3 around_{0.25f, 0.25f, 0.25f};
    std::vector<Lamp> lamps_;
    uint32_t tick_ = 0;
    size_t oldest_ = 0; // where to look for a small cloud that can make room
    bool any_large_ = false;
    struct Place { // what the pressure needs to know about a puff, packed closely
        Vec3 pos;
        float radius;
        int x, y, z, next;
        Vec3 shove;
        float crowd;
    };
    std::vector<int> first_; // large puffs sorted into cubes of space
    std::vector<Place> places_;
};

} // namespace core
