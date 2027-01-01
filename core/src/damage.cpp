#include "core/damage.h"
#include "core/tuning.h"

#include <algorithm>

namespace core {

static_assert(sizeof(PIERCES) / sizeof(PIERCES[0]) == KIND_COUNT);

static float share_of(Zone zone, float far) {
    const float share = ZONE_SHARE[int(zone)];
    if (zone != Zone::Head) return share;
    const float away = std::clamp((far - CLOSE_TO) / (CLOSE_UNTIL - CLOSE_TO), 0.0f, 1.0f);
    return HEAD_CLOSE + (share - HEAD_CLOSE) * away;
}

float Vitals::hurt(int gun, Zone zone, float damage, float far, uint32_t shot) {
    if (dead() || damage <= 0) return 0;
    float left = damage * (gun < 0 ? 1.0f : share_of(zone, far));
    const float pierces = gun < 0 ? BLAST_PIERCES : PIERCES[gun];
    float *armor = nullptr;
    float stops = 0;
    if (gun >= 0 && zone == Zone::Head) {
        if (gun < GUN_COUNT && helmet > 0) {
            // A firearm consumes the helmet on first protection, even on a lethal hit.
            shell_budget = helmet;
            protected_shot = shot;
            helmet = 0;
            armor = &shell_budget;
        } else if (gun < GUN_COUNT && shot && shot == protected_shot) {
            armor = &shell_budget;
        } else {
            armor = &helmet; // melee retains ordinary wear
        }
        stops = HELMET.stops;
    } else if (gun < 0 || zone == Zone::Chest || zone == Zone::Belly) {
        armor = &vest;
        stops = VESTS[int(kind)].stops;
    }
    if (armor && *armor > 0) {
        const float stopped = std::min(left * stops * (1 - pierces), *armor);
        *armor -= stopped;
        left -= stopped;
    }
    const float before = health;
    health = std::max(0.0f, health - left);
    return before - health;
}

float meet(const BodyPart &part, Vec3 pos, Vec3 delta) {
    constexpr float NEVER = 2;
    const float r2 = part.radius * part.radius;
    const Vec3 axis = part.b - part.a, off = pos - part.a;
    const float aa = axis.dot(axis);
    const float along = aa > 0 ? std::clamp(off.dot(axis) / aa, 0.0f, 1.0f) : 0.0f;
    const Vec3 near = off - axis * along;
    if (near.dot(near) <= r2) return 0; // starts inside
    const float dd = delta.dot(delta);
    if (dd == 0) return NEVER;
    float best = NEVER;
    // the round side
    const float ad = axis.dot(delta), ao = axis.dot(off), od = off.dot(delta);
    const float a = aa * dd - ad * ad;
    if (a > 1e-12f) {
        const float b = aa * od - ao * ad, c = aa * off.dot(off) - ao * ao - r2 * aa;
        const float h = b * b - a * c;
        if (h >= 0) {
            const float t = (-b - std::sqrt(h)) / a, y = ao + t * ad;
            if (t >= 0 && t <= 1 && y >= 0 && y <= aa) best = t;
        }
    }
    // and the balls at both ends
    for (const Vec3 &end : {part.a, part.b}) {
        const Vec3 from = pos - end;
        const float b = from.dot(delta), h = b * b - dd * (from.dot(from) - r2);
        if (h < 0) continue;
        const float t = (-b - std::sqrt(h)) / dd;
        if (t >= 0 && t <= 1) best = std::min(best, t);
    }
    return best;
}

} // namespace core
