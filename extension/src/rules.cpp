#include "rules.h"

#include "core/tuning.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

float Vitals::hurt(int gun, int zone, float damage, float far, int64_t shot) {
    ERR_FAIL_COND_V(gun >= core::KIND_COUNT, 0);
    ERR_FAIL_INDEX_V(zone, core::ZONES, 0);
    return state.hurt(gun, core::Zone(zone), damage, far, uint32_t(shot));
}

void Vitals::heal(float amount) {
    if (!state.dead()) state.health = MIN(100.0f, state.health + amount);
}

void Vitals::wear_vest(int kind) {
    ERR_FAIL_INDEX(kind, 3);
    state.wear(core::Vest(kind));
}

void Vitals::set_vest_kind(int kind) {
    ERR_FAIL_INDEX(kind, 3);
    state.kind = core::Vest(kind);
}

float Vitals::full(int kind) {
    if (kind < 0) return core::HELMET.lasts;
    ERR_FAIL_INDEX_V(kind, 3, 0);
    return core::VESTS[kind].lasts;
}

void Vitals::_bind_methods() {
    ClassDB::bind_method(D_METHOD("hurt", "gun", "zone", "damage", "far", "shot"), &Vitals::hurt, DEFVAL(0));
    ClassDB::bind_method(D_METHOD("helmet_protects", "shot"), &Vitals::helmet_protects);
    ClassDB::bind_method(D_METHOD("heal", "amount"), &Vitals::heal);
    ClassDB::bind_method(D_METHOD("wear_helmet"), &Vitals::wear_helmet);
    ClassDB::bind_method(D_METHOD("wear_vest", "kind"), &Vitals::wear_vest);
    ClassDB::bind_method(D_METHOD("is_dead"), &Vitals::is_dead);
    ClassDB::bind_static_method("Vitals", D_METHOD("full", "vest_kind"), &Vitals::full);
#define NUMBER(name)                                                                  \
    ClassDB::bind_method(D_METHOD("set_" #name, "value"), &Vitals::set_##name);       \
    ClassDB::bind_method(D_METHOD("get_" #name), &Vitals::get_##name);                \
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, #name), "set_" #name, "get_" #name);
    NUMBER(health)
    NUMBER(helmet)
    NUMBER(vest)
#undef NUMBER
    ClassDB::bind_method(D_METHOD("set_vest_kind", "value"), &Vitals::set_vest_kind);
    ClassDB::bind_method(D_METHOD("get_vest_kind"), &Vitals::get_vest_kind);
    ADD_PROPERTY(PropertyInfo(Variant::INT, "vest_kind"), "set_vest_kind", "get_vest_kind");
}

void MatchRules::_bind_methods() {
    ClassDB::bind_method(D_METHOD("add", "id", "team"), &MatchRules::add);
    ClassDB::bind_method(D_METHOD("loaded", "id"), &MatchRules::loaded);
    ClassDB::bind_method(D_METHOD("died", "id"), &MatchRules::died);
    ClassDB::bind_method(D_METHOD("deliver", "id"), &MatchRules::deliver);
    ClassDB::bind_method(D_METHOD("left", "id"), &MatchRules::left);
    ClassDB::bind_method(D_METHOD("revive", "id"), &MatchRules::revive);
    ClassDB::bind_method(D_METHOD("adjust_time", "seconds"), &MatchRules::adjust_time);
    ClassDB::bind_method(D_METHOD("skip_prep"), &MatchRules::skip_prep);
    ClassDB::bind_method(D_METHOD("force_win", "team"), &MatchRules::force_win);
    ClassDB::bind_method(D_METHOD("step", "seconds"), &MatchRules::step);
    ClassDB::bind_method(D_METHOD("set_practice", "on"), &MatchRules::set_practice);
    ClassDB::bind_method(D_METHOD("set_times", "countdown", "looting", "fight"), &MatchRules::set_times);
    ClassDB::bind_method(D_METHOD("phase"), &MatchRules::phase);
    ClassDB::bind_method(D_METHOD("time_left"), &MatchRules::time_left);
    ClassDB::bind_method(D_METHOD("is_finished"), &MatchRules::is_finished);
    ClassDB::bind_method(D_METHOD("winner"), &MatchRules::winner);
    ClassDB::bind_method(D_METHOD("how"), &MatchRules::how);
    ClassDB::bind_method(D_METHOD("is_alive", "id"), &MatchRules::is_alive);
    ClassDB::bind_method(D_METHOD("may_move", "id"), &MatchRules::may_move);
    ClassDB::bind_method(D_METHOD("may_fight", "id"), &MatchRules::may_fight);
    ClassDB::bind_method(D_METHOD("may_shoot", "id"), &MatchRules::may_shoot);
    ClassDB::bind_method(D_METHOD("may_melee", "id"), &MatchRules::may_melee);
    ClassDB::bind_method(D_METHOD("may_plant", "id"), &MatchRules::may_plant);
    ClassDB::bind_method(D_METHOD("may_detonate", "id"), &MatchRules::may_detonate);
    ClassDB::bind_method(D_METHOD("can_be_hurt", "id"), &MatchRules::can_be_hurt);
    ClassDB::bind_method(D_METHOD("alive", "team"), &MatchRules::alive);
    BIND_ENUM_CONSTANT(WAITING);
    BIND_ENUM_CONSTANT(COUNTDOWN);
    BIND_ENUM_CONSTANT(LOOTING);
    BIND_ENUM_CONSTANT(FIGHT);
    BIND_ENUM_CONSTANT(OVER);
    BIND_ENUM_CONSTANT(NONE);
    BIND_ENUM_CONSTANT(KILLED);
    BIND_ENUM_CONSTANT(TIME);
    BIND_ENUM_CONSTANT(LEFT);
    BIND_ENUM_CONSTANT(DELIVERED);
}
