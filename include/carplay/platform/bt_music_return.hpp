#ifndef CARPLAY_PLATFORM_BT_MUSIC_RETURN_HPP
#define CARPLAY_PLATFORM_BT_MUSIC_RETURN_HPP

// The iPhone's music comes back after the driver has walked away and returned (`bt_music_return=1`,
// only useful with audio_output=bluetooth).
//
// iDrive stops its Bluetooth player when the phone goes out of range. Without CarPlay it starts it
// again by itself; with CarPlay running it does not, and the song plays without sound. Selecting the
// phone in Media connects route 0xC7 again, and so does the same request from here (seen in a car,
// 2026-12-27; the radio is 0x01).
//
// libvmostclient keeps one connection per process, so a helper `carplayd --bt-music FD` watches the
// car's connection table and makes the request.

#include <stdint.h>
#include <sys/types.h>

#include <string>
#include <vector>

#include "carplay/platform/vmost_client.hpp"

namespace carplay {
namespace platform {

static const uint16_t kAudioRouteBtMusic = 0xC7U;

/// When to ask for the route. Pure state machine.
class BtMusicKeeper {
public:
    static const int64_t kLinkGoneMs = 10000;   // music and Bluetooth end within this: walked away
    static const int64_t kOtherSourceMs = 3000; // something new plays this long: the driver's choice
    static const int64_t kSettleMs = 8000;      // the phone is back for this long
    static const int64_t kRetryMs = 5000;
    static const unsigned kTries = 3U;

    BtMusicKeeper();
    void onLink(bool up, int64_t now_ms);
    void onTable(const std::vector<uint16_t>& table, int64_t now_ms);
    /// True when the request is due now; counts it.
    bool takeRequest(int64_t now_ms);
    bool waiting() const { return lost_ && link_lost_; }

private:
    bool link_up_;
    int64_t link_since_ms_;
    bool playing_;
    std::vector<uint16_t> others_;  // connections beside the phone's music
    bool lost_;
    int64_t lost_ms_;
    bool link_lost_;  // the Bluetooth link ended together with the music
    int64_t other_since_ms_;
    unsigned tries_;
    int64_t next_ms_;
};

/// Serves `fd` until it closes. carplayd sends 'U' / 'D' (the phone's music link), gets log text.
int btMusicHelperLoop(int fd, const VmostApi* api = NULL);
/// `carplayd --bt-music FD`.
int btMusicHelperMain(const char* fd_text);

/// carplayd's end. All methods: one thread, none blocks except stop() (bounded).
class BtMusicReturn {
public:
    BtMusicReturn();
    ~BtMusicReturn();
    bool start();
    /// The phone's music link: 1 up, 0 down, -1 not known (nothing seen since the start).
    void tick(int link);
    void stop();

private:
    BtMusicReturn(const BtMusicReturn&);
    BtMusicReturn& operator=(const BtMusicReturn&);
    int fd_;
    pid_t pid_;
    int told_;  // -1 = nothing yet
};

}  // namespace platform
}  // namespace carplay

#endif  // CARPLAY_PLATFORM_BT_MUSIC_RETURN_HPP
