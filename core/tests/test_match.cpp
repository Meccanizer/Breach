#include "doctest.h"

#include "core/match.h"

using namespace core;

namespace {

constexpr int A = 1, A2 = 2, D = 3, D2 = 4;

Match started() {
    Match m;
    m.add(A, Team::Attackers);
    m.add(A2, Team::Attackers);
    m.add(D, Team::Defenders);
    m.add(D2, Team::Defenders);
    for (int id : {A, A2, D, D2}) m.loaded(id);
    m.step(0);
    return m;
}

void run(Match &m, float seconds) {
    for (int i = 0; i < int(seconds * 60 + 0.5f); i++) m.step(1 / 60.0f);
}

} // namespace

TEST_CASE("a round waits until everybody has loaded and both teams are there") {
    Match m;
    m.add(A, Team::Attackers);
    m.loaded(A);
    m.step(1);
    CHECK(m.phase() == Phase::Waiting);
    m.add(D, Team::Defenders);
    m.step(1);
    CHECK(m.phase() == Phase::Waiting);
    m.loaded(D);
    m.step(1);
    CHECK(m.phase() == Phase::Countdown);
    CHECK(m.time_left() == 5);
}

TEST_CASE("five seconds, 35 seconds, two minutes") {
    Match m = started();
    run(m, 4.9f);
    CHECK(m.phase() == Phase::Countdown);
    run(m, 0.2f);
    CHECK(m.phase() == Phase::Looting);
    run(m, 34.7f);
    CHECK(m.phase() == Phase::Looting);
    run(m, 0.3f);
    CHECK(m.phase() == Phase::Fight);
    run(m, 119.7f);
    CHECK(m.phase() == Phase::Fight);
    run(m, 0.4f);
    CHECK(m.phase() == Phase::Over);
    CHECK(m.winner() == Team::Defenders);
    CHECK(m.how() == Win::Time);
    CHECK(!m.is_finished());
    run(m, 6.1f);
    CHECK(m.is_finished());
}

TEST_CASE("nobody moves in the countdown, both teams during preparation, everybody in the fight") {
    Match m = started();
    CHECK(!m.may_move(A));
    CHECK(!m.may_move(D));
    run(m, 5.1f);
    CHECK(m.may_move(A));
    CHECK(m.may_move(D));
    CHECK(!m.may_fight(A));
    CHECK(!m.may_fight(D));
    CHECK(!m.can_be_hurt(A));
    run(m, 35);
    for (int id : {A, D}) {
        CHECK(m.may_move(id));
        CHECK(m.may_fight(id));
        CHECK(m.can_be_hurt(id));
    }
}

TEST_CASE("preparation allows planting and defender melee while live combat stays locked") {
    Match m = started();
    const auto locked = [&](int id) {
        CHECK_FALSE(m.may_move(id));
        CHECK_FALSE(m.may_fight(id));
        CHECK_FALSE(m.may_shoot(id));
        CHECK_FALSE(m.may_melee(id));
        CHECK_FALSE(m.may_plant(id));
        CHECK_FALSE(m.may_detonate(id));
        CHECK_FALSE(m.can_be_hurt(id));
    };
    locked(A);
    locked(D);
    m.step(COUNTDOWN);
    REQUIRE(m.phase() == Phase::Looting);
    locked(999);
    for (int id : {A, D}) {
        CHECK(m.may_plant(id));
        CHECK(m.may_melee(id) == (id == D));
        CHECK_FALSE(m.may_shoot(id));
        CHECK_FALSE(m.may_detonate(id));
        CHECK_FALSE(m.can_be_hurt(id));
    }
    m.step(LOOTING);
    REQUIRE(m.phase() == Phase::Fight);
    for (int id : {A, D}) {
        CHECK(m.may_shoot(id));
        CHECK(m.may_melee(id));
        CHECK(m.may_plant(id));
        CHECK(m.may_detonate(id));
        m.died(id);
        locked(id);
    }
}

TEST_CASE("survivors can shoot after time expires without changing the result or delaying reset") {
    Match m = started();
    m.step(COUNTDOWN);
    m.step(LOOTING);
    m.died(A2);
    m.step(FIGHT);
    REQUIRE(m.phase() == Phase::Over);
    CHECK_FALSE(m.may_shoot(A2));
    CHECK_FALSE(m.can_be_hurt(A2));
    for (int id : {D, D2, A}) {
        CHECK(m.may_move(id));
        CHECK(m.may_shoot(id));
        CHECK(m.can_be_hurt(id));
        CHECK_FALSE(m.may_fight(id));
        CHECK_FALSE(m.may_melee(id));
        CHECK_FALSE(m.may_plant(id));
        CHECK_FALSE(m.may_detonate(id));
        m.died(id);
        m.step(1);
        CHECK_FALSE(m.may_shoot(id));
        CHECK_FALSE(m.can_be_hurt(id));
        CHECK(m.winner() == Team::Defenders);
        CHECK(m.how() == Win::Time);
    }
    CHECK(m.time_left() == AFTERWARDS - 3);
    m.step(AFTERWARDS - 3);
    CHECK(m.is_finished());
}

TEST_CASE("killing a whole team wins") {
    for (bool defenders : {true, false}) {
        Match m = started();
        run(m, 66);
        m.died(defenders ? D : A);
        m.step(1 / 60.0f);
        CHECK(m.phase() == Phase::Fight);
        CHECK(!m.may_move(defenders ? D : A));
        m.died(defenders ? D2 : A2);
        m.step(1 / 60.0f);
        CHECK(m.phase() == Phase::Over);
        CHECK(m.winner() == (defenders ? Team::Attackers : Team::Defenders));
        CHECK(m.how() == Win::Killed);
    }
}

TEST_CASE("the last ones killing each other counts for the attackers") {
    Match m = started();
    run(m, 66);
    for (int id : {A, D, A2, D2}) m.died(id);
    m.step(1 / 60.0f);
    CHECK(m.winner() == Team::Attackers);
}

TEST_CASE("a team that leaves loses") {
    Match m = started();
    run(m, 10);
    m.left(A);
    CHECK(m.phase() == Phase::Looting);
    m.left(A2);
    CHECK(m.phase() == Phase::Over);
    CHECK(m.winner() == Team::Defenders);
    CHECK(m.how() == Win::Left);
}

TEST_CASE("leaving while others load doesn't end anything") {
    Match m;
    m.add(A, Team::Attackers);
    m.add(D, Team::Defenders);
    m.left(A);
    CHECK(m.phase() == Phase::Waiting);
}

TEST_CASE("alone one can practice until the time is up") {
    Match m;
    m.set_practice(true);
    m.add(A, Team::Attackers);
    m.loaded(A);
    m.step(0);
    run(m, 66);
    CHECK(m.phase() == Phase::Fight);
    m.died(A);
    m.step(1 / 60.0f);
    m.died(A);
    m.step(1 / 60.0f);
    CHECK(m.phase() == Phase::Over);
    CHECK(m.winner() == Team::Defenders); // though none was there
}

TEST_CASE("a living attacker who brings a package home wins, and only in the fight") {
    Match m = started();
    m.deliver(A);
    CHECK(m.phase() == Phase::Countdown);
    run(m, 5.1f);
    m.deliver(A);
    CHECK(m.phase() == Phase::Looting);
    run(m, 35);
    m.deliver(D); // defenders can't
    m.died(A2);
    m.deliver(A2);
    CHECK(m.phase() == Phase::Fight);
    m.deliver(A);
    CHECK(m.phase() == Phase::Over);
    CHECK(m.winner() == Team::Attackers);
    CHECK(m.how() == Win::Delivered);
}
