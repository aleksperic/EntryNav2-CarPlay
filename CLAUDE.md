# CLAUDE.md

Fork of [oguzkarcan/EntryNav2-CarPlay](https://github.com/oguzkarcan/EntryNav2-CarPlay), CarPlay for BMW's EntryNav2 head unit. Branch `usb-wifi` starts at v0.4.3 and adds wireless CarPlay through a USB Wi-Fi adapter. The guide for users is `usb-wifi/README.md`; keep its "What works" table true to what was seen in a car.

## Safety: this runs in a real car

- Ask before every step that changes something on the head unit. Reading is fine.
- The car must be parked. Never ask anybody to operate a test version while driving.
- Test from `/tmp/wtest` with `usb-wifi/car/start.sh` (bind mounts, gone after a restart). `usb-wifi/car/install.sh` is the only way to install; run `usb-wifi/car/test.sh` after every change to it or to `carplay-supervisor`. Never write to `/lib/modules`, `/opt` or start-up files, and never flash the unit, without a clear yes from the owner.
- Never load a kernel module that `usb-wifi/drivers/build.sh` did not report as `OK`, or together with BMW's own `cfg80211`.
- Do not change the Wi-Fi region. 5 GHz is only for the country the car is in.
- Never put passwords in commands or files. The owner logs in; reuse that connection (`ssh -o ControlMaster`).

## Never commit

- Files from a car: `zImage`, `kallsyms`, `config`, `Module.symvers`, `*.ko`, `*.so`. They belong in `build/`, which git ignores.
- Logs, VINs, MAC addresses, serial numbers, phone names, Wi-Fi passwords, e-mail addresses, paths of somebody's computer.
- Run `sh scripts/ci/check_repo_content.sh` before each commit.

## Build and test

- Host: `make -j4 test-host`. One test: `make build/host/test_alps_spp && build/host/test_alps_spp`.
- Head unit: GCC 4.7, ARMv7, in Docker, see `docs/BUILD.md`. Both must pass completely before a build goes into a car.
- C++11 as GCC 4.7 knows it (`-std=gnu++0x`), warnings are errors. No linking against vehicle libraries, only `dlopen()`.
- `make` rebuilds a test only if everything before it succeeded. After a failed build, an old test binary can still run and pass: check that the build itself returned 0.
- Every fault seen in a car gets a test that replays it.

## Where things are

| | |
|---|---|
| Bluetooth link, calling the iPhone | `src/platform/alps_spp.cpp` (PolyForm Noncommercial, keep its header) |
| Connection states | `src/platform/carplay_connectivity.cpp` |
| Hotspot, address server | `src/platform/wifi_ap.cpp` |
| Music after coming back, or without a source | `src/platform/bt_music_return.cpp` |
| Settings | `src/platform/safe_mode.cpp`, described in `docs/CONNECTIVITY.md` |
| Drivers | `usb-wifi/drivers/` |
| Installation, choice of app at each start | `usb-wifi/car/install.sh`, `carplay-supervisor` |

New behaviour is off by default and gets a setting.

## Facts from the car

Seen on software `202207190806`, kernel `3.12.25-FR21.0`. Other versions may differ.

- The iPhone has one iAP2 link and gives it to BMW's own link first: Bluetooth slot 0 or 1. The app drops those and calls on slot 5.
- `BtApplDeviceConnectInd` status: 0 connected, 4 refused or failed, 5 busy, 7 the old link is still there. Disconnect reason: 1 car, 2 phone, 3 link lost.
- Status 5 comes from the connection manager as a whole (`cmHostConReq`: pairing, search, reconnect, another connection), not from one slot, and a disconnect is refused for the same reasons. It once lasted more than 86 s. What caused it is not known; `usb-wifi/tools/bt_state.sh` shows which flag is set.
- The car reports a phone only when it connects. One that is connected already is in the table `hfp` of `libevo_btappl.so`: two entries of 192 bytes, flag bit 2 at `0x9c`, address at `0xb0`.
- An iPhone that gets no DHCP answer leaves the hotspot after 60 to 74 s.
- Audio routes in the ConnectionMaster: `0xC7` the phone's Bluetooth music, `0x01` radio, `0x315` CarPlay's own. Without CarPlay the car restores `0xC7` after the phone returns. With CarPlay it did not; `carplayd --audio-route build c7` did.
- After a restart of the head unit CarPlay can open before the phone's music link (function 4) is up. `0xC7` asked for in between was refused after 10 s (`ErrorCode 0x20`, info `c3`); 3 to 5 s after the link it was granted in 0.4 s.
- The car can end up with no source at all, only `0x84` and `0x85` in the table: the song runs silently and the car reports no volume level, so the picture stays dimmed at the volume knob. What drops the source is not known. `carplayd --audio-route remove 1` (radio) or `remove c7` recreates it for a test.
- Asking for `0xC7` makes iDrive open its Bluetooth player page (screen 1013) over CarPlay. The helper writes the app key file with the request, and the installed HMI plugin returns to CarPlay within about a second.
- Voice button: a short press starts BMW's assistant (route `0x36`) as well as Siri, so `voice_key_idrive=1`. Holding it starts Siri through Bluetooth (`0x1EC`) under BMW's screen. Calls used `0x90` and `0x93`.
- The menu runs `/opt/carplay/carplay-supervisor --service` instead of `carplayd` if it exists. Holding the volume knob did not restart the unit; `systemctl reboot` does.
- BusyBox 1.21: no `sed -E`, no `setsid`, `od` has no `-A`, `head` wants `-n`. `scp` stalls, use `tar` through `ssh`.
- Logs: the app writes to `/tmp/entry-carplay-service.log`. `app.log` is only the menu.

## Open

1. Position frozen or late while driving. The app sends no GPS in wireless mode; the cause is not known.
2. CarPlay after a restart is slow: the car's Bluetooth is busy (status 5) for up to 40 s, and a failed drop of BMW's link costs 20 s more.
3. App changes are offered to the original project in https://github.com/oguzkarcan/EntryNav2-CarPlay/pull/93. Next: driver scripts and installer, on a clean branch from its `main`, without this file.

## Credits and licence

Keep the credit to EntryNav2-CarPlay, EntryNav2-Android-Auto and the others in `README.md`, `usb-wifi/README.md` and `THIRD_PARTY_NOTICES.md`. The app is GPL-3.0-or-later except for the PolyForm files; as a whole it is not for commercial use. `usb-wifi/drivers/` is GPL-2.0.
