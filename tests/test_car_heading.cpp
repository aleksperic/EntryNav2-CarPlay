// The way the car points, as iDrive's data service gives it, and as the cluster's compass takes it.

#include "carplay/platform/car_heading.hpp"

#include "test_support.hpp"

using carplay::platform::CarHeading;
using carplay::platform::headingApart;

namespace {
const int kNone = CarHeading::kNone;
const char* const kEast = "{\"GPSExtendedInfo\":{\"altitude\":850,\"heading\":270,\"quality\":3,\"speed\":1055}}";
}

TEST_CASE(headingIsTurnedClockwise) {
    CarHeading car;
    CHECK_EQ(90, car.feed(kEast, 1000));
    CHECK_EQ(0, car.feed("{\"GPSExtendedInfo\":{\"heading\":0,\"speed\":1055}}", 3000));
    CHECK_EQ(359, CarHeading().feed("{\"heading\": 1}", 0));
    CHECK_EQ(0, CarHeading().feed("{\"heading\": 360}", 0));
}

TEST_CASE(onlyARealTurnIsTold) {
    CarHeading car;
    CHECK_EQ(90, car.feed(kEast, 1000));
    CHECK_EQ(kNone, car.feed(kEast, 2500));
    CHECK_EQ(kNone, car.feed("{\"heading\":268}", 3000));  // two degrees
    CHECK_EQ(93, car.feed("{\"heading\":267}", 3500));
    CHECK_EQ(kNone, car.feed("{\"heading\":100}", 4000));  // once a second at most
    CHECK_EQ(260, car.feed("{\"heading\":100}", 4500));
}

// The service may have started since: it is told again after a while.
TEST_CASE(theSameHeadingIsRepeated) {
    CarHeading car;
    CHECK_EQ(90, car.feed(kEast, 1000));
    CHECK_EQ(kNone, car.feed(kEast, 10900));
    CHECK_EQ(90, car.feed(kEast, 11000));
}

// Right after waking up the F44 says "heading 0, speed 32767", and the true heading 20 s later.
TEST_CASE(anUnknownHeadingIsNotNorth) {
    CarHeading car;
    CHECK_EQ(kNone, car.feed("{\"GPSExtendedInfo\":{\"heading\":0,\"speed\":32767}}", 1000));
    CHECK_EQ(36, car.feed("{\"GPSExtendedInfo\":{\"heading\":324,\"speed\":32767}}", 3000));
    CHECK_EQ(kNone, car.feed("{\"GPSExtendedInfo\":{\"heading\":511,\"speed\":1055}}", 20000));
    CHECK_EQ(kNone, car.feed("{\"GPSExtendedInfo\":{\"heading\":-5}}", 40000));
    CHECK_EQ(kNone, car.feed("{}", 60000));
    CHECK_EQ(kNone, car.feed("", 80000));
    CHECK_EQ(kNone, car.feed(NULL, 100000));
}

TEST_CASE(degreesApartGoTheShortWay) {
    CHECK_EQ(20, headingApart(350, 10));
    CHECK_EQ(20, headingApart(10, 350));
    CHECK_EQ(180, headingApart(0, 180));
    CHECK_EQ(0, headingApart(45, 45));
}

int main() { return test_support::runAll("test_car_heading"); }
