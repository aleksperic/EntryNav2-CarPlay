# Wireless CarPlay with a USB Wi-Fi adapter

For BMW and MINI cars with the **EntryNav2 (EntryEvo) head unit without Wi-Fi**. A TP-Link USB adapter supplies the Wi-Fi that wireless CarPlay needs.

> [!WARNING]
> **Experimental. Tested in one car.** You need root access to the head unit and you do this at your own risk. Set it up and test it only while parked. Try it first ([step 4](#4-try-it-in-the-car)): a restart of the head unit removes that. Install it ([step 5](#5-install-it)) only after it worked.

## Credits

**CarPlay itself is the work of [Oğuz Karcan](https://github.com/oguzkarcan) and the contributors of [EntryNav2-CarPlay](https://github.com/oguzkarcan/EntryNav2-CarPlay).** This branch only adds what a USB adapter needs. Without that project there would be nothing to add it to; please [support it](https://github.com/oguzkarcan/EntryNav2-CarPlay#support).

It also builds on:

- [EntryNav2-Android-Auto](https://github.com/Jiraiya43/EntryNav2-Android-Auto) by Jiraiya43: the head unit research and the Bluetooth code this branch extends
- [rtl8852bu-20250826](https://github.com/morrownr/rtl8852bu-20250826), maintained by morrownr: the Realtek driver for the adapter
- [ti-linux-kernel](https://git.ti.com/cgit/ti-linux-kernel/ti-linux-kernel/): the kernel source BMW's kernel is based on
- the projects named in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)

## Is it for my car?

| | Tested with |
|---|---|
| Head unit | EntryNav2, 1280×480, `/etc/version` `202207190806` |
| Kernel | `3.12.25-FR21.0` (`uname -r`). **The drivers fit no other kernel** |
| Adapter | TP-Link Archer TX20U Nano, sold as "AX1800" (Realtek RTL8852BU, USB `35bc:0108`) |
| Phone | iPhone 15 Pro |

If your head unit has its own Wi-Fi, you do not need this. Use the original project.

## What works

| | |
|---|---|
| Wireless CarPlay over the adapter, 2.4 GHz | Works |
| Staying connected | Works: 12 minutes without a drop, including picture |
| Music over the car's Bluetooth | Works. If the car has no source selected when CarPlay opens, the app asks for the iPhone's music as soon as its Bluetooth music link is up. Worked after both restarts tested with this version |
| Calls | Work: car speakers, no echo reported, music comes back afterwards |
| Siri | Hold the voice button on the wheel, or say "Siri". Siri answers, but BMW's voice screen covers CarPlay meanwhile. A short press is BMW's own assistant, see [settings](#what-was-changed-in-the-app) |
| CarPlay returns after you walk away and come back | Worked in all three tests, 20 to 25 seconds after Bluetooth was back |
| Music returns after you come back | Worked in both tests. With the radio on, the radio stayed on, tested once |
| CarPlay opens by itself after **Start**, with the iPhone already connected to the car | Works, 10 to 16 seconds after **Start** |
| Start after a restart of the head unit | Works, but slowly: the picture came 75 seconds to 2 minutes after **Start**. Most of that is the car's Bluetooth, which connects the iPhone late and is busy at first |
| *Start automatically* | Worked, tested once: picture 95 seconds after the head unit started, then the music by itself |
| Permanent installation | Works in one car, see [step 5](#5-install-it) |
| Without the adapter, or with the cable | The original app runs, as if this were not installed. Changing between cable and adapter needs no restart |
| 5 GHz | The hotspot works, but not offered here, see [Limits](#limits) |

## What you need

- Root SSH access to the head unit and an ENET cable. This guide does not cover getting root access.
- [EntryNav2-CarPlay v0.4.3](https://github.com/oguzkarcan/EntryNav2-CarPlay/releases/tag/v0.4.3) or v0.4.2, installed and started once.
- The adapter, a computer with Docker, and Rust for one small tool.

No ready-made drivers or programs are offered here. The drivers need two files from your own head unit that belong to BMW's software and must not be published.

## 1. Copy three things from your car

On the computer, in the main folder of this repository, with the car connected:

```sh
mkdir -p build/usb-wifi/car
H=root@169.254.1.0
ssh $H 'uname -r; cat /etc/version'      # must print 3.12.25-FR21.0
ssh $H 'cat /boot/zImage-3.12.25-FR21.0' > build/usb-wifi/car/zImage
ssh $H 'cat /proc/kallsyms' > build/usb-wifi/car/kallsyms
ssh $H 'cd /lib/modules && tar -cf - 3.12.25-FR21.0' | tar -xf - -C build/usb-wifi/car
mv build/usb-wifi/car/3.12.25-FR21.0 build/usb-wifi/car/modules
```

This only reads. If `ssh` refuses the old encryption, add
`-o HostKeyAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1 -o Ciphers=+aes128-cbc`.

## 2. Build the drivers

```sh
python3 usb-wifi/drivers/prepare_from_car.py build/usb-wifi/car
```

It must say that all symbols agree (`2234 of 2234` in the tested car). Then get the sources:

```sh
cd build/usb-wifi
git clone --branch ti-linux-3.12.y https://git.ti.com/git/ti-linux-kernel/ti-linux-kernel.git kernel
git -C kernel checkout cd575864034585878e26f45e14d2ed02e095a033
git clone https://github.com/morrownr/rtl8852bu-20250826 8852bu
git -C 8852bu checkout b6a299b4fe95cb6a37eec27a6c3b21cbaa6abfa8
cd ../..
```

And build:

```sh
docker build -t entrynav2-usbwifi usb-wifi/drivers
docker run --rm -v "$PWD:/r" entrynav2-usbwifi bash /r/usb-wifi/drivers/build.sh \
  /r/build/usb-wifi/kernel /r/build/usb-wifi/car /r/build/usb-wifi/8852bu /r/build/usb-wifi/out
```

On a Mac or Windows, put the kernel source on a disk that tells upper and lower case apart, such as a Docker volume. Otherwise files are lost when it is unpacked.

It ends with `OK:` and the two files `cfg80211.ko` and `8852bu.ko`. **If it does not, do not load them.**

## 3. Build the app and the adapter switch

The app, with all its tests (this takes a while). The first command is needed again after each restart of Docker; without it the second one ends with `exec format error`:

```sh
docker run --privileged --rm tonistiigi/binfmt --install arm
docker run --rm --platform linux/arm/v7 -v "$PWD:/src:ro" -v "$PWD/build/usb-wifi/out:/out" \
  --tmpfs /work:exec,size=3g debian/eol:wheezy sh -c \
  'sh /src/scripts/ci/wheezy_armhf.sh && cp /work/repo/build/ci-armv7-gcc47/carplayd /out/ && strip /out/carplayd'
```

The adapter first appears as a USB disk with Windows drivers. This tool ejects that disk:

```sh
rustup target add armv7-unknown-linux-musleabihf
(cd usb-wifi/tools/usbswitch && cargo build --release --target armv7-unknown-linux-musleabihf)
cp usb-wifi/tools/usbswitch/target/armv7-unknown-linux-musleabihf/release/usbswitch build/usb-wifi/out/usbswitch.armv7
cp usb-wifi/car/start.sh usb-wifi/car/stop.sh build/usb-wifi/out/
```

## 4. Try it in the car

Park, keep the ignition on, and plug in the adapter.

1. In **Media → Apple CarPlay**, turn **off** *USB cable instead of wireless*, *Wireless dongle* and *Car speakers*, and select **Stop**.
2. Copy the files to the head unit's temporary memory and load them:

   ```sh
   (cd build/usb-wifi/out && tar -cf - cfg80211.ko 8852bu.ko usbswitch.armv7 carplayd start.sh stop.sh) |
     ssh root@169.254.1.0 'mkdir -p /tmp/wtest && tar -xf - -C /tmp/wtest && sh /tmp/wtest/start.sh'
   ```

   It must end with `READY`. A line that starts with `STOP:` says what is wrong.
3. Select **Media → Apple CarPlay → Start Apple CarPlay**.
4. The iPhone must be paired with the car, with its Bluetooth on. If it is connected already, CarPlay opens after 10 to 15 seconds. If it connects later, allow up to 40 seconds.
5. Accept the CarPlay question on the iPhone if it appears.

### Going back

Run `ssh root@169.254.1.0 'sh /tmp/wtest/stop.sh'` or restart the head unit. The installed app and its settings are then as before. For CarPlay by cable, turn *USB cable instead of wireless* on again.

## 5. Install it

Only after step 4 worked. This adds files next to EntryNav2-CarPlay and changes none of its own: `/opt/carplay/usbwifi/` and `/opt/carplay/carplay-supervisor`, which the menu starts instead of the app when it exists.

1. Restart the head unit (`ssh root@169.254.1.0 'sync; systemctl reboot'`), so that the test from step 4 is gone. Leave CarPlay stopped and *Start automatically* off.
2. Put the package together and copy it to the head unit:

   ```sh
   cp usb-wifi/car/install.sh usb-wifi/car/uninstall.sh usb-wifi/car/carplay-supervisor usb-wifi/car/wireless.conf build/usb-wifi/out/
   cd build/usb-wifi/out
   python3 -c 'import hashlib,sys
   for f in sys.argv[1:]: print(hashlib.md5(open(f,"rb").read()).hexdigest() + "  " + f)' \
     carplayd cfg80211.ko 8852bu.ko usbswitch.armv7 wireless.conf carplay-supervisor uninstall.sh > MD5SUMS
   tar -cf - carplayd cfg80211.ko 8852bu.ko usbswitch.armv7 wireless.conf carplay-supervisor uninstall.sh install.sh MD5SUMS |
     ssh root@169.254.1.0 'mkdir -p /tmp/usbwifi-pkg && tar -xf - -C /tmp/usbwifi-pkg'
   cd ../../..
   ```
3. Install: `ssh root@169.254.1.0 'sh /tmp/usbwifi-pkg/install.sh'`. It must end with `INSTALLED`. A line that starts with `STOP:` says what is wrong; the installed app is then as before. The same command installs a newer build over an older one.
4. Restart the head unit, select **Start Apple CarPlay** and wait up to two minutes.
5. Turn *Start automatically* on only after that worked a few times.

What happens at each start:

| | |
|---|---|
| Adapter plugged in | Loads the driver and starts the wireless app, with your `carplay.conf` and the lines of `wireless.conf` on top |
| No adapter, another kernel, or the driver fails | Starts the original app with your own settings |
| *USB cable instead of wireless* is on | Starts the original app, for the cable |
| The head unit went down while the driver was loading | Does not load it again. To try once more, delete `/var/local/data/CarPlay/usbwifi.loading` |

The driver is loaded only when CarPlay starts. With *Start automatically* that is during the start of the car.

### Uninstall

Stop CarPlay in the menu, then `ssh root@169.254.1.0 'sh /opt/carplay/usbwifi/uninstall.sh'`. To switch it off without removing it, create the file `/var/local/data/CarPlay/usbwifi.disable`.

## If something goes wrong

| What you see | What to do |
|---|---|
| `STOP: adapter not found` | Use a USB port that carries data. `cat /sys/bus/usb/devices/*/idVendor` should show `35bc` or `0bda` |
| CarPlay does not open | Turn the iPhone's Bluetooth off for 15 seconds and on again. In `/tmp/entry-carplay-service.log`, `phone connected before the start: no` means the car did not have it connected for calls |
| The song moves but there is no sound, or CarPlay turns see-through at the volume knob | The car has no source. After a restart, wait until about 15 seconds after CarPlay opened. Otherwise select another source in **Media**, then the iPhone. With the cable the original app runs, which does not ask for the music |
| Nothing after coming back to the car | Wait two minutes, then Bluetooth off and on. In `/tmp/entry-carplay-service.log`, `status=5` means the car's Bluetooth was busy |
| Anything else | Restart the head unit |

Logs contain private data. Before you post one, remove what the [original README](../README.md#collecting-logs-for-bug-reports) lists.

## Limits

- **Do not install the drivers in `/lib/modules` or load them from a start-up file.** A driver that fails at every start can leave you without a working screen. The installer here does neither, and does not try again after a crash.
- BMW ships its own `cfg80211` for its built-in Wi-Fi. It does not fit this driver. Never load both.
- **5 GHz:** the car's Wi-Fi region must match the country you are in, and the power limits are not checked here. `start.sh` never changes the region and uses channel 6. Use only channels allowed where you are.
- The app does not send the car's GPS position to the iPhone. Maps uses the phone's own GPS, so keep the phone where it can see the sky.

## What was changed in the app

All of it is off unless `carplay.conf` turns it on; `start.sh` and the installed `wireless.conf` do that. Details are in [docs/CONNECTIVITY.md](../docs/CONNECTIVITY.md).

| Setting | What it does |
|---|---|
| `wifi_backend=hostapd`, `wifi_interface=wlan0` | Uses the adapter for the hotspot |
| `wifi_dhcp=1` | Gives the iPhone a network address. Without it, the iPhone left after about a minute |
| `bt_dial=1` | The car calls the iPhone for CarPlay instead of only waiting |
| `bt_dial_takeover=1` | Drops BMW's own app links first, which otherwise block CarPlay. The My BMW app loses its Bluetooth link meanwhile |
| `bt_music_return=1` | Brings the iPhone's music back after you return, unless you chose something else. Also asks for it when CarPlay opens and the car has no source at all, once the iPhone's music link is up |
| `voice_key_idrive=1` | A short press of the voice button no longer starts Siri. In the car this was built in, BMW's assistant answered the same press, so both ran at once. Remove the line if yours leaves the short press alone |

Tools for finding faults, all read-only: `tools/bt_state.sh` (why the car's Bluetooth is busy) and `tools/audio-listen` (the car's audio connections).

## Licence

- `drivers/`: GPL-2.0, like the kernel and the driver it is for.
- Everything else in this folder: GPL-3.0-or-later.
- **The app as a whole is not for commercial use.** Some of its files, including the Bluetooth file changed most here (`src/platform/alps_spp.cpp`), come from EntryNav2-Android-Auto and stay under the PolyForm Noncommercial License 1.0.0.

Not affiliated with BMW, Apple or TP-Link.
