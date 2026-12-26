#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "doctest.h"

#include "core/types.h"

TEST_CASE("vector length and direction") {
    CHECK(core::Vec3{3, 4, 0}.length() == doctest::Approx(5));
    core::Vec3 n = core::Vec3{0, 0, 9}.normalized();
    CHECK(n.z == doctest::Approx(1));
    CHECK(core::Vec3{0, 0, 0}.normalized().length() == 0); // no division by zero
}

TEST_CASE("vector arithmetic") {
    core::Vec3 v = core::Vec3{1, 2, 3} + core::Vec3{1, 0, -1} * 2.0f - core::Vec3{0, 1, 0};
    CHECK(v.x == 3);
    CHECK(v.y == 1);
    CHECK(v.z == 1);
    CHECK(core::Vec3{1, 2, 3}.dot({4, 5, 6}) == 32);
}
