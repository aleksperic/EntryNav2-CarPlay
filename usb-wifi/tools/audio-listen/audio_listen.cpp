// SPDX-License-Identifier: GPL-3.0-or-later
// Read-only: writes down the car's audio connections (ConnectionMaster 03.00, Get 0xC03) and the
// messages around them while somebody picks sources in iDrive. Never builds or removes a route.
// Usage: audio_listen [seconds]   (default 180)
#include <signal.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <string>
#include <vector>

#include "carplay/platform/audio_route.hpp"
#include "carplay/platform/carplay_audio_source.hpp"
#include "carplay/platform/vmost_client.hpp"

using namespace carplay::platform;

static volatile sig_atomic_t g_stop = 0;
static void onSignal(int) { g_stop = 1; }
static std::string g_table;
static std::string g_last[8];
static unsigned g_next = 0;

static double uptime() {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void onMessage(void* raw, void*) {
    VmostMsgView v;
    if (!parseVmostMsg(raw, v)) return;
    std::string hex;
    char b[8];
    for (unsigned i = 0; i < v.len && i < 96U; ++i) {
        snprintf(b, sizeof(b), "%02x", v.data[i]);
        hex += b;
    }
    if (v.fblock == kConnectionMasterFblock && v.fkt == 0xC03U) {
        std::vector<uint16_t> t;
        std::string line;
        if (v.op == kMostOpStatus && parseConnectionTable(v.data, v.len, t)) {
            for (size_t i = 0; i < t.size(); ++i) {
                snprintf(b, sizeof(b), " %04x", t[i]);
                line += b;
            }
        } else {
            line = " unreadable, raw " + hex;
        }
        if (line != g_table) {
            g_table = line;
            printf("%.2f CONNECTIONS%s   raw %s\n", uptime(), line.empty() ? " none" : line.c_str(), hex.c_str());
        }
        return;
    }
    char head[80];
    snprintf(head, sizeof(head), "%02x.%02x.%03x op %x from %04x: ", v.fblock, v.inst, v.fkt, v.op, v.addr);
    const std::string line = head + hex;
    for (unsigned i = 0; i < 8U; ++i) {
        if (g_last[i] == line) return;  // the car repeats itself
    }
    g_last[g_next++ % 8U] = line;
    printf("%.2f message %s\n", uptime(), line.c_str());
}

#ifdef FAKE_CAR  // self-test on the Mac: radio, then the phone; any non-Get is an error
static int g_gets = 0, g_bad = 0;
static VmostCallback g_cb;
static int fConnect(VmostCallback cb, void*, int) { g_cb = cb; return 0; }
static int fReg(uint8_t, uint8_t) { return 0; }
static int g_pipe[2];
static int fFd(int* fd) { *fd = g_pipe[0]; return 0; }
static int fNone() { return 0; }
static int fSend(void* m) {
    const VmostMsgOut* o = static_cast<const VmostMsgOut*>(m);
    if (o->op != kMostOpGet) ++g_bad;
    ++g_gets;
    return 0;
}
#endif

int main(int argc, char** argv) {
    const int seconds = argc > 1 ? atoi(argv[1]) : 180;
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGINT, onSignal);
    signal(SIGTERM, onSignal);
    signal(SIGHUP, onSignal);
    VmostClient c;
#ifdef FAKE_CAR
    if (pipe(g_pipe) != 0) return 1;
    VmostApi api;
    api.connect = fConnect; api.shadowRegister = fReg; api.shadowDeregister = fReg;
    api.fileDescriptorGet = fFd; api.processMessages = fNone; api.disconnect = fNone; api.send = fSend;
    c.setApiOverride(&api);
#endif
    if (c.load() != VmostClient::kLoaded) {
        printf("the car's audio network is not reachable: %s\n", c.error().c_str());
        return 5;
    }
    int fd = -1;
    if (c.connect(&onMessage, NULL, 0) != 0) {
        printf("vmostd refused the connection\n");
        return 5;
    }
    if (c.fileDescriptorGet(&fd) != 0 || fd < 0) {
        printf("no file descriptor\n");
        c.disconnect();
        return 5;
    }
    const bool cm = c.shadowRegister(kConnectionMasterFblock, kConnectionMasterInst) == 0;
    const bool sm = c.shadowRegister(kStreamManagerFblock, kStreamManagerInst) == 0;
    printf("%.2f listening for %d s: connection master %s, stream manager %s\n", uptime(), seconds,
           cm ? "yes" : "REFUSED", sm ? "yes" : "REFUSED");
    const double end = uptime() + seconds;
    double ask = 0;
    while (!g_stop && uptime() < end) {
        if (uptime() >= ask) {
            ask = uptime() + 0.5;
            static const uint8_t whole[2] = {0U, 0U};
            VmostMsgOut m;
            buildVmostGet(m, kConnectionMasterFblock, kConnectionMasterInst, 0xC03U, whole, 2U);
            if (c.send(&m) != 0) printf("question not sent\n");
        }
        struct pollfd p = {fd, POLLIN, 0};
        poll(&p, 1, 100);
        if ((p.revents & POLLIN) != 0) {
            if (c.processMessages() != 0) { printf("vmostd closed the connection\n"); break; }
        } else if (p.revents != 0) {
            printf("vmostd has gone\n");
            break;
        }
    }
    if (sm) c.shadowDeregister(kStreamManagerFblock, kStreamManagerInst);
    if (cm) c.shadowDeregister(kConnectionMasterFblock, kConnectionMasterInst);
    c.disconnect();
    printf("%.2f done\n", uptime());
#ifdef FAKE_CAR
    printf("fake car: %d questions, %d other requests\n", g_gets, g_bad);
    return g_bad == 0 && g_gets > 0 ? 0 : 1;
#endif
    return 0;
}
