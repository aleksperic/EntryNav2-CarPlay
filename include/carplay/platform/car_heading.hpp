#ifndef CARPLAY_PLATFORM_CAR_HEADING_HPP
#define CARPLAY_PLATFORM_CAR_HEADING_HPP

// The way the car points, from iDrive's data service (CDS navigation.GPSExtendedInfo), for the compass of an Ethernet
// cluster: {"GPSExtendedInfo":{"altitude":850,"heading":270,"quality":3,"speed":1055}}. No position is in it. The
// heading is in degrees against the clock, as AAIdrive reads it too (CDSMetrics.kt); the cluster takes it with the
// clock. Pure logic.

#include <stdint.h>

#include "carplay/platform/hold_machine.hpp"

namespace carplay {
namespace platform {

/// Degrees between two headings, 0 to 180.
inline int headingApart(int a, int b) {
    const int d = (a > b ? a - b : b - a) % 360;
    return d > 180 ? 360 - d : d;
}

class CarHeading {
public:
    static const int kNone = -1;
    static const int kStepDeg = 3;
    static const int64_t kEveryMs = 1000;
    static const int64_t kRepeatMs = 10000;  ///< Told again even when it is the same: carplayd may have started since.

    CarHeading() : raw_(kNone), told_(kNone), told_ms_(0) {}

    /// A new value of the property. The heading to tell carplayd, 0 to 359 clockwise from north; kNone: nothing new.
    int feed(const char* text, int64_t now_ms) {
        // Right after waking up an F44 said "heading 0, speed 32767", and 20 s later the true 324.
        static const int kSpeedUnknown = 32767;
        raw_ = cdsIntField(text, "heading", kNone);
        if (raw_ < 0 || raw_ > 360 || (raw_ == 0 && cdsIntField(text, "speed", 0) == kSpeedUnknown)) {
            return kNone;
        }
        const int degrees = (360 - raw_) % 360;
        if (told_ != kNone) {
            const int64_t since = now_ms - told_ms_;
            if (since < kEveryMs || (headingApart(degrees, told_) < kStepDeg && since < kRepeatMs)) {
                return kNone;
            }
        }
        told_ = degrees;
        told_ms_ = now_ms;
        return degrees;
    }

    /// As the car gave it last.
    int raw() const { return raw_; }

private:
    int raw_;
    int told_;
    int64_t told_ms_;
};

}  // namespace platform
}  // namespace carplay

#endif  // CARPLAY_PLATFORM_CAR_HEADING_HPP
