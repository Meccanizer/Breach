#pragma once
#include "core/types.h"

#include <cstdint>

namespace core {

// Where a bullet struck a person.
enum class Zone : uint8_t { Head, Chest, Belly, Arm, Leg };
inline constexpr int ZONES = 5;
inline constexpr float ZONE_SHARE[ZONES] = {2.2f, 0.81f, 0.68f, 0.47f, 0.5f}; // of the bullet's damage. Lower all but the head for longer fights

// A head struck from right in front takes this much instead. It falls to the share above between the two distances.
inline constexpr float HEAD_CLOSE = 4.0f, CLOSE_TO = 4.0f, CLOSE_UNTIL = 7.0f; // meters

enum class Vest : uint8_t { None, Light, Heavy };

struct ArmorDef {
    float stops; // share of a hit it takes
    float lasts; // damage it can take in all
};
inline constexpr ArmorDef HELMET{0.75f, 60};
inline constexpr ArmorDef VESTS[] = {{0, 0}, {0.45f, 60}, {0.65f, 140}};

// How well each gun gets through armor, in the order of GUNS. 1 ignores it.
inline constexpr float PIERCES[] = {0.20f, 0.25f, 0.60f, 0.55f, 0.80f, 0.15f, 0.30f, 0.55f, 0.25f, 0.70f, 0.55f, 0.50f, 0.62f, 0.20f, 0.52f, 0.10f, 0.30f}; // and fist, butt
inline constexpr float BLAST_PIERCES = 0.5f;

// What keeps a person alive.
struct Vitals {
    float health = 100;
    float helmet = 0; // damage it can still take; 0 is none
    float vest = 0;
    Vest kind = Vest::None;

    // The remaining absorption belongs only to pellets of the shell that broke it.
    uint32_t protected_shot = 0;
    float shell_budget = 0;
    void wear_helmet() {
        helmet = HELMET.lasts;
        protected_shot = 0;
        shell_budget = 0;
    }
    bool helmet_protects(uint32_t shot) const {
        return helmet > 0 || (shot && shot == protected_shot && shell_budget > 0);
    }
    void wear(Vest v) {
        kind = v;
        vest = VESTS[int(v)].lasts;
    }
    bool dead() const { return health <= 0; }

    // damage: what the bullet still had when it struck. gun: place in GUNS, below 0 for a blast, which strikes everywhere.
    // far: meters it had flown. Returns the health it cost.
    float hurt(int gun, Zone zone, float damage, float far, uint32_t shot = 0);
};

// A piece of a person bullets can strike: everything within `radius` of the line from a to b.
struct BodyPart {
    Vec3 a, b;
    float radius = 0;
    Zone zone = Zone::Chest;
};

// How far along `delta` a straight move from `pos` meets it, as a share; above 1 if it doesn't.
float meet(const BodyPart &part, Vec3 pos, Vec3 delta);

} // namespace core
