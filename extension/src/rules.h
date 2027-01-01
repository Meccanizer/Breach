#pragma once
#include "core/damage.h"
#include "core/match.h"

#include <godot_cpp/classes/ref_counted.hpp>

// A person's health and armor. The rules are in core/damage.h.
class Vitals : public godot::RefCounted {
    GDCLASS(Vitals, godot::RefCounted)

public:
    bool helmet_protects(int64_t shot) const { return state.helmet_protects(uint32_t(shot)); }
    float hurt(int gun, int zone, float damage, float far, int64_t shot); // returns the health it cost; gun -1 is a blast; far: meters the bullet flew
    void heal(float amount);
    void wear_helmet() { state.wear_helmet(); }
    void wear_vest(int kind); // 0 none, 1 light, 2 heavy
    bool is_dead() const { return state.dead(); }
    void set_health(float v) { state.health = v; }
    float get_health() const { return state.health; }
    void set_helmet(float v) { state.helmet = v; }
    float get_helmet() const { return state.helmet; }
    void set_vest(float v) { state.vest = v; }
    float get_vest() const { return state.vest; }
    void set_vest_kind(int v);
    int get_vest_kind() const { return int(state.kind); }
    static float full(int vest_kind); // what a new one can take; -1 is a helmet

protected:
    static void _bind_methods();

private:
    core::Vitals state;
};

// One round of Break-in. The rules are in core/match.h. Teams: 0 attackers, 1 defenders.
class MatchRules : public godot::RefCounted {
    GDCLASS(MatchRules, godot::RefCounted)

public:
    enum Phase { WAITING, COUNTDOWN, LOOTING, FIGHT, OVER };
    enum Win { NONE, KILLED, TIME, LEFT, DELIVERED };

    void add(int id, int team) { match.add(id, core::Team(team ? 1 : 0)); }
    void loaded(int id) { match.loaded(id); }
    void revive(int id) { match.revive(id); }
    void adjust_time(float seconds) { match.adjust_time(seconds); }
    void skip_prep() { match.skip_prep(); }
    void force_win(int team) { match.force_win(core::Team(team ? 1 : 0)); }
    void deliver(int id) { match.deliver(id); }
    void died(int id) { match.died(id); }
    void left(int id) { match.left(id); }
    void step(float seconds) { match.step(seconds); }
    void set_practice(bool on) { match.set_practice(on); }
    void set_times(float countdown, float looting, float fight) { match.set_times(countdown, looting, fight); }
    int phase() const { return int(match.phase()); }
    float time_left() const { return match.time_left(); }
    bool is_finished() const { return match.is_finished(); }
    int winner() const { return int(match.winner()); }
    int how() const { return int(match.how()); }
    bool is_alive(int id) const { return match.is_alive(id); }
    bool may_move(int id) const { return match.may_move(id); }
    bool may_fight(int id) const { return match.may_fight(id); }
    bool may_shoot(int id) const { return match.may_shoot(id); }
    bool may_melee(int id) const { return match.may_melee(id); }
    bool may_plant(int id) const { return match.may_plant(id); }
    bool may_detonate(int id) const { return match.may_detonate(id); }
    bool can_be_hurt(int id) const { return match.can_be_hurt(id); }
    int alive(int team) const { return match.alive(core::Team(team ? 1 : 0)); }

protected:
    static void _bind_methods();

private:
    core::Match match;
};

VARIANT_ENUM_CAST(MatchRules::Phase);
VARIANT_ENUM_CAST(MatchRules::Win);
