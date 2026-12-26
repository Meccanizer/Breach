#pragma once
#include <cmath>
#include <cstdint>

// Dice that give the same numbers on every machine.
namespace core {

// Mixes the inputs into an even 0..1 value.
inline float chance(uint32_t seed, int c, int r) {
    uint32_t h = seed * 0x9E3779B1u ^ uint32_t(c) * 0x85EBCA77u ^ uint32_t(r) * 0xC2B2AE3Du;
    h ^= h >> 15;
    h *= 0x2C1B3C6Du;
    h ^= h >> 12;
    h *= 0x297A2D39u;
    h ^= h >> 15;
    return float(h >> 8) / float(1u << 24);
}

// Smoothly changing 0..1 values, for outlines that wander instead of jumping. One bump per unit.
inline float wander(uint32_t seed, float x, float y) {
    const float fx = std::floor(x), fy = std::floor(y);
    const int c = int(fx), r = int(fy);
    float u = x - fx, v = y - fy;
    u = u * u * (3 - 2 * u);
    v = v * v * (3 - 2 * v);
    const float low = chance(seed, c, r) * (1 - u) + chance(seed, c + 1, r) * u;
    const float high = chance(seed, c, r + 1) * (1 - u) + chance(seed, c + 1, r + 1) * u;
    return low * (1 - v) + high * v;
}

} // namespace core
