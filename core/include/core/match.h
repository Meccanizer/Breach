#pragma once
#include <vector>

namespace core {

enum class Team { Attackers, Defenders };
enum class Phase { Waiting, Countdown, Looting, Fight, Over };
enum class Win { None, Killed, Time, Left, Delivered }; // how it was won

inline constexpr float COUNTDOWN = 5, LOOTING = 35, FIGHT = 120, AFTERWARDS = 6; // seconds

// One round of Break-in, from loading to its winner.
class Match {
public:
    void add(int id, Team team);
    void loaded(int id); // the countdown starts once everybody has
    void revive(int id);
    void adjust_time(float seconds);
    void skip_prep();
    void force_win(Team team);
    void deliver(int id); // a living attacker has brought a package to where they started
    void died(int id);
    void left(int id);
    void step(float seconds);
    void set_practice(bool on) { practice_ = on; } // for one person alone: an empty team neither blocks the start nor ends the round
    void set_times(float countdown, float looting, float fight); // for tests and later for maps

    Phase phase() const { return phase_; }
    float time_left() const { return left_; }
    bool is_finished() const { return phase_ == Phase::Over && left_ <= 0; } // time for the next round
    Team winner() const { return winner_; } // once it is over
    Win how() const { return how_; }

    bool is_alive(int id) const;
    bool may_move(int id) const;   // attackers scout outside while defenders loot
    bool may_fight(int id) const;  // competitive combat only
    bool may_shoot(int id) const;
    bool may_melee(int id) const;  // environment only during preparation
    bool may_plant(int id) const;
    bool may_detonate(int id) const;
    bool can_be_hurt(int id) const;
    int alive(Team team) const;

private:
    struct Player {
        int id;
        Team team;
        bool loaded = false, alive = true;
    };
    const Player *find(int id) const;
    Player *find(int id) { return const_cast<Player *>(static_cast<const Match *>(this)->find(id)); }
    void enter(Phase phase, float seconds);
    void win(Team team, Win how);
    void check(Win how);

    std::vector<Player> players_;
    Phase phase_ = Phase::Waiting;
    float left_ = 0;
    float countdown_ = COUNTDOWN, looting_ = LOOTING, fight_ = FIGHT;
    bool practice_ = false;
    Team winner_ = Team::Defenders;
    Win how_ = Win::None;
};

} // namespace core
