#include "core/match.h"

#include <algorithm>

namespace core {

const Match::Player *Match::find(int id) const {
    for (const Player &one : players_)
        if (one.id == id) return &one;
    return nullptr;
}

void Match::add(int id, Team team) {
    if (phase_ == Phase::Waiting && !find(id)) players_.push_back({id, team});
}

void Match::loaded(int id) {
    if (Player *one = find(id)) one->loaded = true;
}

void Match::set_times(float countdown, float looting, float fight) {
    countdown_ = countdown;
    looting_ = looting;
    fight_ = fight;
}

int Match::alive(Team team) const {
    return int(std::count_if(players_.begin(), players_.end(), [&](const Player &p) { return p.team == team && p.alive; }));
}

void Match::enter(Phase phase, float seconds) {
    phase_ = phase;
    left_ = seconds;
}

void Match::win(Team team, Win how) {
    winner_ = team;
    how_ = how;
    enter(Phase::Over, AFTERWARDS);
}

void Match::check(Win how) {
    if (phase_ == Phase::Waiting || phase_ == Phase::Over) return;
    const int attackers = alive(Team::Attackers), defenders = alive(Team::Defenders);
    if (practice_) {
        const bool attacked = std::any_of(players_.begin(), players_.end(), [](const Player &p) { return p.team == Team::Attackers; });
        if (attackers + defenders == 0) win(attacked ? Team::Defenders : Team::Attackers, how); // whoever practiced has lost
        return;
    }
    if (defenders == 0) win(Team::Attackers, how); // also when both fall at once: every defender is dead
    else if (attackers == 0) win(Team::Defenders, how);
}

void Match::revive(int id) {
    if (phase_ == Phase::Over) return;
    if (Player *one = find(id)) one->alive = true;
}

void Match::adjust_time(float seconds) {
    if (phase_ != Phase::Waiting && phase_ != Phase::Over)
        left_ = std::clamp(left_ + seconds, 0.f, 36000.f);
}

void Match::skip_prep() {
    if (phase_ == Phase::Countdown || phase_ == Phase::Looting) enter(Phase::Fight, fight_);
}

void Match::force_win(Team team) {
    if (phase_ != Phase::Waiting && phase_ != Phase::Over) win(team, Win::None);
}

void Match::deliver(int id) {
    const Player *one = find(id);
    if (phase_ == Phase::Fight && one && one->alive && one->team == Team::Attackers) win(Team::Attackers, Win::Delivered);
}

void Match::died(int id) {
    Player *one = find(id);
    if (!one || !one->alive || phase_ == Phase::Waiting) return;
    one->alive = false;
}

void Match::left(int id) {
    players_.erase(std::remove_if(players_.begin(), players_.end(), [&](const Player &p) { return p.id == id; }), players_.end());
    check(Win::Left);
}

void Match::step(float seconds) {
    if (phase_ == Phase::Waiting) {
        const bool both = alive(Team::Attackers) > 0 && alive(Team::Defenders) > 0;
        const bool ready = std::all_of(players_.begin(), players_.end(), [](const Player &p) { return p.loaded; });
        if (!players_.empty() && ready && (both || practice_)) enter(Phase::Countdown, countdown_);
        return;
    }
    check(Win::Killed); // here and not in died(), so that two who fall in the same step fall together
    left_ = std::max(0.0f, left_ - seconds);
    if (left_ > 0) return;
    switch (phase_) {
        case Phase::Countdown: enter(Phase::Looting, looting_); break;
        case Phase::Looting: enter(Phase::Fight, fight_); break;
        case Phase::Fight: win(Team::Defenders, Win::Time); break;
        default: break;
    }
}

bool Match::is_alive(int id) const {
    const Player *one = find(id);
    return one && one->alive;
}

bool Match::may_move(int id) const {
    const Player *one = find(id);
    if (!one || !one->alive) return false;
    return phase_ == Phase::Fight || phase_ == Phase::Over || phase_ == Phase::Looting;
}

bool Match::may_fight(int id) const { return phase_ == Phase::Fight && is_alive(id); }

bool Match::may_shoot(int id) const {
    return (phase_ == Phase::Fight || phase_ == Phase::Over) && is_alive(id);
}

bool Match::may_melee(int id) const {
    const Player *one = find(id);
    return one && one->alive && (phase_ == Phase::Fight ||
                                (phase_ == Phase::Looting && one->team == Team::Defenders));
}

bool Match::may_plant(int id) const {
    return (phase_ == Phase::Looting || phase_ == Phase::Fight) && is_alive(id);
}

bool Match::may_detonate(int id) const { return may_fight(id); }

bool Match::can_be_hurt(int id) const { return may_shoot(id); }

} // namespace core
