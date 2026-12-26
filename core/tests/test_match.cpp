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

TEST_CASE("five seconds, thirty seconds, two minutes") {
    Match m = started();
    run(m, 4.9f);
    CHECK(m.phase() == Phase::Countdown);
    run(m, 0.2f);
    CHECK(m.phase() == Phase::Looting);
    run(m, 29.7f);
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

TEST_CASE("nobody moves in the countdown, only defenders while looting, everybody in the fight") {
    Match m = started();
    CHECK(!m.may_move(A));
    CHECK(!m.may_move(D));
    run(m, 5.1f);
    CHECK(!m.may_move(A));
    CHECK(m.may_move(D));
    CHECK(!m.may_fight(A));
    CHECK(!m.may_fight(D));
    CHECK(!m.can_be_hurt(A));
    run(m, 30);
    for (int id : {A, D}) {
        CHECK(m.may_move(id));
        CHECK(m.may_fight(id));
        CHECK(m.can_be_hurt(id));
    }
}

TEST_CASE("killing a whole team wins") {
    for (bool defenders : {true, false}) {
        Match m = started();
        run(m, 36);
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
    run(m, 36);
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
    run(m, 36);
    CHECK(m.phase() == Phase::Fight);
    m.died(A);
    m.step(1 / 60.0f);
    m.died(A);
    m.step(1 / 60.0f);
    CHECK(m.phase() == Phase::Over);
    CHECK(m.winner() == Team::Defenders); // though none was there
}
