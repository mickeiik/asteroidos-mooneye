# asteroidos-mooneye

Getting AsteroidOS fully working on a Mobvoi Ticwatch E (`mooneye`), starting with the parts the current port does not
support.

The end use is a small wrist remote for my own app, Sancho. This project does not depend on Sancho: the hardware comes
first, and the integration is chosen afterwards from what actually works.

## The watch

| | |
| --- | --- |
| Model | Mobvoi Ticwatch E (WF12086), codename `mooneye` |
| SoC | MediaTek MT2601, 2× Cortex-A7 (ARMv7), 512 MB RAM, 4 GB eMMC |
| Stock OS | Wear OS 2, Android 8.0, build `OWDR.180307.020`, patch 2018-08-01 (final, no more updates) |
| Kernel | 4.4.126 (stock Mobvoi build, used by AsteroidOS too) |
| Bootloader | `mooneye0.5.30.0.0.5`, **unlocked** |
| Serial | `<watch-serial>` |
| Kernel source | <https://android.googlesource.com/kernel/mediatek/+/android-mediatek-mooneye-4.4-oreo-wear-dr/> |

## Layout

| Path | What |
| --- | --- |
| `overlay/` | files copied into the AsteroidOS rootfs, replacing the nightly's |
| `native/` | C sources, built by `build-rootfs.sh` into static ARM binaries in `/usr/sbin` (zig, pinned in `mise.toml`) |
| `native/bionic/` | C sources built into libc-free `.so` files that Android's linker can preload, in `/usr/libexec/hal-droid/system/lib` |
| `probes/` | test programs run by hand on the watch, not in the image; each file says how to build it |
| `tools/build-rootfs.sh` | nightly rootfs + `overlay/` + `native/` + `images/nvram/` + unit changes → `images/build/rootfs.simg` (no root needed, uses debugfs) |
| `tools/extract-stock-contexts.py` | pulls the SELinux `*service_contexts` files out of the stock `boot` backup into `images/stock-contexts/` |
| `tools/extract-nvram.py` | pulls the factory files (`WIFI`, `BT_Addr`, `GPS`, …) out of the `nvram` partition backup into `images/nvram/` |
| `tools/raw-simg.py` | wraps the ext4 in a one-RAW-chunk sparse image; the bootloader refuses FILL chunks |
| `tools/preloader-fastboot.py` | puts the watch in fastboot from power-on, no adb or swipe needed |
| `tools/backup-partitions.sh` | copies every partition except `userdata` to `backup/<date>/`, checked by sha256 |
| `tools/build-kernel.sh` | builds the kernel (AsteroidOS patches + `kernel-patches/`) into `images/build/boot.img`; RAM-boot it with `fastboot boot` |
| `kernel-patches/` | our kernel changes, `git format-patch` from `src/kernel-mooneye`; `kernel-patches/debug/` are measurement-only (counters, raw firmware commands), not for a release kernel |
| `mce-patches/` | our mce changes on top of AsteroidOS's, `git format-patch` from `src/mce-src/mce`; `tools/build-mce-display.sh` builds the display module with them (called by `build-rootfs.sh`) |
| `hwc-patches/` | our changes to the compositor's Qt platform plugin (qt5-qpa-hwcomposer-plugin) on top of AsteroidOS's, `git format-patch` from `src/hwc-src/qpa`; `tools/build-hwc-plugin.sh` builds `libhwcomposer.so` with them (called by `build-rootfs.sh`) |
| `sensorlogd-patches/` | our asteroid-sensorlogd changes on top of upstream master, `git format-patch` from `src/sensorlogd-src/sensorlogd` (branch `mooneye-hr-keepalive`); `tools/build-sensorlogd.sh` builds the daemon and `tools/build-rootfs.sh` puts it in the image as the enabled user service `asteroid-sensorlogd`. Not sent upstream |
| `images/`, `backup/`, `src/` | downloads, builds, backups, this watch's NVRAM and stock context files, and the kernel source; not in git |
| `local/devices.env` | this watch's and phone's addresses and serial, which the README and scripts write as `<watch-bt-address>`, `<phone-bt-address>`, …; not in git. Probes on the watch read the phone's address from `/home/ceres/.config/mooneye-probes.env` (`PHONE=…`) |

## Everyday commands

Enter fastboot, from any state: run `python3 -I tools/preloader-fastboot.py`, then restart the watch (hold the button).
At power-on the MediaTek preloader shows up for ~3 s as `0e8d:2000` with a serial port; the script writes `FASTBOOT` to it
and the preloader answers `TOOBTSAF`. Needs this udev rule on the PC (installed on 2026-12-07):

```
# /etc/udev/rules.d/51-mediatek-preloader.rules
SUBSYSTEM=="tty", ATTRS{idVendor}=="0e8d", ATTRS{idProduct}=="2000", TAG+="uaccess"
```

Other ways: `adb reboot bootloader` from Wear OS. The documented diagonal swipe at power-on did not work for us.

From AsteroidOS: `ssh watch 'echo | sudo -S systemctl reboot --reboot-argument=bootloader'` lands in fastboot directly.

Build, flash and boot (the extract steps are needed once, after a fresh clone):

```bash
python3 -I tools/extract-nvram.py backup/2026-12-07/nvram.img images/nvram
python3 -I tools/extract-stock-contexts.py backup/2026-12-07/boot.img images/stock-contexts
./tools/build-rootfs.sh
fastboot flash userdata images/build/rootfs.simg
fastboot flash boot images/asteroidos-nightly/asteroid-mooneye-boot.img
fastboot reboot
```

Since 2026-12-08 the AsteroidOS kernel is flashed to `boot`, so the watch starts AsteroidOS on its own after a
reboot or an empty battery, and plain `systemctl reboot` works. Before that it was only sent with `fastboot boot`, and
any reboot or power loss fell back to the stock kernel. `fastboot boot` still works for trying a kernel without
flashing it.

Shell: `ssh watch` (`ceres`, empty password; `sudo` works with an empty password). The `watch` host is in
`~/.ssh/config`: 192.168.2.15, the PC gets 192.168.2.1 by DHCP. sshd listens on 22 (socket) and 2222 (`mooneye-sshd`).

Back to Wear OS: `fastboot flash boot backup/2026-12-07/boot.img`, `fastboot -w`, then reboot. **Never relock the bootloader with AsteroidOS on it**: that leaves the watch
unrecoverable.

Booting the stock kernel while AsteroidOS is on `userdata` boot-loops and ends on "Can't load Android system" with only
"Factory data reset" offered. That reset formats `userdata` and gives a working Wear OS.

## Backup

`backup/2026-12-07/`: every partition except `userdata`, plus `boot0`/`boot1` (preloader) and the first 1024 sectors
(partition table), 1.3 GB in all. Each file matches a sha256 taken on the watch (`SHA256SUMS`). `boot`, `system` and
`recovery` are the stock Wear OS ones (`boot` on the watch has been AsteroidOS since 2026-12-08).

`backup/2026-12-09/boot.img`: the `boot` partition before our kernel was flashed: the AsteroidOS nightly boot image
(`images/asteroidos-nightly/asteroid-mooneye-boot.img`) followed by zero padding. Restore with
`fastboot flash boot backup/2026-12-09/boot.img`.

## Changes to the nightly

- USB: the nightly's `usb-moded` mode switches fail on mooneye (every mode falls back to "Charging" within seconds; known
  upstream as AsteroidOS/meta-smartwatch#56 and #180). `usb-moded`, `android-tools-adbd` and `adbd-prepare` are masked,
  and `mooneye-usb-net` sets up one RNDIS gadget at boot with a DHCP server. On mooneye it takes the configfs path and
  the interface is `usb0`.
  Its log is `/var/log/mooneye-usb-net.log`. The Settings USB menu does nothing now.
- connman ignores `usb*` and `rndis*`.
- A second sshd on port 2222. The first try ordered `mooneye-usb-net` before `sshd.socket`; port 22 stayed closed. Not
  confirmed that the ordering was the cause, as both changes went in at once.
- Wi-Fi: the MT6630 driver is built into the kernel and only needs `echo 1 > /dev/wmtWifi` after `6620_launcher`
  (started by android-init) has brought the combo chip up. Nothing in AsteroidOS does that write; `mooneye-wifi-on`
  does, at boot. connman handles the rest. Log: `/var/log/mooneye-wifi-on.log`.
- Wi-Fi factory data: before power-on, `wmt-wifi-nvram` hands the driver this watch's 512-byte `WIFI` NVRAM record
  (ioctl `WIFI_IOCTL_SET_NVRAM` on `/dev/wmtWifi`, read by `glLoadNvram` in `gen3/os/linux/gl_init.c`). Without it the
  driver logs "load manufacture data fail" and makes up a new MAC at each boot, so connman never finds its saved network.
  With it: "Using host-supplied MAC address", the factory MAC `<watch-wifi-address>`, and the record's TX power calibration.
- Wi-Fi power save: the driver starts with it off (CAM, radio always awake). Once connman has brought `wlan0` up,
  `mooneye-wifi-on` turns it on with `wifi-pm` (nl80211, like `iw dev wlan0 set power_save on`; the image has
  no `iw`). Measured from the PC: idle ping 4 ms average with it off, 115–150 ms average (max ~400 ms) with it on, no
  loss. It survives a connman disconnect/reconnect. Battery gain not measured.
- Wi-Fi across sleep: see [Wi-Fi and suspend](#wi-fi-and-suspend). `mooneye-wifi-on` also sets wake-on-WLAN
  "disconnect"; `mooneye-wifi-screen` turns the driver's suspend mode on while the screen is off.
- Android service managers: `overlay/init.rc` (AsteroidOS's own `/init.rc`, edited) starts `servicemanager` and a new
  `hwservicemanager` entry with `LD_PRELOAD` of the SELinux stub, and the stock `*service_contexts` files go to `/`.
  See [Android services](#android-services).
- `/etc/fstab`: `systemd-remount-fs` failed at every boot (system "degraded"). `/dev/pts` is mounted before systemd
  as `none`, and this kernel rejects `ptmxmode` (no `CONFIG_DEVPTS_MULTIPLE_INSTANCES`); the line is now
  `none /dev/pts devpts mode=0620,gid=5`.
- Audio: `66-mooneye-audio.rules` gives `/dev/eac` the stock `root:audio 0660`; AsteroidOS left it `root:root 0600`.
- Always-on display: `asteroid-launcher-ambient-fix` patches the launcher at boot so it no longer redraws the watch
  face on every resume from suspend (see [Battery drain](#battery-drain-2026-12-09)). Same pattern as
  `mt6630-ble-fix`: the stock binary is copied to a tmpfs, patched, checked by md5, given the stock file capabilities
  and bind-mounted over the original. Patch source: `tools/launcher-ambient-fix/`.
- Still mesh in apps: `asteroid-flatmesh-still` patches qml-asteroid's controls plugin at boot so `FlatMesh` (the
  mesh behind every app) starts still instead of redrawing the screen about 11 times a second (see "The animated
  wallpaper costs about 27 mA"). One word: the constructor's `setAnimated(true)` becomes `setAnimated(false)`.
  Same pattern as the launcher fix (tmpfs copy, md5 check, bind mount). `tools/build-rootfs.sh` now enables both
  through `sysinit.target.wants` links; on the watch the launcher fix had only been enabled by hand.
- `firmwared` starts before `android-init` (`firmwared.service.d/mooneye.conf`). It ignores firmware requests made
  before it started; when the combo chip asked for its patch before 13.5 s, Bluetooth failed to power on.
- Kernel: `boot` holds our kernel since 2026-12-09, build #42 since 2026-12-13 22:05 (`tools/build-kernel.sh`):
  the nightly's kernel source (AsteroidOS patches) plus `kernel-patches/0001`–`0015`, no debug patches, same
  ramdisk. Its source branch is `mooneye-release` in `src/kernel-mooneye` (debug patches on top: `mooneye-debug`).
  Flashed image verified against the partition (sha256 of the first 6979584 bytes, `f2f5c201…`); it is the same
  image that was RAM-booted and tested on the cradle (`probes/reask-asleep.sh`, see the standby section), and it
  booted on its own after the flash. Earlier `boot` contents: build #40 (0001–0014, sha256 `98a9e804…`) in
  `images/build/boot-k40.img`, build #38 (0001–0013, sha256 `02a88d1c…`) in `images/build/boot-k38.img`, build #35 (0001–0012, sha256 `253fa93e…`) in `backup/2026-12-13-k35/`, build #33 (0001–0011) in `backup/2026-12-12-k33/`, build #31 (0001–0010) in `backup/2026-12-11-k31/`, build #30 (0001–0009) in
  `backup/2026-12-10-k30/`, build #28 (0001–0008) in `backup/2026-12-10-k28/`, build #17 (0001–0006) in
  `backup/2026-12-10/`, the nightly's kernel in `backup/2026-12-09/`.
- Root directory: `/` on the watch was owned by uid 1000 (`ceres`) with mode 0771; the image has root:root 0755,
  so something changed it on the watch at some point (not found; it is not redone at boot). systemd refused
  paths through it ("unsafe path transition" from `systemd-tmpfiles`) and `systemd-resolved` failed at every boot
  ("Failed to connect to system bus: Permission denied"). Set back to root:root 0755 on 2026-12-09; after a reboot
  it stays so, and `systemd-resolved` runs.
- Boot waited ~85 s for the kernel's random pool: `systemd-random-seed` blocks until `getrandom()` works, and
  D-Bus, Wi-Fi, Bluetooth and SSH are ordered after it (basic.target at 96 s). This 4.4 kernel has no hardware RNG
  driver for the watch. Two changes: `systemd-random-seed.service.d/mooneye.conf` credits the saved seed
  (`SYSTEMD_RANDOM_SEED_CREDIT=1`; the file is marked creditable by systemd, private to the watch, root 0600, and
  neither image ships one), and `sysctl.d/60-mooneye-random.conf` sets `kernel.random.urandom_min_reseed_secs` to 0:
  crediting alone changed nothing (pool initialized at 95.6 s) because 4.4 moves entropy from the input pool to
  the nonblocking pool at most once a minute, 64–128 bits at a time. With both: pool initialized at 9.2 s,
  basic.target at 9.9 s, SSH at ~20 s; Wi-Fi, Bluetooth and `systemd-resolved` up. Do not copy a userdata image that
  contains `/var/lib/systemd/random-seed` to another watch.
- GPS: `/init.rc` starts `mnld` and creates its folders; `mooneye-gps-epo.timer` downloads orbit predictions;
  `mooneye-gps-guard.timer` turns the GPS off when its client died; `mnl.prop` turns the debug log off. See
  [GPS](#gps).

## Wi-Fi and suspend

The watch suspends by itself (`/sys/power/autosleep` = `mem`) once the screen is off and no wake lock is held; on the
cradle it mostly stays awake.

Problem, measured off the cradle on 2026-12-07: the watch stopped answering pings at its first suspend and never came
back, even after waking it. At suspend the driver sent a deauthentication (`authSendDeauthFrame`) and closed the link
(`rlmFillSyncCmdParam … N=0 closed`); after resume `wlan0` stayed `NO-CARRIER` while connman still said
`Connected = True`, so nothing reconnected. Cause: with no wake-on-WLAN configuration, cfg80211 disconnects every
interface at system suspend (`wiphy_suspend` → `cfg80211_leave_all`). The driver advertises
`WIPHY_WOWLAN_DISCONNECT | WIPHY_WOWLAN_ANY`, but nothing enabled it.

Fix: `wifi-pm wlan0 wowlan disconnect` (like `iw phy phy0 wowlan enable disconnect`). Same test after: 7 minutes off
the cradle, link never closed, pings answered throughout.

Second problem: the watch keeps waking. It suspends and resumes up to once a second, woken by the Wi-Fi chip's SDIO
interrupt (`CPU WAKE UP BY: EINT :0x2000`, then `ksdioirqd` on `msdc1`). Quiet network, no pings from us:
113 suspend cycles in 2 minutes. Android avoids most of this with the driver's suspend mode (`wlanSetSuspendMode`:
the packet filter stops passing multicast; kernel patch 0007 adds other networks' broadcast frames, see
[below](#other-networks-broadcast-frames-dropped-in-the-chip-2026-12-10)), which its wpa_supplicant turns on at screen off with
the private command `SETSUSPENDMODE 1` (the driver's own early-suspend hook is compiled out). `mtk-wifi-cmd` sends it
(`SIOCDEVPRIVATE+1`), and `mooneye-wifi-screen` follows mce's `display_status_ind` signal: off → 1, on/dimmed → 0.
With it: 69 cycles in 2 minutes, with stretches of ~20 s asleep. What still wakes it is not known yet.

Off the cradle with the normal setup (power save off, factory Bluetooth record, phone connected), 2026-12-08:
14 minutes, 277 suspends, pings and ARP from the PC answered every ~23 s throughout (a few single ARP misses), no
Wi-Fi disconnect, phone link held.

An earlier outage the same day was caused by a test setting: with Bluetooth sleep disabled in `/data/BT_Addr`
(sleep mode byte 0), Wi-Fi stops answering whenever a Bluetooth connection is up (reproduced on the cradle: ping and
ARP both lost during each LE connection; with the factory record ping holds and only an occasional broadcast ARP is
missed). Off the cradle in that state the chip's Wi-Fi TX counter stopped (`Data TX` frozen in the driver's stats
dump) while RX went on, the access point dropped the watch for inactivity (reason 4), and reconnects then failed with
"Authentication … timed out" / `ASSOC-REJECT status_code=16` until `connmanctl disable wifi` / `enable wifi`. Not seen
with the normal setup.

Waking by hand from a forced suspend (`autosleep` off, `echo mem > /sys/power/state`) left USB networking down until
the watch was put back on the cradle; the RTC wake alarm (`/sys/class/rtc/rtc0/wakealarm`) did not wake it.

## NVRAM

`nvdata` is all zeros on this watch. The factory data is in the `nvram` partition, a MediaTek NVRAM backup region:
a table at 0x34 of 0x8c-byte entries (flags, offset, size, path), data from 0x20000, each size 2 bytes over the file.
It holds `BT_Addr` (64), `WIFI` (512), `WIFI_CUSTOM` (4), `GPS` (52), `FILE_VER`, `AUXADC`, `MD_SBP`.

- Wi-Fi MAC: `<watch-wifi-address>` (used).
- Bluetooth address in `BT_Addr`: `<watch-bt-address>` (used: the build installs the file as `/data/BT_Addr`).
  See [Bluetooth address](#bluetooth-address).
- `WIFI` country code is empty, so the driver picks its default power table (index 234).

## Sensors

The CyWee sensor hub HAL (`sensors.cywee.so`, passthrough) lists 41 sensors, among them accelerometer, gyroscope,
magnetometer, heart rate (handle 4), heart rate touch (5), step detector (14), step counter (15), significant motion,
tilt and wrist tilt (27). `probes/sensor-probe` reads them through libhybris like sensorfw does (stop `sensorfwd` first).

Measured on 2026-12-07, worn: heart rate 70–72 bpm (29 events in 45 s), touch reports 1.0 on skin, step counter counts
up while walking (52 events), accelerometer ~10 m/s² on Z when flat. After each activation the HAL sends one empty event
with version 0; sensorfw logs "incorrect event version" for it and drops it. Real events carry version 104.

`sensorfwd` runs with the hybris adaptors, including step counter and HRM, and the image has QtSensors 6.11 with its
sensorfw plugin (`/usr/lib/plugins/sensors/libqtsensors_sensorfw.so`) and the QML module. What is missing is an app or
watchface that reads heart rate or steps; `asteroid-compass` is the only sensor app in the image. `asteroid-health`
exists on GitHub but is not in the nightly feed; its logger, `asteroid-sensorlogd`, is (installed by hand, see
"sensorlogd's heart-rate sampling" under Battery drain). There is no QML runner in the image to test the chain headless.

Compass: sensorfw's compass chain plugin (`libcompasschain-qt6.so`) uses classes from four other plugins
(magcalibrationchain, downsamplefilter, avgaccfilter, declinationfilter) without linking to them, so it failed to
load (`undefined symbol: _ZN19MagCalibrationChain16resetCalibrationEv`) and `asteroid-compass` showed no heading.
`sensorfwd.service.d/mooneye-compass.conf` preloads those four libraries. Checked on 2026-12-07: every sensorfw
plugin with hardware behind it now loads, and the compass needle follows north off the cradle.

Not on this watch: no light or proximity sensor in the HAL's 41 sensors, no NFC device or driver. The magnetometer
reads ~900 µT on the cradle (it holds the watch with magnets), so compass tests have to be off the cradle.

Tests that run while the watch is off the cradle: start them with `systemd-run` (logind kills an SSH session's processes
at logout, `nohup` included) and take a wake lock (`echo name > /sys/power/wake_lock`), or the watch suspends and
freezes them. While suspended the watch is off Wi-Fi.

## Android services

AsteroidOS's `/init.rc` (android-init) starts `servicemanager` and `vndservicemanager`; both abort, and there is no
`hwservicemanager` and no `logd` binary. Causes: the `*service_contexts` files are missing (they are in the stock boot
ramdisk) and the kernel runs `selinux=0`, so `getcon()` fails. With the stock files at `/` and
`native/bionic/libselinux_stubs.c` preloaded, `servicemanager` and `hwservicemanager` run; both are in the image now.
`vndservicemanager` still aborts, even with the stub (vendor service contexts), and android-init restarted it every
~5 s forever. Only `vndservice` and the media OMX service use `/dev/vndbinder`, and neither runs, so our `/init.rc`
marks it `disabled`.

The sensors, audio and GPS HALs are passthrough (no `*-service` in `/vendor/bin/hw`). Sensors work without the
managers; the audio HAL does not (see [Audio](#audio)).

## Audio

PulseAudio uses the MediaTek HAL (`audio.primary`) through `module-droid-card`: `sink.primary` (speaker) and
`source.droid` (microphone). On the plain nightly it never works, for two reasons:

- Opening the HAL never returns while `servicemanager` is down: PulseAudio sat in `hrtimer_nanosleep` right after
  "Loaded hw module audio.primary", systemd killed it at the 90 s start timeout, and it started over.
- `/dev/eac` is `root:root 0600`, so the HAL, running in PulseAudio as `ceres`, cannot open it. Output is silent and
  the microphone returns exact zeros.

Checked on 2026-12-07: with both fixes applied by hand, the notification sound played on the speaker (heard) and a
6 s microphone recording had room noise around 480 RMS with peaks up to 29597 where we tapped or spoke. After a
reboot with the image's files, the managers, `/dev/eac` and PulseAudio came up on their own and the microphone again
recorded room noise (~500–600 RMS). The image has no
`paplay`; `pactl upload-sample` + `pactl play-sample` play a file, and `gst-launch-1.0 pulsesrc device=source.droid
... ! wavenc ! filesink` records.

## GPS

The MT6630 GPS needs `mnld`, MediaTek's daemon (stock `/vendor/etc/init/mnld.rc`, `class main`). AsteroidOS's
`/init.rc` does not start it; ours does, as root, because `/dev/gps` and `/dev/stpgps` are root-only. The GPS HAL
(`gps.mooneye.so`) talks to it through `/data/gps_mnl/hal2mnld` (`root:3003 0660`). libhybris' `test_gps` prints
NMEA and fixes. Nothing in AsteroidOS uses GPS: no geoclue, no location service.

Orbit predictions: `mnld` reads `/data/misc/gps/EPO.DAT` at each GPS start. On Wear OS the framework downloaded it;
`mooneye-gps-epo` (timer: 2 min after boot, then every 6 h) fetches MediaTek's public
`https://wepodownload.mediatek.com/EPO_GR_3_1.DAT`: GPS + GLONASS, 3 days in 12 six-hour segments of
(32 + 24 satellites) × 72 bytes = 48384 bytes. The service does not wait for `network-online.target`: that waits on
systemd-networkd, which does not run Wi-Fi here (connman does), so it never comes.

Measured on 2026-12-07, outdoors:

- No EPO, cold start: after ~2 min outside, 6 GPS + 3 GLONASS satellites heard (up to 32 dB-Hz), orbits decoded for 3,
  no fix yet (a 3D fix needs 4). `mnld`'s log (`/data/misc/gps/gpsdebug.log.*`) said
  `Open /data/misc/gps/EPO.DAT fail` and kept asking for EPO (`QEPO_Request`).
- With EPO, and that partial state from the first try: fix in the first NMEA sentence, ~1 s after `test_gps` started.
  9 satellites used (13 GPS + 9 GLONASS in view), HDOP 1.21, reported accuracy 4.1 m.

Not measured yet: a cold start with EPO only, and what GPS costs in battery.

`mnld` problems found, and what handles them:

- A client that dies without stopping (crash, `SIGTERM`) leaves the session running: `mnld` keeps `/dev/stpgps`
  open, so the chip stays on and the driver's `gpswakelock` (taken in `GPS_open`, released in `GPS_close`) stays held,
  and the watch never suspends. Measured: still held 160 s after `test_gps` got `SIGTERM`; a clean stop releases it
  within 5 s. `mooneye-gps-guard` (timer, every minute) kills `mnld` when it holds the device and no process has
  `gps.mooneye.so` loaded; android-init restarts it, the close powers the GPS off and releases the lock.
- `libmnl` opens `EPO.DAT` at every GPS start and never closes it (15 handles after ~6 sessions, replaced files
  included). After each download `mooneye-gps-epo` restarts `mnld` if the GPS is off.
- By default `mnld` writes a debug log to `/data/misc/gps/gpsdebug.log.*`: 8.9 MB in 40 min. The image ships
  `/data/misc/gps/mnl.prop` with `debug.dbg2file=0`. Other keys it reads: `timeout.sleep`, `timeout.pwroff`,
  `EPO_enabled`, `BEE_enabled`, `GNSS_MODE`, … (defaults already power off after a clean stop).
- `kill` (SIGTERM) does not stop `mnld`; `kill -9` does, and android-init restarts it.

## Bluetooth address

Bluetooth runs on the kernel's `hci_stp` driver (`hci0`, bus UART) with BlueZ's `bluetoothd`; no Android Bluetooth
stack. At each Bluetooth power-on (boot, `hciconfig hci0 up`) the driver sends the chip its address and radio settings,
from the first file it can read:

1. `/data/BT_Addr` ("Load custom BT config success"): the same layout as the NVRAM `BT_Addr` record (address, voice,
   codec, radio, sleep, features, TX power offset, coex). The build copies this watch's factory record there.
2. `/data/bluetooth/BT.cfg` ("internal BT config"): if missing, the driver writes MediaTek defaults into it (address
   `00:00:46:66:20:01`). On the plain nightly the folder does not exist, so this fails too ("Load internal BT config
   failed!"); the build now creates it.

Checked on 2026-12-08: with `/data/BT_Addr` in place, `hciconfig hci0 down`/`up` brings `hci0` up with
`<watch-bt-address>`, and the watch advertises with it. Earlier findings, kept for reference: the vendor command `0xFC1A`
sets the address in the chip but not in the kernel's copy, and BlueZ's public-address setting needs a `set_bdaddr`
hook the driver lacks (`probes/bt-public-addr`). The stock Wear OS library (`libbluetooth_mtk.so`) sends the same
fields: address, radio, TX power offset, sleep timeout, coex.

## Bluetooth connections

**Fixed (2026-12-09): the chip firmware.** MediaTek's watch build of the MT6630 patch (`mt6630_patch_e3_1_hdr.bin`,
build 20180403, platform 1527) aborts every LE peripheral connection event while the chip CPU runs below 80 MHz. The
chip clocks down to 32 MHz when it can sleep, which is what both Wi-Fi power save and Bluetooth sleep allow; that is
why both broke LE links, and why each Wi-Fi power change dropped the link. AsteroidOS found and fixed this upstream
(meta-smartwatch commit `b6a24ea2ab`, 2026-11-20, after the nightly this image is built from): `mt6630-ble-fix`
copies the patch to `/run`, changes one instruction (`movi55 a5,6` → `movi55 a5,-1`, byte `0x89bb`: `0xa6` → `0xbf`,
so the abort condition can't be reached), checks the md5 (`bc0ec2a9…` → `c38af922…`) and bind-mounts it over the
original before `android-init` starts the chip. Our file has the md5 the fix expects for mooneye. Added in
`overlay/usr/sbin/mt6630-ble-fix`; the stock file is not modified.

Verified with the Pixel 7a in Gadgetbridge, on the cradle (watch awake), each with a fresh `btmon` capture:

| Setting | Before the fix | With the fix |
|---|---|---|
| Wi-Fi power save on (FAST PS) | link lost within seconds (0 of 5 PC tests held) | held 2 min, 0 disconnects |
| Wi-Fi off for 1 min, then on again | link dropped each time, back after 30–60 s | held throughout, 0 disconnects |
| Stock Bluetooth sleep timings, power save on | 2 of 6 held even with power save off | held 3 min, 0 disconnects |

So the watch now runs like stock: Wi-Fi power save on (`mooneye-wifi-on`) and stock Bluetooth sleep timings
(`tools/build-rootfs.sh` writes them into `/data/BT_Addr`, as stock's `libbluetooth_mtk` does from
`ro.mediatek.bt.sleep`). The history below is how the symptom was narrowed down before the cause was known.

### Before the fix

Symptom, before the fix: every LE connection to the watch dropped within seconds (seen with a Pixel 7a in
Gadgetbridge, "connected" then a PIN/passkey error, and with a PC running BlueZ, `le-connection-abort-by-local`). In
`btmon` on the watch the link gets `LE Connection Complete`, then nothing from the other side, then
`Disconnect Complete`, reason `Connection Timeout (0x08)`. Adverts worked (-53 dBm at the PC).

**Cause: Wi-Fi power save.** With `wifi-pm wlan0 powersave on`, connections drop; with it off, they hold. Measured on
2026-12-08, PC connection plus a fresh `btmon` per test, all on one boot: power save off 3 of 3 held, then on 0 of
3, then off again 3 of 3 (no chip reset or power cycle in between). Once power save has been on, turning Wi-Fi off
entirely (`connmanctl disable wifi`, `echo 0 > /dev/wmtWifi`) does **not** bring connections back (0 of 3); turning
Wi-Fi on again with power save off does (3 of 3). `mooneye-wifi-on` used to turn power save on at every boot, so
connections failed after every boot.

The fix: `mooneye-wifi-on` leaves power save off (the driver's default, always awake). Checked after a boot with it:
`wlan0` up, power save off, Wake-on-WLAN set; PC connections held in most 10 s tests (see below). Cost: Wi-Fi
stays fully awake while associated; battery impact not measured yet. Wake-on-WLAN `disconnect` does not affect
Bluetooth (4 of 4 held with it set), nor does the screen-off Wi-Fi suspend mode
(`SETSUSPENDMODE 1` 5 of 5, `0` 5 of 5).

Not settled: even with power save off, some 10 s PC tests still end in a supervision timeout (after the fix boot:
6 of 11 held in the first minutes, then 9 of 10 later in the same boot, after a manual chip power cycle with power save still off).

Phone link with the fix: on that same boot, the Pixel 7a connected at about 5 h of uptime and was still connected
3 h 39 min later with no disconnect in a btmon capture of the whole period (watch asleep most of the time).
Earlier, after a chip reset (which also leaves power save off), it held through 25 minutes of sleep (181 suspends)
and delivered notifications.

How this was found: a whole-chip reset (`echo 0x6 0x0 0x0 > /proc/driver/wmt_dbg`) or a full chip power cycle
(Wi-Fi off, `echo 0x7 0x9 0x0` and `echo 0x7 0x0 0x0` to `/proc/driver/wmt_dbg` until the driver logs
"[POWER_OFF] and power down chip", then `echo 0x7 0x0 0x1`) made connections work, but only when Wi-Fi came back
without power save: the Wi-Fi driver's own recovery after a reset drops power save, while restarting
`mooneye-wifi-on` turned it on again. The earlier reset experiments that "never worked with Wi-Fi off" had turned
power save back on afterwards. The reset script was removed; it is in git history (`mooneye-combo-reset`).

Driver source notes (`common/common_main`): the first power-on and a reset run the same chip init
(`wmt_core_stp_init`: config file, patch download, coex, init tables); the chip config `mt6630_ant_m1.cfg` is applied
at boot too (its direct load fails with -2 but the fallback loader serves it, like the patches).

Ruled out as causes, each tested with a fresh connection: the STP power save (`echo 0x0 0x0 0x0 > /proc/driver/wmt_dbg`,
command 0 `wmt_dbg_psm_ctrl`), suspend and deep idle (a wakelock and `echo dpidle 0 > /sys/power/dpidle_state`), the
factory vs default radio values, the BT sleep setting (earlier test; the stock timings below do matter), the loopback function toggles seen at boot, restarting
`mnld`, and the time since boot. AsteroidOS runs BlueZ LE-only (`ControllerMode = le`), so "discoverable" fails by
design; phones find the watch by its LE advert. Testing note: a PC that keeps a pairing the watch no longer has gets
disconnected with `Authentication Failure (0x05)` when BlueZ tries to pair; that is not this bug.

### Why power save breaks it: what was compared with stock (2026-12-08)

Leaving power save off is a workaround: stock Android runs this chip with Wi-Fi power save. The real cause is not
found. Compared with the stock system image (`backup/2026-12-07/system.img`):

- Same: the chip firmware and patches, `WMT.cfg` (only the antenna file name, so co-clock stays off),
  `mt6630_ant_m1.cfg` (identical checksums with `/system/etc/firmware` on the watch); the Wi-Fi and WMT driver code
  (same strings in both kernels, apart from the AsteroidOS kernel's added `hci_stp`).
- Same: the Bluetooth vendor init. Stock `libbluetooth_mtk.so` sends address, PCM, radio, TX power offset, sleep
  timeout (`0xFC7A`) and coex adjust (`0xFC22`) from the NVRAM `BT_Addr` record; the AsteroidOS kernel's `hci_stp` has
  the same table and fills it from `/data/BT_Addr`. Coex adjust is all zeros in this watch's record.
- Different: the stock library overwrites 2 record fields from properties before sending: codec from
  `ro.mediatek.bt.codec=0x02001003` (same as the record) and sleep bytes 1-4 from `ro.mediatek.bt.sleep=0x00100010`
  (`03 10 00 10 00 00 04` instead of the factory `03 40 1f 40 1f 00 04`). Field meanings are not known.
- Not used by stock: the `/dev/stpbt` PSM ioctl (no reference in the stock Bluetooth libraries).
- `wlan_assistant` (stock) pushes NVRAM and an optional `/etc/firmware/wifi.cfg` (absent in stock); we push the same
  NVRAM record.
- The 32 kHz RTC clock is exported to the chip at boot (`RTC_GPIO user 9 enable = 1 32k`, "rtc clock exported") and
  no disable appears later in the boot log.

Measured with the PC 10 s test, watch kept awake, on 2026-12-08:

| Bluetooth sleep bytes (`/data/BT_Addr`, offset 18) | Wi-Fi power save | Held |
|---|---|---|
| factory `03 40 1f 40 1f` | off | 4 of 4 |
| stock `03 10 00 10 00` | off | 2 of 6 (all failures: connection timeout) |
| sleep mode 0 `00 40 1f 40 1f` | off | 8 of 8 |
| sleep mode 0 | on | 0 of 5 (connection timeout) |
| factory, after turning power save off again | off | 3 of 3 (no chip power cycle needed this time) |

So the stock sleep timings make connections fail on our system even with power save off, and turning Bluetooth sleep
off does not make power save safe. Both point at the chip losing LE timing when it sleeps (a peripheral that wakes at
the wrong moment misses connection events and times out), but which part of sleep is wrong, and why stock works with
the same firmware, is not known. The factory values stay; the phone link holds with them and power save off.

## Charging (2026-12-08)

The watch charges the battery with only about 100 mA, on a PC port and on a wall charger alike. The kernel's own reading
is `I=(103)`–`(110)` in dmesg, and the fuel gauge (`bq27421`, 300 mAh design, 278 mAh full) agrees: about +34 mA net with
the screen off and the watch awake over Wi-Fi SSH.

- There's no separate charger chip: the MT6323 PMIC's linear charger does it (the I²C buses hold only the touch screen,
  the sensor hub and the gauge).
- The driver asks for 500 mA for every charger type (`Default CC mode charging : 50000`). The nearest entry in its
  `CS_VTH` table (1600 … 450, 300, 200, 70 mA) is 450 mA. The PMIC register `0x8` (`RG_CS_VTH`, bits 3:0) reads 12,
  which is that 450 mA entry.
- Register `0x4` has `RGS_CS_DET` set: the charger counts itself at its current limit, even though only about 100 mA
  flows. So the 450 mA steps are nominal; on this board they come out at about a quarter of that. That fits a larger
  current-sense resistor than the table assumes; we haven't confirmed it on the board.
- The stock kernel (also 4.4.126) has the same charging config block (CC currents, CV voltages, thresholds) and the same
  `CS_VTH` table, byte for byte. Charging isn't slower because of AsteroidOS's kernel.
- The kernel's charger-voltage reading (`VChr`, `ADC_Charger_Voltage`) is about 3.85 V on both chargers, only about 80 mV
  above the battery. Not explained; it isn't the cause, since the current limit is reached.
- On a PC the USB connection holds `USB suspend lock`, so the watch never sleeps and uses most of the 100 mA itself:
  74 → 76 mAh in 15 minutes, about +8 mA. On the wall charger the watch can suspend: 77 → 83 mAh in 13 minutes, about
  +27 mA. A wall charger fills it faster than the PC.

Register addresses and fields come from the running kernel's `upmu_get_*`/`upmu_set_*` functions; `pmic_access`
prints decimal, and only input longer than 5 characters writes. No PMIC register was written.

## Battery drain (2026-12-09)

Wi-Fi without power save was the drain. Off USB, with the screen off and no phone connected, the fuel gauge read:

| 20 min each | Gauge | Average |
|---|---|---|
| Wi-Fi on | 102 → 82 mAh | 60 mA (≈ 4.5 h on a full battery) |
| Wi-Fi off (`connmanctl disable wifi`) | 82 → 80 mAh | ≈ 6 mA (1 mAh resolution, so 3–9 mA) |

The battery is healthy (`charge_full` 278 of 300 mAh design).

- **The watch slept through both phases.** `tools/battlog.sh` counts CPU time: over the 40-minute test the CPU was awake about 5 minutes, all of it in the stretch on USB before the test started. So the 60 mA isn't the watch staying awake. It is most likely the Wi-Fi radio itself: power save was off (CAM, always listening) because power save broke Bluetooth. Not measured directly.
- **On a charger it's different.** There the watch thrashed: autosleep tried to suspend 3.4 times a second (433 attempts in 126 s, 305 failed). Each suspend that got through was ended within milliseconds by the Wi-Fi chip's interrupt (`WAKE UP BY: EINT :0x2000`), and most others aborted on the driver's `WLAN tx_thread` wake lock. A trace showed SDIO interrupt → `hif_thread` → `tx_thread` with almost no traffic (2 TX, 1 RX packets in 20 s), and the driver's debug levels showed no RX frames or firmware events. With Wi-Fi off, 116 attempts in 645 s, woken only by `EINT :0x10000` (charger polling). The trigger in the driver or firmware isn't found.
- **Side cost:** the kernel logs ~40 lines per suspend attempt (7,400 a minute while thrashing). journald wrote them to eMMC (232 MB). The journal is now in RAM (`overlay/etc/systemd/journald.conf.d/mooneye.conf`).
- **The fix: Wi-Fi power save**, as stock Android runs it, now that the chip firmware fix keeps Bluetooth working with it ("Bluetooth connections"). `mooneye-wifi-on` turns it on (FAST PS). Measured 2026-12-09, off USB, screen off, Pixel 7a connected in
  Gadgetbridge (`/tmp/drain2.sh` from the session, 30 min ended by an absolute WakeSystem timer): 39 → 27 mAh in
  1802 s, **about 24 mA** (≈ 11 h on a full battery), down from 60 mA. The CPU was awake 132 s of the 30 min
  (76 suspends). Caveats: the battery was at 3 % → 2 %, where the gauge is least reliable, and the gauge has 1 mAh
  resolution (22–26 mA). Still about 18 mA above the Wi-Fi-off figure; not yet explained.
  The phone link dropped once, 5 min in (`Connection Timeout`), reconnected within 40 ms, was closed by the phone
  30 s later and reconnected 2 s after that; it then held for the remaining 25 min. Cause of that one drop not known.
- **Removed workaround (2026-12-09):** before the firmware fix, `mooneye-wifi-screen` turned Wi-Fi off 60 s after the watch went on battery (git history, commits `d4e73ae`–`708b7d8`). Each Wi-Fi power change then dropped the phone link for 30–60 s; with the fix it doesn't. `mooneye-wifi-screen` is back to switching the receive filters with the screen.
- PC-side `bluetoothctl connect` links to the watch drop after 10–15 s on their own, with or without Wi-Fi changes, so they can't test this; use the phone.
- **Timers on this watch:** a shell `sleep` only counts time awake, so a grace period written as `sleep 60` never ended while the watch slept. A relative systemd timer (`--on-active` with `WakeSystem=yes`) kept re-firing every ~45 s. An absolute `--on-calendar` time with `WakeSystem=yes` fires once, also while suspended.
- Kernel wakeup and sleep numbers: `/sys/kernel/debug/wakeup_sources` and `/sys/kernel/debug/suspend_stats` (root). Don't read `/sys/power/wakeup_count` in scripts: it blocks while a wakeup event is in progress.

### What wakes the watch with Wi-Fi on (2026-12-09, evening)

Counted with the debug kernel (`kernel-patches/debug/0003`, `/proc/mwl_stats`): about 95 % of the Wi-Fi interrupts
are broadcast action frames from **other** networks, vendor-specific with Apple's OUI (`7f 00 17 f2`, AWDL, from
rotating random addresses), each followed by the chip's sleep handshake (event `0x07`). Data for the watch is a few
frames a minute. Their rate depends on Apple devices nearby: 0 to 2.2 a second within one evening. Each one is a
full suspend/resume of the SoC (autosleep re-suspends at once, so bursts give cycles of ~100 ms awake, ~120 ms asleep).

- **The chip firmware forwards them; its receive filter doesn't cover them.** A raw firmware command path
  (`FWCMD`, debug patch 0002) passes a positive control: power save off by raw `CMD_ID_POWER_SAVE_MODE` took ping
  from ~200 ms to 4.8 ms and back on restore. Through it, `CMD_ID_SET_RX_FILTER` 0 (nothing) changed nothing for
  these frames (58 a minute before and after). So the RX filter is for data frames; management action frames go
  to the host regardless. An earlier note here that dropping broadcast in the filter stopped them was not
  verified (the frames come and go on their own); the controlled retry with `/proc/mwl_drop_bc` (debug 0004) hit
  a quiet period and is inconclusive.
- **Firmware analysis is blocked for now.** `WIFI_RAM_CODE_MT6630` is encrypted (`MTKW` header, high entropy).
  `CMD_ID_DUMP_MEM` gets no answer from this firmware (OID timeout). `CMD_ID_ACCESS_REG` reads chip registers
  (`probes/fwscan.c`, about 1 ms each) but not firmware RAM, and neither the watch's MAC address nor the BSSID is in
  0x60000000–0x60400000 or 0x81000000–0x81080000, so the MAC receive-filter block (where a "drop other BSS" bit
  would be) isn't located. (Found later at 0x60140000, see
  [Other networks' broadcast frames](#other-networks-broadcast-frames-dropped-in-the-chip-2026-12-10).)
- **So the cost of each wake was cut instead** (kernel patches 0002–0004, flashed since 2026-12-09):
  - The battery driver ran its whole update (about 20 ms of PMIC ADC reads) and sent 3 `power_supply` uevents (udev,
    mce, D-Bus) on **every** resume: `battery_meter_resume` set `bat_spm_timeout` unconditionally. Now only after a
    sleep as long as the SPM battery timer, or when 10 s of real time passed; uevents only when a reported value
    changes. Device resume went from 33 to 13 ms.
  - About 55 of the 70 kernel log lines per wake were MediaTek drivers announcing suspend/resume; journald spent
    ~12 ms of CPU per wake on them. They are debug level now (the wake reason line stays); journald is ~5 ms per wake.
  - The Wi-Fi driver held a fixed 50 ms wake lock ("WLAN timeout") for every event it handed to its threads, so
    each wake lasted at least 50 ms. Now each thread's own lock is taken when it is given work and dropped when
    it's idle (the 300 ms hold after data packets stays).

  | Off USB, screen off, phone connected, 10 min | Awake | AWDL frames | Awake per frame |
  |---|---|---|---|
  | nightly kernel + debug counters | 25.8 % | 2.2 /s | 118 ms |
  | + battery and log fixes | 14.5 % | 0.8 /s | 177 ms (cycles 94 → 57 ms, but now waiting for the 50 ms lock) |
  | + Wi-Fi wake lock fix | 11.2 % | 1.2 /s | 90 ms (cycle 54 ms, re-suspends at once) |

  Gauge over the last run: 187 → 183 mAh in 607 s, about 24 mA (1 mAh resolution: 18–30 mA).
- **The eMMC no longer wakes with the SoC** (kernel patches 0005–0006, flashed). At each suspend the MMC core put
  the card to sleep (CMD5) and the host driver turned its VCC off; at each resume the driver turned VCC on,
  busy-waited 10 ms (`mdelay(10)` in `msdc_pm`) and the core woke the card (CMD5, CMD7). Over 305 s off the cradle
  there were 416 suspend cycles and 11 eMMC writes, so almost no wake needs storage.
  - 0005: the MMC core resumes the card on first use (`MMC_CAP_RUNTIME_RESUME`, upstream mechanism) and the
    host turns VCC on (sleeping 10 ms, not spinning) just before the next command. Commands sent outside the block
    layer (MediaTek debug ioctls) wake the card through runtime PM first.
  - 0006: the kernel syncs filesystems before every suspend, and ext4 then asks for a cache flush even with
    nothing to write; that flush would wake the card every time. The block driver now completes a flush without
    touching the card when nothing was written since the last one (card-wide flag, cleared with the host claimed).
  - Result, off the cradle, phone connected, 63 cycles: device suspend 12.0 → 7.5 ms (5.9 ms when the card is
    already asleep), device resume 13.4 → 3.1 ms (wakes without a battery update). The card's runtime-PM
    active time did not move during 179 suspend cycles with no I/O. Data check: 4 MB written, read back from the
    card (page cache dropped): one file after 188 suspend cycles, a second after 27 more; md5 equal both times.
  - The whole cycle went from 60.5 to 56.8 ms only: the battery update (every 10 s) was a bigger share of this
    sample's cycles (fewer AWDL frames), and thaw-to-next-suspend took 22.3 ms vs 18.7 ms. Not looked at yet.
  - Seen with this kernel and not caused by it: the eMMC reports a few CRC errors that the driver retunes and
    retries (at 5 s and 123 s after boot, before any suspend). Not checked whether the nightly kernel shows them too.

### Other networks' broadcast frames dropped in the chip (2026-12-10)

Kernel patch 0007: while suspend mode is on (screen off), the Wi-Fi MAC drops group-addressed frames of other
networks, so the AWDL frames above no longer reach the SoC.

- **The firmware's pattern filter doesn't do it.** `CMD_ID_SET_RAW_PATTERN` (0x22) and `CMD_ID_CONFIG_PATTERN_FUNC`
  (0x23) return status 0 but change nothing, for broadcast or multicast, in any mode. The hardware RX descriptor of
  the frames that got through (debug 0007) shows the pattern filter checked them in blacklist mode with no match.
- **The MAC's RX filter control register is at 0x60140000**, read and written through the firmware
  (`CMD_ID_ACCESS_REG`, debug `FWREAD`/`FWWRITE`). Its bits follow the MT7603 MAC (mt76's `MT_WF_RFCR`): it reads
  0x000cef9b with the screen on and 0x000cefbb with it off (bit 5, drop multicast, follows the packet filter).
  Bit 17, drop group-addressed frames of other BSSs, is clear: the firmware never sets it and has no command for it.
- **0007 sets bit 17 when suspend mode starts and clears it when it ends** (read-modify-write in
  `wlanSetSuspendMode`). The firmware changes its own bits of this register by read-modify-write too: bit 17 stayed
  set across packet-filter changes, scans and a disconnect/reconnect, and scans still found the other networks.
- **Test, on the cradle, screen off, 2 h** (debug kernel; the watch doesn't suspend on the cradle, so this counts
  frames reaching the driver, not wakes): 10-minute phases, bit 17 alternately clear and set, six of each.

  | 10 min each | Foreign group action frames | Wi-Fi interrupts | Unicast IPv4 frames |
  |---|---|---|---|
  | bit 17 clear | 0, 30, 30, 39, 34, 62 | 540, 377, 364, 360, 355, 404 | 57–70 |
  | bit 17 set | 0 in all six | 296–324 | 57–58 |

  The first phase had no AWDL device active nearby. Meanwhile the PC pinged the watch and sent it a broadcast ARP
  every 10 s: 693 of 693 pings answered; 6 broadcast ARPs lost, 4 in "set" phases and 2 in "clear" ones (about one
  in a hundred, as before this change).
- **Off the cradle (2026-12-10, afternoon)**, same debug kernel, screen off, no Bluetooth link, watch lying still:
  `probes/offcradle-ab.sh` (with `rfcr-ab.sh`, `awake.sh`, `bsleep` and `currlog` in /tmp on the watch), 10-minute phases (bit clear / set, four of each), wall time slept with
  `probes/bsleep`, current from `probes/currlog` every 15 s, figures from `probes/ab.py`:

  | 40 min each | Awake | Suspends/min | Wi-Fi interrupts/min | AWDL frames/min | Mean current (all samples) |
  |---|---|---|---|---|---|
  | bit 17 clear (kernel #17 as flashed) | 17.4 % | 51 | 113 | 60 | −28.5 ± 0.8 mA |
  | bit 17 set (patch 0007) | 1.3 % | 4.0 | 0.3 | 0 | −13.8 ± 0.5 mA |

  Each phase on its own agreed (clear: −26.3 to −30.4 mA, set: −13.5 to −14.0 mA). The 4 suspends a minute left
  with the bit set are currlog's own wakes. With the bit set the watch draws about what it draws asleep (quiet
  samples −12.9 mA): the wakes are gone. On a 278 mAh battery that is about 20 h of screen-off standby instead of
  about 10 h, with Apple devices nearby.
- Known gap in `mooneye-wifi-screen`: if Wi-Fi restarts while the screen is off, suspend mode (and so bit 17)
  isn't applied again until the screen next turns off.

### What the sleeping watch draws with Wi-Fi on (2026-12-10, night)

Measured with `probes/currlog.c`: an alarm timer (`CLOCK_BOOTTIME_ALARM`) wakes the watch every 15 s and it reads
the gauge's `current_now`, a 1 s average, so each sample covers the second before the wake. With frequent wakes,
alarmtimer often holds the system awake 2 s just before currlog's own alarm (it refuses a suspend less than 2 s
before a pending alarm); currlog marks those samples "hold". `probes/quiet.py` keeps only the samples where the
watch slept through the whole interval except for currlog's own wake: one suspend, no hold, < 0.5 s awake. Those
show the current of the sleeping watch alone. Off the cradle, screen off, no Bluetooth link:

| Quiet samples, ~12 min per phase | Mean | n |
|---|---|---|
| Wi-Fi associated, FAST power save (four runs) | −13.6 to −13.8 mA | 24–39 each |
| Wi-Fi associated, MAX power save | −13.5 mA | 8 |
| Wi-Fi off (`connmanctl disable wifi`) | −5.0 mA | 44 |
| Wi-Fi on but not associated (`connmanctl disconnect`) | −5.0 mA | 22 |
| Wi-Fi associated, Bluetooth powered off | −15.5 mA (W/ Bluetooth on: −15.5) | 26 / 27 |

- The gauge never reads below −5.0 mA here: every sample with Wi-Fi off or not associated is exactly −5.0, so that
  is the gauge's floor; the true figure may be lower.
- **About 8.5 mA is the chip staying associated**, with the SoC fully asleep. Wi-Fi powered but not associated
  costs nothing measurable. connman reconnected on its own after 8 minutes, and the current went straight back
  up. Bluetooth (powered, no link) makes no difference, and neither does FAST vs MAX power save.
- It is not the SoC: `WMT.cfg` sets no co-clock, so the MT6630 runs on its own crystal and its beacon wakes don't
  involve the SoC's clock.
- It is not broadcasts: the PC's wired port on the same router saw 45 multicast/broadcast packets in 60 s.
- The access point's DTIM period is 2 (read from the driver's BSS record through the `SET_SW_CTRL` debug
  register: write `0x9f000000` = `0x00070000`; index 0 only — other indexes crashed the watch with a NULL
  pointer), basic rates 1–11 Mbps. The driver tells the firmware the DTIM period after the first beacon
  (`nicPmIndicateBssConnected`), and it has the right value.
- The firmware's power-save counters (`SET_SW_CTRL 0x10020001 1`) come back as garbage on this firmware, and the
  driver has no DTIM-skip or listen-interval command (`SWCTRL_PS_DTIM_SKIP` is an empty case). What the chip
  does between beacons is inside the encrypted firmware.
- Some quiet samples read −50 mA: the chip stayed awake a whole second without waking the SoC.
- **A longer DTIM period cuts it** (debug 0008: `DTIM <n>` re-sends `CMD_ID_INDICATE_PM_BSS_CONNECTED` with DTIM
  period n instead of the AP's 2; the firmware honours it). Off the cradle, same session as the drop-other-BSS
  test, bit 17 set, 10-minute phases:

  | | Mean current (all samples) | Unicast to the watch, on the cradle (100 pings 0.37 s apart) |
  |---|---|---|
  | AP's DTIM (2), 2 × 10 min | −12.5 ± 0.2 mA | median 1.5 ms, p90 8 ms, max 1.0 s |
  | DTIM 4, 2 × 10 min | −9.1 ± 0.4 mA | median 1.7 ms, p90 0.65 s, max 2.9 s |
  | DTIM 10, 1 × 10 min | −7.6 ± 1.0 mA | median 1.6 ms, p90 2.5 s, max 5.9 s |

  (A second DTIM 10 phase read −7.1 mA but had my own SSH polling in it, 37 Wi-Fi interrupts a minute, so it's
  left out.) All pings were answered. The cost: with the screen off the chip skips DTIM beacons, so it misses
  broadcast and multicast the AP sends after the ones it skips (broadcast ARP for the watch, for one), and frames
  for the watch wait longer at the AP.
- **Longer than 10 beacons is far worse** (`probes/dtim2-ab.sh`, debug build #32 on 0001–0010, RAM-booted, off
  the cradle, screen off, phone connected, 2026-12-10 22:21–23:22; 8-minute phases, two rounds of 10, 20, 30
  beacons, then Wi-Fi off). Quiet samples (no awake time in the second):

  | Chip wakes every | Round 1 | Round 2 |
  |---|---|---|
  | 10 beacons (0008's value) | −8.16 ± 0.23 mA | −8.62 ± 0.22 mA |
  | 20 beacons | −54.88 ± 0.73 mA | −55.11 ± 0.33 mA |
  | 30 beacons | −54.18 ± 0.13 mA | −56.70 ± 0.78 mA |
  | Wi-Fi off | −7.0 mA in every sample until the watch went on the charger, 2 minutes before the end | |

  At 20 and 30 the SoC still slept as usual (1 % awake in the phases without traffic, no Wi-Fi interrupts), so
  the 55 mA is the chip itself. It read 53–57 mA from the second sample of each phase (15 s in) to the last;
  going back to 10 brought it to 7–9 mA by the second sample. Why the firmware stays at receive current is inside its
  encrypted code; the kernel log from those phases had already rotated out. So 10 beacons stays, and Wi-Fi's
  association now costs about 1.4 mA over Wi-Fi off with the phone connected.
- **Kernel patch 0008 does this while the screen is off** (flashed 2026-12-10, build #28): in suspend mode the
  driver gives the firmware a DTIM period of about 10 beacons (the multiple of the AP's DTIM nearest to 10 from
  below, here 10) and the AP's own when suspend mode ends; a connection made while the screen is off gets it too,
  because the period is picked where the power-save setup is built. Checked on #28 on the cradle, `SETSUSPENDMODE`
  driven by hand, 100 pings 0.37 s apart: suspend mode off p90 145 ms, max 1.5 s; on, four runs: p90 0.5–8.7 s,
  max 1.4–12 s (one ping of 400 lost). It varies a lot from run to run. mce's screen on/off switched it both ways
  through `mooneye-wifi-screen`.
- **Build #28 as flashed, off the cradle, screen off, 30 min** (`probes/k28.sh`, 2026-12-10 evening): **−7.56 ±
  0.35 mA** over all 120 samples, −7.14 ± 0.20 mA over the 63 quiet ones; 4.2 suspends a minute (currlog's own).
  About 36 h of screen-off standby on a 278 mAh battery, against about 10 h with build #17 when Apple devices are
  around. Every minute currlog's alarm met another alarm and alarmtimer held the watch awake 2 s (31 "hold"
  samples, awake 4.6 % of the time), so without currlog the draw is a bit lower.
- **With the phone connected over Bluetooth** (Pixel 7a, Gadgetbridge; same kernel, 30 min, 2026-12-10 evening):
  −12.2 ± 1.2 mA over all samples (−11.6 without the first minute, when the screen was still on), −9.4 ± 0.16 mA
  over the 88 quiet ones, against −7.1 without a link; awake 6.0 %, 3.8 suspends a minute (currlog's own: the link
  itself doesn't wake the SoC). So the link costs about 2.3 mA while everything sleeps, plus a few samples of
  −57 to −113 mA (the watch awake for something from the phone). About 23 h of screen-off standby with the phone
  connected.
- **The Bluetooth link now uses slave latency** (kernel patch 0009, build #30). As the peripheral, the watch asked
  the phone for 50–70 ms with latency 0 (Linux 4.4 sent the link's actual latency, not a configured one: the
  connection events overwrite the fields the request was built from), and the Pixel settled on 60 ms, latency 0,
  a second after connecting. The controller refuses to update a link it doesn't lead (`LE Connection Update` from
  the peripheral: Command Disallowed; no LL parameter request in its LE features), so the L2CAP request is the
  only way. 0009 builds the request from the device's configured values (latency 4, supervision timeout 5 s;
  debugfs `conn_latency`, `supervision_timeout`), also sends it when the latency is below the configured one, and
  checks the link again 10 s after it came up. Captured on a reconnect from Gadgetbridge: the phone moved
  through 20, 30 (latency 5), 15 and 60 ms (latency 4), then back to 30 ms (latency 5); the 10 s request brought
  it to **60 ms, latency 4, 5 s** and it stayed there. The radio listens every ~300 ms when the link is idle;
  phone-to-watch data waits at most that long (a test notification showed at once). 30 min off the cradle,
  phone connected (`probes/k30bt.sh`): −10.5 ± 0.8 mA over all samples, −8.5 ± 0.14 mA quiet, against −12.2 and
  −9.4 with build #28; the link held throughout. The #30 run had 32 alarmtimer holds (currlog's alarm meeting the
  minute tick) against 2, so its all-samples figure is if anything high. About 27 h of screen-off standby with
  the phone connected. Flashed 2026-12-10 evening.
- **Reconnecting after a reboot (kernel patch 0010, build #31).** After a watch reboot Gadgetbridge took minutes to
  come back (once not at all before it was reconnected by hand), and Android once showed "can't connect, put it
  into pairing mode". Two causes, one on each side:
  - Gadgetbridge's default reconnect retries a 5 s direct connection from an Android alarm whose delay doubles up
    to 64 s (`AutoConnectIntervalReceiver`; `setAndAllowWhileIdle`). Bluetooth off for 60 s and on again
    (`probes/advtest.sh`): reconnected after 220, 84, 84, 92 s with the watch advertising every 1.28 s (the Linux
    4.4 default), 83, 83, 83 s every 100 ms; the interval makes no difference. Its "reconnect by BLE scan" setting
    (Settings, off by default, `prefs_general_key_auto_reconnect_scan`) keeps a low-power scan for the watch's
    address running and connects on the first advertisement. It is read only when Gadgetbridge's service starts
    (quit and reopen the app), and it applies to a device that drops its link, not to one already "Not connected"
    when the app starts (connect that one once by hand).
    With the phone's Bluetooth off, nothing reconnects (2026-12-11: watch advertising, no attempt from the phone in
    a 60 s HCI trace). Gadgetbridge's setting "reconnect … to devices when Bluetooth is turned on" connects it again
    when Bluetooth comes back on: 2026-12-11, the link was up within a minute, and again after turning Bluetooth off
    and on.
  - With scanning on, the phone connected 13 ms after the watch started advertising (first trial), then waited 30 s
    (HCI trace: 5, 36, 36, 0, 38, 38, 37, 2 s). The kernel registered SMP (LE pairing and encryption) only when
    the whole power-on HCI request had completed, after the advertising it enables. On a link that comes up in
    between there is no SMP: the phone's resolvable address is not resolved to the bonded one, its LTK request
    got a negative reply and its pairing request no answer, and it dropped the link after the 30 s SMP timeout
    ("Remote User Terminated"), then reconnected. That is also what Android reports as a lost bond. Patch 0010
    registers SMP before the request. Build #31, 4 trials: reconnected within the 1 s poll each time, LTK
    found, link encrypted 0.1 s after connecting; after a real reboot the phone was connected 21 s into boot.
- **That alarm is the always-on display's minute tick.** At screen timeout mce sends `lpm_ui_mode_ind "enabled"`
  and `display_status_ind "off"`; `asteroid-launcher` (ambient mode) then keeps a `CLOCK_REALTIME_ALARM` timerfd
  that it re-arms for the next minute (seen in `/proc/527/fdinfo`, the only alarm-clock timer besides dsme's
  one-shot; the binary's own message: `ambient: timerfd_create(CLOCK_REALTIME_ALARM)`). Each tick, the launcher
  redraws the face and the display path powers up for ~140 ms (`disp_path_power_on` … `power_off`) to send the
  frame; the panel holds it while the SoC's display side is off. A 5-minute wake trace with nothing else running
  (`probes/trace-wakes.sh`): 6 wakes, median 285 ms awake each (RTC alarm, then the whole thaw/resume). From the
  A/B above (about 90 mA more for each 100 % of time awake) that is roughly 0.4 mA of the 7.6. It is the
  always-on clock itself (the dimmed face is visible on the watch while the display reads "off"), so it stays. Wi-Fi
  off reads −5 to −6 mA on this gauge (its floor), so Wi-Fi now costs about 2 mA.
- **The always-on panel itself costs about 3 mA** (`probes/aod-ab.sh`, build #31, off the cradle, screen off,
  Wi-Fi on, phone connected, 2026-12-11 00:11–01:05; 8-minute phases, two rounds). Quiet samples:

  | | Round 1 | Round 2 | Pooled |
  |---|---|---|---|
  | Always-on face, panel brightness 70 | −9.08 ± 0.30 mA | −8.83 ± 0.28 mA | −8.96 ± 0.20 mA |
  | Always-on face, panel brightness 20 | −9.12 ± 0.50 mA | −8.15 ± 0.26 mA | −8.62 ± 0.28 mA |
  | Display off (mce low-power mode disabled) | −6.54 ± 0.43 mA | −5.29 ± 0.60 mA | −5.98 ± 0.37 mA |

  The panel is a Raydium RM67160 AMOLED in DSI command mode (`lcm=1-rm67160_dsi_cmd`). In always-on mode
  (`MTKFB_SET_DISPLAY_POWER_MODE` 3) the display driver already puts it in its idle mode (`0x39`; "LCM enter idle
  mode" in dmesg) and powers the SoC's display path down between the minute updates. The face keeps whatever
  brightness (`0x51`) the screen had when it blanked: 70 after the screen timeout, the full screen level after a
  power-key blank (the driver drops brightness writes while the face is up: "set backlight level but FB has been
  suspended"). Brightness 20 against 70 made no difference beyond the noise, so the cost is not the lit pixels but
  the panel running. The display framework has a hook to lower the panel's refresh rate while the face is up
  (`DISP_PanelChangeFps`, `LCM_DRIVER.change_fps`), but neither our RM67160 driver nor the stock Wear OS kernel's
  implements it (the stock driver struct, read from the stock boot image, has `change_fps` = NULL and otherwise the
  same hooks), so stock's always-on draw was no lower. The RM67160 sets its frame rate with manufacturer-page
  registers that no public document describes (the RM67162/RM67160 datasheet documents only the standard command
  set: "The frame frequency is changeable by command settings"), so there is nothing documented left to change.
- **With the screen on the watch draws 58–83 mA** (`probes/screenon-ab.sh`, build #31, off the cradle, Wi-Fi on,
  phone connected, 2026-12-11 02:15–02:40, watch face on screen, kept on with mce's never-blank; its stay-on blank
  inhibit does not hold, the lock screen blanked after about 11 s). All samples, 3-minute phases:

  | Panel brightness | Round 1 | Round 2 |
  |---|---|---|
  | 70 | −61.3 ± 1.7 mA | −72.7 ± 2.0 mA |
  | 150 | −58.3 ± 0.4 mA | −75.3 ± 1.4 mA |
  | 255 | −61.8 ± 0.9 mA | −82.8 ± 4.6 mA |

  Brightness is a small part (at most about 10 mA from 70 to 255). With the screen on, one CPU core online,
  `asteroid-launcher` used about 10 % of it and the GPU and display rendered about 11 frames a second with a
  static watch face (Mali PP and `mtk_disp` interrupts). Qt's scene-graph logging (`QSG_RENDERER_DEBUG=change`,
  `QSG_RENDER_TIMING=1` in a temporary `/var/lib/environment/compositor/` file) showed one dirty node per frame,
  a 516-vertex geometry a little larger than the screen, every 82–99 ms. It is the default wallpaper,
  `wallpapers/full/000-flatmesh.qml`: qml-asteroid's `FlatMesh`, whose 90 ms timer moves the mesh and redraws the
  whole screen while it is visible (`flatmesh.cpp`, `m_timer.setInterval(90)`; animated by default, no setting
  to stop it). The same mesh ships as a still picture, `000-flatmesh.jpg`.
- **The animated wallpaper costs about 27 mA with the screen on** (`probes/wallpaper-ab.sh`, same conditions,
  brightness 114 as set by mce, 2026-12-11 02:58–03:11): animated mesh −69.9 / −68.2 mA, still picture of the
  same mesh −42.2 / −41.8 mA (all samples, two rounds of 3 minutes). GPU frames: about 11.5 a second with the
  mesh (2085 and 2072 Mali PP interrupts per phase), about 10 a minute with the picture (29 per phase).
- **The still picture is now the default wallpaper** (2026-12-11, chosen by the owner): a dconf system default,
  `overlay/etc/dconf/db/mooneye.d/00-wallpaper` (`/desktop/asteroid/background-filename` =
  `000-flatmesh.jpg`), read through `overlay/etc/dconf/profile/user` (`user-db:user`, `system-db:mooneye`);
  `tools/build-rootfs.sh` compiles it into `/etc/dconf/db/mooneye`. A wallpaper picked in Settings goes to the
  user database and still wins. Installed on the watch by hand and checked after a launcher restart: `dconf read`
  gives the picture, and with the screen on the GPU renders 0 frames a second (11 before).
- **The mesh behind apps is still too** (2026-12-11, chosen by the owner). Apps get the same `FlatMesh` from
  `Application.qml`, which is compiled into `libasteroidcontrolsplugin.so`, so there is no file or setting to
  change. `overlay/usr/sbin/asteroid-flatmesh-still` (unit `asteroid-flatmesh-still.service`) patches the
  argument of the constructor's `setAnimated(true)` call at 0x76b34 (`mov r1, #1` → `mov r1, #0`; plugin md5
  efc8ab5d… → 12473494…) in a tmpfs copy and bind-mounts it. `m_animated` starts false, so the timer never
  starts; the mesh is drawn once and still takes the app's colours, and QML that sets `animated: true` still
  animates. Checked on the watch: the calculator, opened in a fresh booster that maps the patched file (tmpfs
  device and inode), with the screen on: 0 GPU frames a second in three 5-second windows. A comparison with the
  stock plugin in an app was not made (the plugin could not be unmounted while the launcher and booster had it
  mapped); that apps animated before comes from the source and the wallpaper measurement above.
  After a reboot (2026-12-11): both boot fixes active, the launcher and a newly opened calculator map the
  patched plugin, 0 GPU frames a second on the watch face and with the app open. Gadgetbridge did not reconnect
  by itself after this reboot either; the owner reconnected it by hand.
- **Deep idle never ran; with it, the screen-on draw drops by a third** (kernel patch 0011, build #33,
  2026-12-11). MediaTek's deep idle (`mt_idle.c`: the CPU powers down and the bus clocks stop between interrupts)
  is allowed only when no clock in its condition mask is on. `/sys/power/dpidle_state` showed it blocked by
  clocks at every try (`dpidle_cnt` 0, `dpidle_block_mask[CG_CTRL1]` = 0x00000c00: `UART0_SW_CG` and
  `UART1_SW_CG`), with the screen on and off, although no serial port was open (`/proc/tty/driver`, no console
  on `ttyMT`). The preloader leaves both UART clocks on, and clkmgr counts each clock it finds on at init as one
  user (`mt_clkmgr.c`: `cnt = 1`); the UART driver's own power up/down went on top of it (1 → 2 → 1), so the
  clocks never went off (`/proc/clkmgr/clk_test`: both `1, ON`). Patch 0011 gives that count back at probe for
  a port that is not the console, and suspend no longer reads the registers of a closed port. RAM-booted: both
  clocks off, the block mask clear on the cradle except the USB clock, and off the cradle `dpidle_cnt` rising.
  `probes/dpidle-ab.sh` (off the cradle, Wi-Fi on, phone connected, 2026-12-11 15:52–16:17; deep idle switched
  at runtime with `echo dpidle 1|0 > /sys/power/dpidle_state`, same kernel; 3-minute phases, two rounds, all
  samples):

  | | Deep idle on | Deep idle off |
  |---|---|---|
  | Screen on (still wallpaper, mce never-blank) | −26.0 / −25.5 mA | −38.0 / −38.7 mA |
  | Always-on face (quiet samples) | −6.73 ± 0.49 mA | −6.75 ± 0.30 mA |

  With the screen on, about 4000 deep idle entries a minute and 12.6 mA less. On the always-on face no difference:
  the watch is suspended about 94 % of the time, and in its short wakes deep idle entered about 7 times a
  minute. It was blocked there by the GPU clock (`MFG_MM_SW_CG`, Mali's `MFG_PDN_BG3D` with one user) and
  `DISP_BLS_SW_CG` (one user while the rest of the display path is off). At about 12 mA for awake time and 5.5 %
  awake, removing both could save at most about 0.6 mA, under what this gauge resolves; not pursued.


The other part of the drain is the wakes. Over 885 s with Apple AWDL frames at about one a second, the mean of
all samples was −31.6 mA, against −12 mA for the 2 quiet ones (awake 21 % of the time, currlog's holds included).

### Standby with Wi-Fi, GPS and the always-on face off (2026-12-11, night)

Target set on 2026-12-11: a week per charge (278 mAh, about 1.65 mA on average). Wi-Fi off by default, GPS off (the
phone does location), screen off with tilt-to-wake instead of the always-on face; the phone link over Bluetooth stays.

- **The gauge now resolves small currents** (`probes/gauge-dm.c`). The bq27421 reports any current under its
  Deadband (data memory subclass 107, offset 1: 5 mA) as 0, and below Sleep Current (subclass 82, offset 31: 10 mA)
  it sleeps and measures only every 20 s (OpConfig [SLEEP], subclass 64 offset 0: `0x25F8`; TRM SLUUAC5C 2.4.5 and
  6.4.4.3.1). Every standby reading before was in that regime. gauge-dm (needs `CONFIG_I2C_CHARDEV`, so a kernel
  with it booted from RAM; MediaTek's `i2c_msg` has two extra fields that plain `read`/`write` on i2c-dev leave
  uninitialised, and the controller moves 8 bytes per message, so the tool uses `I2C_RDWR` in 8-byte pieces) wrote
  OpConfig `0x25D8` (gauge sleep off) and Deadband 1 mA, read back with valid checksums, and left CONFIG UPDATE with
  `EXIT_CFGUPDATE` (no OCV measurement, StateOfCharge not resimulated: 271 → 270 mAh). These live in the gauge's RAM:
  kept across watch reboots, reset when the battery is disconnected. Defaults to write back: `64:0:2:0x25F8`,
  `107:1:1:5`. Restored on 2026-12-16 22:37 with a kernel carrying `CONFIG_I2C_CHARDEV=y` booted from RAM
  (`images/build/boot-i2c.img`, build #43, not flashed; `boot` stays at the flashed #42): before, subclass 64 block 0
  was `25 d8`, subclass 107 offset 1 was `01`; wrote `64:0:2:0x25F8` and `107:1:1:5` with readback and valid checksums,
  exited config update and sealed. Rebooted back to #42 afterwards; sensorlogd active and the charger full. To measure
  low currents again, write `64:0:2:0x25D8` and `107:1:1:1` on this RAM kernel (`probes/gauge-dm` built at
  `images/build/gauge-dm`).
- **Nothing wakes the watch while the phone is quiet.** Wi-Fi off, always-on face off, phone connected: one
  suspend of 1797 s (22:05:33 → 22:35:30, mce `time skip`), ended by the cradle.
- **Asleep, it draws 4.5 mA** (`/tmp/floor.sh` in the session: off the cradle, lying still, currlog every 30 s for
  20 min): quiet samples −4.52 ± 0.12 mA (n = 25, sd 0.59). That alone is about 62 h on a full charge, so a week
  needs the sleeping draw itself to fall by about two thirds: it is hardware left powered in suspend, not wakes.
- **Each phone notification keeps it awake 1–2 minutes.** In the same 20 min, two notifications from Gadgetbridge
  (asteroid-launcher `notification begin`, screen on 6 s) were followed by 109 s and 52 s awake: 16 % of the run
  awake, all samples −8.95 mA.
- **The touch controller's double-tap wake costs about 0.3 mA** (`probes/touch-ab.sh`, 2026-12-12 night, one round
  of each: the second never ran). With `double_click_wake_enable` = 1 (the driver's default; mce's double-tap
  setting does not reach it) the maXTouch is left scanning every 48 ms when the screen goes off (T7 partial deep
  sleep in `mxt_stop`); with 0 it goes to full deep sleep. Quiet samples: on −4.30 ± 0.15 mA (n = 10), off
  −4.00 mA (n = 12, all 4). Not the bulk of the 4.5 mA. Kept on (2026-12-13): double-tap is a wanted way to wake.
- **Tilt-to-wake costs about 0.2 mA asleep** (`probes/tilt-ab.sh`, 2026-12-12 evening, on the cradle under
  fake_unplug, S10+ connected, two rounds). With mce's wrist-gesture detection on, the sensor hub keeps watching
  the accelerometer for the gesture. Quiet samples (all 56; about 2.5 s awake per 7-minute phase in both): on
  −4.07 ± 0.07 and −4.07 ± 0.07 mA, off −3.79 ± 0.11 and −3.93 ± 0.07 mA (n = 14 each). The gauge reads whole mA
  and almost every sample is 4, so this is the size of the effect, not a precise figure.
- **The Bluetooth link costs about 2 mA asleep, half the floor** (`probes/bt-ab.sh`, 2026-12-12 evening, on the
  cradle under fake_unplug). Round 1, quiet samples (n = 14 each): connected to the S10+ −4.00 mA (every sample
  4), phone blocked so the watch only advertises −2.00 mA (every sample 2), Bluetooth powered off −2.14 ± 0.10 mA.
  Advertising costs nothing measurable; the connected link (interval 67.5 ms, slave latency 4 from patch 0009, so
  the radio listens about every 340 ms) costs 2 mA. Round 2 off and advertising agreed (−2.07, −2.0 apart from two
  wakes); its connected phase is void, see the next point. Phase "adv" used `bluetoothctl block`: don't.
- **`bluetoothctl block` made the phone delete the bond** (same run, phone log). At 20:46:47, during the first
  advertising phase, the S10+ connected to the blocked watch, the watch refused encryption with "key missing"
  (status 0x06), and Android removed the bond (`btm_sec_encrypt_change: remove device, status=0x06`,
  `BOND_BONDED => BOND_NONE`). Every link after that started a new pairing that nobody confirmed and dropped after
  30 s (21:02:17, 21:02:50, 21:06:29, 21:07:24, 21:29:06, 21:29:40, 21:32:56; `fail_reason=99`). These drops were
  first taken for a reconnect-while-asleep problem; they are the lost bond. So only round 1's connected phase (before
  20:46) is valid, and the S10+ has to be paired again. For a "no link" phase use `bluetoothctl power off`, which
  kept the bond when tried by hand (20:31). `probes/blelat-ab.sh` (slave latency 4 vs 24) ran without a working
  link and measured nothing.
- **Pairing must be authenticated, and `probes/pair-s10.sh` redoes it alone** (2026-12-12, 23:08). asteroid-btsyncd's
  characteristics are `encrypt-authenticated-*`. A bond made with a NoInputNoOutput agent (Just Works, 22:56) is
  bonded on both sides but unauthenticated: Gadgetbridge got `GATT_INSUFFICIENT_AUTHENTICATION` on 00007005-… at
  every connect and stayed on "Connexion en cours". With a DisplayYesNo agent on the watch the phone asks for the
  6-digit code the watch shows, within 30 s. The script disconnects Gadgetbridge (its menu, not Android's), starts
  that agent, removes the old bond on the watch, reconnects Gadgetbridge, reads the code from the agent's output,
  types it on the phone and presses Associer, then stops the agent. Result: `Authenticated=1` in the watch's key
  file, Gadgetbridge "Connecté".
- **Slave latency does not change the link's cost** (`probes/blelat-ab.sh`, 2026-12-13 06:44–08:08, on the cradle
  under fake_unplug, S10+ connected, two rounds, relinks by `bluetoothctl disconnect` and Gadgetbridge's reconnect).
  The phone accepted each request (its log: interval 54 = 67.5 ms, latency 4 or 24, timeout 5 s; after
  Gadgetbridge's setup burst at interval 39/latency 0 the watch's request comes back within 10 s). Quiet samples
  (n = 14 each): latency 4 −4.00 and −4.15 mA (round 2: 13 samples, the 14th caught the screen on, see the gauge
  status point), latency 24 −4.07 and −4.00 mA. Listening every 340 ms or every 1.7 s costs the same within 0.1 mA,
  so the 2 mA of a connected link is not the radio events; something stays on while a link exists.
- **The chip's Wi-Fi function costs nothing with Wi-Fi off** (`probes/wifi-func-ab.sh`, 2026-12-13 19:16–19:46,
  on the cradle under fake_unplug, S10+ connected). With Wi-Fi off in connman, `wlan0` is only down: the WMT
  status keeps the Wi-Fi function on (`w:2`) and power save was never set (`mooneye-wifi-on`: "wlan0 not up").
  Quiet samples (n = 8 each): link up with the Wi-Fi function off (`echo 0 > /dev/wmtWifi`, `w:0`) −4.25 mA (7
  samples 4, one 6), then Bluetooth powered off too −2.00 mA (all 2). The base phase is void: mce had missed the
  fake unplug (see "After an unplug at 100%"), so nightstand kept the dim face (−7, −6) until a lift at 19:20,
  then −4 ×5. The chip's Bluetooth function stays on through `bluetoothctl power off` (`b:2` in every WMT status
  line), so the link's 2 mA is the chip's connected state, not Bluetooth or Wi-Fi being powered.
- **The link's cost follows the connection interval, and the watch now keeps 400–500 ms** (kernel patch 0015, build
  #42). The chip listens at every connection event whatever the slave latency, which is why latency 4 and 24 cost the
  same above; "something stays on while a link exists" was wrong. `probes/interval-ab.sh` with build #41 (2026-12-13
  21:02–21:40, on the cradle under fake_unplug, S10+ connected, 10 samples per phase, the interval checked in the
  phone's log): 40–56/latency 4 (the phone picks 67.5 ms) −4.00 mA (all 4), 320–400/ latency 0 (the phone picks 498.75
  ms) −2.50 and −2.40 mA. So the link costs about 0.4–0.5 mA instead of 2. The second 67.5 ms phase is void: at
  21:22:52 the controller reported `hci0 hardware error 0x23`, Bluetooth reset and the link was down until 21:26
  (−12.4 mA, 99 suspends against about 10 in the other phases). Seen once, with no parameter request in the 2 minutes
  before it; not known whether it is new. Android sets its own values after every connect: 7.5 ms during service
  discovery, then 48.75 ms latency 0 about 15 s in. Patch 0009 rechecked once, 10 s after link-up, which at 500 ms
  came before Android's 48.75 ms, so the link stayed there. 0015 adds an `hci_cb` callback for LE Connection Update
  Complete: when the central sets values outside the device's, L2CAP asks again 10 s later (doubling per request on
  the link, up to 320 s; a refused request is retried with the same delay). Build #41 ran that delay on a workqueue
  timer, which waits for the next wakeup: one link stayed at 48.75 ms for about a minute, until the probe woke the
  watch. #42 runs it on an `ALARM_BOOTTIME` alarm, which wakes the watch, with a 2 s wakeup source (`l2cap_le_param`).
  `probes/reask-asleep.sh` (#42, 21:47–22:03: drop the link, sleep 5 min on one alarm, three rounds): in both rounds
  where the phone reconnected within the 5 min, the phone set 48.75 ms about 15 s after connecting and 11 s later the
  link was at 498.75 ms, with the watch asleep (`l2cap_le_param` active once per round). The phone took 2.5 min to
  reconnect after each `bluetoothctl disconnect`, and longer than the 5 min in round 3. A notification from
  Gadgetbridge (156-byte write over a 20-byte MTU) vibrated the watch well under a second after Gadgetbridge sent it.
- **Longer connection intervals break the Gadgetbridge link** (`probes/interval-long-ab.sh`, 2026-12-16 21:21–21:55,
  build #42, on the cradle under fake_unplug, sensorlogd stopped). Asking for 640-800 (phone picked 798 = 0.9975 s):
  the link came up at 21:38:28 and Android disconnected it at 21:39:21 (`gatt_rsp_timeout`, failed characteristic
  `00005001`), then did not reconnect within 6 min. Asking for 1520-1900 (phone picked 1899 = 2.374 s): links came up
  and dropped repeatedly about every 30 s (`bluetoothctl info` showed not connected at both phase ends; the 5 s
  supervision timeout is barely above 2 × 2.374 s). At 320-400 (498.75 ms) the link held for the whole phase and
  restored in 67–94 s after a drop. So the 400–500 ms default stays; the cost at 0.9975 s or 2.374 s could not be
  measured with a held link. Link and kernel parameters were restored to 320-400 / latency 0.
- **The heart-rate sensor's rails are not the floor, and must stay on** (`probes/hr-rail-ab.sh`, 2026-12-14
  10:00–10:26, build #42, on the cradle under fake_unplug, S10+ connected). The sensor hub driver turns on VCN33 (3.3
  V, through its BT enable bit, "hrsensorcore") and VGP3 (1.8 V, "hrsensorio") in `CWMCU_probe` and never turns them
  off. With the screen off, the PMIC rails on are VPROC, VSYS, VA, VCN33, VEMC_3V3, VGP3, VIO18, VIO28, VM, VRTC,
  VTCXO and VUSB (`/sys/devices/platform/mt-pmic/*_STATUS`). Phases of 10 samples: both on −2 to −5 mA (settling to
  −2/−3), both off (0x416 0x90 → 0x10, 0x50E 0x8000 → 0) −5.1 and −5.2 mA, and on again after the first off −12.0 mA
  in every sample. Off costs more than on (likely current through the sensor's signal lines into the unpowered chip),
  and after a power cycle the chip draws about 10 mA until the hub configures it: `probes/hr-reinit.sh` read −14 mA
  ×6, then activated heart-rate touch (one event, 2.0 = off skin) and heart rate (no events off skin) through the HAL,
  and read −3/−2 mA ×6. These two PMIC writes are the only ones made so far; all registers were back to their boot
  values at the end. Also seen overnight (journal, kernel `PM: suspend` UTC stamps; journald stamps kernel lines when
  it reads them after a wake, so its own times run late): each phone notification was followed by 11.5–17 s awake
  (screen 6 s, then mce's 5 s keepalive), and from 01:38 to 09:38 the watch was awake 147 s in 51 wakes (0.5 %; 28
  Bluetooth, 21 RTC). On the cradle the MTK charger driver keeps the watch awake while it tops up (00:39–01:37).
- **sensorlogd's heart-rate sampling costs 6.8 mA, and off the wrist it never stops** (`probes/sensorlogd-ab.sh`,
  2026-12-14 13:06–13:40, build #42, on the cradle under fake_unplug, S10+ connected). asteroid-sensorlogd
  0.91+git0+bdc9f0bb0f from the nightly feed (installed with opkg; asteroid-health is not in the feed). Started, it
  turns on the heart-rate sensor and the step counter (`/sys/devices/virtual/cywee_sensorhub/sensor_hub/enable`: bits
  4 and 15 next to wrist tilt's 27), and both stay on with the screen off. Phases of 8 samples, two rounds: off
  −3.14 (still settling after the unplug) and −2.25 mA, heart rate + steps −9.00 and −9.00 mA, steps only (its
  `heartrateSensor/enabled=false`) −2.38 and −2.12 mA. The step counter costs nothing measurable; the heart-rate
  sensor costs about 6.8 mA while on, and the watch was awake the same 0.5 % in every phase (no wakeups from it).
  sensorlogd stops the heart-rate sensor only after a reading of medium or high accuracy; off the skin the sensor
  sends no events at all (sensorfwd's last reading stays at timestamp 0), so it stays on until the daemon stops. It
  takes no wake lock and times its samples with QTimer, which does not run while the watch sleeps: worn, the sensor
  can also be left on across a suspend until the next wakeup. About 10 s after sensorlogd starts, sensorfwd drops
  one session each for heart rate and steps ("Socket connection for session N hasn't been estabilished"); harmless:
  with sensorfwd at `--log-level=debug` the dropped sessions are the ones each sensorfw plugin's `Init()` requests
  inside the client's `loadPlugin` D-Bus call, which sensorfwd then counts as the client's and waits for a socket
  that never comes; the client's own sessions connect, start the sensors and run until it exits. Whether readings
  reach sensorlogd when worn is not checked yet. sensorlogd is masked for the user session (`systemctl --user mask
  asteroid-sensorlogd`), because the package starts it with the session.
- **sensorlogd can wake the watch for its recordings, and give up on heart rate** (2026-12-14). Built from source by
  `tools/build-sensorlogd.sh` (at the feed's commit: the same 117 imported symbols and libraries as the feed's
  binary, and it runs the same). nemo-keepalive's `BackgroundActivity` (libkeepalive → dsme's iphb, as
  asteroid-launcher's low-battery reminder uses it) wakes mooneye from suspend: `probes/keepalive-wake.cpp`, 6 waits
  of 60–75 s under fake_unplug, woke every 76.0 s with 71.9 s of each spent suspended. A first try read 0 s
  suspended (the charger kept the watch awake), a second never started (its root script slept 20 s without a wake
  lock, which took 15 min of suspends). Local branch `mooneye-hr-keepalive` of asteroid-sensorlogd (on upstream
  master 41be821, not sent upstream): a `BackgroundActivity` per sensor replaces the QTimers and keeps the watch awake
  while a recording runs; a heart-rate recording gives up after `heartrateSensor/timeout` ms (default 30000);
  `resetup()` deletes the plugins it replaces (it made a second set next to the first). An independent review
  (code only) found no path that leaves the sensor on or the watch awake past the timeout; after it, a deleted
  plugin stops its activity (deleting one does not end its mce keepalive), a heart-rate recording's next wakeup
  counts from its start (so it shares the step counter's window instead of drifting up to 42 s a cycle), and
  intervals under 1 s and timeouts ≤ 0 are raised; the barometer is unchanged (no hardware to test).
  `probes/sensorlogd-wake.sh`
  (15:13–15:28, not worn, intervals 2 min, under fake_unplug): 12 suspends; steps recorded every 133 s and five
  heart-rate recordings, each "no heartrate reading accurate enough within 30000 ms, not recording", then the hub
  showed heart rate off (`0x8008000`) with the step counter on (build before the review changes).
  `probes/sensorlogd-cost.sh` (15:29–16:52, same build, defaults: 10 min intervals, timeout 30 s; not worn, on the
  cradle under fake_unplug, S10+ connected): off −2.48 ± 0.11 mA (11 s awake of 1181 s), sensorlogd −3.28 ± 0.45 mA
  (138 s awake of 2382 s; four heart-rate recordings, each given up after 30 s), off −2.30 ± 0.07 mA (7 s awake).
  Off the wrist it costs about 0.9 mA (the feed's build: 6.8 mA), nearly all of it the 30 s each recording keeps
  the sensor on and the watch awake. Worn, the sensor sent an event about every 1.5 s (2026-12-07); off the skin
  it sends none, so a recording could give up after a few seconds without any event (how soon the first one comes
  when worn is not measured yet). The build after the review (`sensorlogd-wake.sh` again, 16:54–17:09): heart rate and steps
  recorded within 50 ms of each other at each of seven wakeups, every 133–134 s, all from the RTC (one wakeup per
  cycle); every heart-rate recording given up after 30 s.
  Worn (`sensorlogd-wake.sh /tmp/sensorlogd-hrka 60000`, intervals 1 min, off the cradle 19:05:03–19:31:13, screen
  mostly off, a short walk; log kept in `images/build/slgw-worn-out.txt`): 21 heart-rate records in 26 min, 79–97
  bpm and one 140 during the walk (19:16:10, accuracy medium), one recording given up (19:14:45, readings of
  accuracy low only, while walking); 120 steps, counted 19:14–19:18 and recorded each minute. Recordings started
  by wakeups with the screen off got readings. The first heart-rate event came 7.1–8.6 s after the start in 16 of
  20 recordings, 10.6–12.2 s in 3, 19.4 s once (walking); the record was made at the first event when its accuracy
  was medium or high, else 3.5 s later. So worn, a recording keeps the sensor on and the watch awake about 7–12 s;
  a cut-off for "no event at all" would need about 20 s, little below the 30 s timeout. A first run (12:32) is not used: fake_unplug was set to 1200 s, the run
  took 30 min, and charging came back during round 2.
- **Heart rate is skipped while a charger is connected** (`sensorlogd-patches/0002`, 2026-12-16): a recording ends
  at once without starting the sensor when a Mains, USB or Wireless supply has `online=1`; its wakeup keeps its
  place in the cycle, so the step counter's wakeup stays in the same window. Tested on the cradle with 15 s
  intervals and a 2 s timeout: cycles logged steps and "heartrate: charger connected, not recording", and the
  hub's enabled list stayed `0x8000000` (heart-rate bit 4 off). Under `fake_unplug` (45 s) two recordings started
  and gave up after 2 s, the hub showed heart rate off afterwards, and the cycle after the fake unplug ended
  skipped heart rate again.
- **The image ships the patched sensorlogd and starts it as a user service** (2026-12-16). `tools/build-rootfs.sh`
  builds the daemon from `src/sensorlogd-src/sensorlogd` with `tools/build-sensorlogd.sh` into `/usr/bin/sensorlogd`;
  `overlay/usr/lib/systemd/user/asteroid-sensorlogd.service` is enabled by a symlink in
  `/etc/systemd/user/basic.target.wants/`. Built rootfs `images/build/rootfs.simg` checked with debugfs: the
  binary's sha256 matches the staged build, the unit and symlink are present, fsck is clean. Not flashed yet. The
  same files were installed on the running watch (the old `~/.config/systemd/user` mask removed): after a reboot at
  18:34:23 the user service was active on its own, wrote its first step record at 18:34:25, and the hub enable was
  `0x8008000` (heart rate bit 4 off on the charger), so the service is now enabled for daily use. Service test
  18:42:30–18:44:33 under `fake_unplug` (100 s, intervals 30 s, timeout 3 s, config restored and service restarted
  afterwards): steps recorded at 18:42:30, 18:43:13 and 18:43:56 (43 s apart: 30 s interval + 13 s slack) while the
  watch slept; the 18:43:56 heart-rate recording held an mce keepalive for 3067 ms and gave up (`no heartrate
  reading accurate enough within (ms) 3000`), hub enable `0x8008000` afterwards; after the fake unplug ended the
  next cycle logged `heartrate: charger connected, not recording`.
- **Without a charger the gauge said "Charging", and mce lit the screen** (fixed by kernel patch 0013, build #38).
  On 2026-12-13 at 07:52:07, during blelat-ab.sh under fake_unplug, `bq27421-0/status` went Discharging → Charging
  and back at 07:52:40; mce took it for a charger (`charger_state: off -> on`), turned the screen on for its charger
  notification, and the next currlog sample read −13 mA. The kernel saw no charger interrupt. The vendor driver
  reported Charging whenever the gauge's DSG flag was clear, and the bq27421 clears it at the few mA of a sleeping
  watch; off the cradle the same would light the screen at random. Patch 0013 reports Discharging whenever the MTK
  battery driver sees no charger (`BMT_status.charger_exist`, which follows fake_unplug) and logs when DSG changes
  meanwhile. Checked with `probes/relax-check.sh` (build #38 from RAM, 08:19–09:40, phone connected): DSG was clear
  11 s into the fake unplug (`no charger, DSG clear (flags 0x0008): Discharging`) and stayed clear the whole 80 min,
  the status stayed Discharging, and mce changed charger state only at the fake unplug's start and end. Floor in
  that run −4.12 ± 0.09 mA (16 samples, 5 min apart; 12.5 s awake in 80 min). A first try (build #37) read the
  charger through `bat_is_charger_exist()` and panicked 1.59 s into boot: that calls a function pointer the MTK
  battery driver sets only when it probes, after the gauge; the watch fell back to the flashed kernel by itself.
- **After an unplug at 100%, mce kept "charger on" for minutes** (fixed by kernel patch 0014, build #40). Seen
  when `probes/wifi-func-ab.sh` (2026-12-13 19:16) faked the unplug and the watch suspended at once: mce logged
  `charger_state: on -> off` only at 19:20:21, after a real unplug. `probes/fu-mce.sh` logs every power supply and
  mce's view after each 30 s sleep: with build #38 sysfs read `battery` Not charging, `bq27421-0` Discharging,
  `usb` and `ac` offline within 30 s, but mce kept charger on for 2.5 min. mce learns a value only from a uevent
  and takes a battery that says "Full" for a connected charger (`battery-udev.c:1713`); the gauge's status follows
  the charger since patch 0013, but its vendor driver sent a uevent only when the capacity changed, so mce kept
  the "Full" of the cradle. Patch 0014: `ac` and `usb` list the gauge in `supplied_to`, so the power supply core
  calls its `external_power_changed()` on every plug and unplug (fake ones too); that runs the gauge update and
  waits for it while the core's wakeup source holds off suspend; the update sends a uevent when the reported
  status changes. Same probe with build #40 (RAM boot, 19:57): `charger_state: on -> off` in the same second as
  the fake unplug, and back on in the same second at its end. On this watch the stale state cost no power (blank
  inhibit is off, autosuspend on); it made mce's charging state and notification wrong, and my probes' view of
  the charger.
- **The dim face stays a while after an unplug: nightstand's delay counts awake time only.** The launcher ends
  nightstand when mce's charger type goes to none (`MainScreen.qml:316`, which updated at once in both runs), after
  `/desktop/asteroid/nightstand/delay` (5 s) on a Qt timer, and Qt timers use the monotonic clock, which stops in
  suspend. With the watch waking briefly every 30 s it took 2 min (19:57:11 → 19:59:16) before the launcher set
  `use_low_power_mode` false and the face went off. Off the cradle the wakes are the face's own minute redraws, so
  a few minutes of dim face (about 3 mA) after each unplug. Not changed: a fraction of a mAh per unplug.
- **A test script must hold a wake lock between samples.** Off the cradle, autosleep freezes any process at the
  next suspend, and with the phone quiet nothing wakes the watch for half an hour: the first touch run spent 2 h
  on 35 min of work, frozen inside `awake.sh` and in `bsleep` (which waits for a wake it doesn't cause). touch-ab.sh
  now holds its own lock except while currlog samples, and currlog with `CURRLOG_HOLD=name` takes a 10 s wake lock
  before exiting so the script's next command runs.
  Releasing the lock just before starting currlog still left a gap: on 2026-12-13 07:14:39 the watch suspended in
  it, before currlog had armed its alarm, and slept 30 min until an unrelated RTC wake (blelat-ab.sh lat4-2 started
  31 min late). currlog with `CURRLOG_RELEASE=name` now drops the caller's lock itself once its alarm is armed; all
  probes use it.
- **The sleep controller sees no request from the combo chip, link or not** (`probes/spm-bt.sh`, debug build #39
  from RAM, 2026-12-13 10:40–11:13, on the cradle under fake_unplug; kernel branch `mooneye-debug-spm` prints the
  PCM registers before each sleep and after each wake). Phases of 8 samples, 60 s apart: link up −7.12 mA (see
  below), Bluetooth powered off −2.00 mA (every sample 2), link up again −4.00 mA (every sample 4): the 2 mA of the
  link again. Every one of the 31 sleeps showed the same registers: before sleep R13 `e9100009`, after wake R13
  `e8120009`, event status `90100000`, wake source only the alarm (`0x20`). R13 bit 2 (`R13_CONN_APSRC_REQ`) and bit
  11 (`R13_CONN_STATE`) were clear in all phases. These registers are a snapshot at the edges of a sleep, so a
  clock request from the chip between them is not ruled out; the link's 2 mA is still unexplained.
- **The USB PHY's VUSB LDO costs nothing measurable off the cradle** (`probes/vusb-ab.sh`, 2026-12-16 20:23–21:03,
  build #42, on the cradle under `fake_unplug`, sensorlogd stopped). `mt_usb_init()` powers `LDO_VUSB` on at boot and
  nothing powers it down (`mt_usb_exit()` does not; the charger detection only releases its own reference), so
  DIGLDO_CON2 `0x502` bit 14 and `LDO_VUSB_STATUS` stay on off the cradle. Two rounds of turning bit 14 off
  (`0502 8001`, status 0) against on (`0502 c001`, status 1), quiet currlog samples: on-1 −2.17 ± 0.17 mA (n 6),
  off-1 −2.14 ± 0.14 (n 7), on-2 −2.50 ± 0.22 (n 6), off-2 −2.33 ± 0.21 (n 6): no saving, within noise. A first run
  was high for its first minutes because the launcher's nightstand delay after an unplug counts awake time only and
  left the dim face on; holding the wake lock 8 s before the first phase lets the 5 s delay expire. Registers were
  restored (`0502 c001`, status 1).
- **Idle `mnld` (GPS daemon) costs nothing measurable asleep** (`probes/daemons-ab.sh`, 2026-12-16 21:08–21:18,
  build #42, on the cradle under `fake_unplug`, sensorlogd stopped, 8 s wake lock and 60 s settle before the first
  phase). Quiet currlog samples: normal −2.40 ± 0.24 mA (n 5), `mnld` stopped (`setprop ctl.stop mnld`, pid gone)
  −2.50 ± 0.29 (n 4), then `setprop ctl.stop rild` (rild did not stop, pid 349 stayed; −2.75 ± 0.25, n 4). No saving;
  `mnld` was started again at the end. GPS while actually running was not measured.
- **The ambient face costs about 3 mA asleep, and it outlives nightstand mode** (same run). The first link-up phase
  read −7 mA in all 8 samples. The panel had gone into ambient mode at 10:38:02 while on the cradle (nightstand
  sets always-on while charging); at 10:40:37 the fake unplug made the launcher set `use_low_power_mode` false, but
  the current stayed at −7 mA until the display woke at 10:50:35. Link
  parameters were the same in both link-up phases (phone log: interval 54, latency 4). So taking the watch off the
  charger leaves the dim face on until something wakes the screen. mce does its part: AsteroidOS's ambient face is
  mce's display state OFF, and on the setting change mce tells the compositor (`setAmbientEnabled`). The panel
  stays lit because the compositor keeps it in `HWC_POWER_MODE_DOZE_SUSPEND`: the kernel's
  `MTKFB_SET_DISPLAY_POWER_MODE` would power it down even while suspended, but at the 10:50:35 wake its always-on
  flag was still 1, so the platform plugin (`/usr/lib/plugins/platforms/libhwcomposer.so`, `ambientModeEnabled()`)
  did not switch to `HWC_POWER_MODE_OFF` when ambient was disabled. Seen again after the 18:10 reboot with the
  fixed mce: booted on the cradle (nightstand ambient), then a 3 min fake unplug read −7.0 mA in all 3 samples with
  3 suspends. (The touch driver's `is_ambient_mode` is no evidence either way: its display-mode notifier sets it on
  doze and only logs on off, `atmel_mxt.c:223`; a "change is_ambient_mode to …" line just marks a power-mode
  change.) Lipstick's `setAmbientEnabled(false)` (asteroid-launcher 8fd1546, `lipstickcompositor.cpp:638`) calls
  the plugin's `AmbientDisable` while the display is asleep; the plugin only stored the flag for the next sleep.
  **Fixed** by `hwc-patches/0001`: the v11 and v20 backends remember whether they put the panel in doze and turn it
  off when ambient mode is disabled (also initializes `m_ambientMode`, which was left uninitialized). Built by
  `tools/build-hwc-plugin.sh` (also called by `tools/build-rootfs.sh`): it imports and exports the same symbols as
  the stock plugin apart from the new override, and every Qt-facing vtable has the stock size. Installed on the
  watch on 2026-12-13 18:47 (`/usr/lib/plugins/platforms/libhwcomposer.so`, md5 `5c8330bf…`; the stock plugin is
  kept as `/usr/lib/plugins/libhwcomposer.so.stock`, outside the directory Qt scans). A/B with
  `probes/ambient-off.sh` (on the cradle, nightstand ambient on, display off, then a 6 min fake unplug, currlog
  every 60 s, link up): fixed plugin −4.0 mA in all 4 samples with a display power-mode change at the unplug;
  stock plugin −7, −7, −6, −6 mA (mean −6.5) and no power-mode change until the display woke at the end. Both
  log about 46 "Swap requested while display is off" warnings at the unplug: lipstick shows its window while the
  display is off when ambient mode is disabled; the plugin refuses the frames, as before.
- **Why some boots never suspend, and why the always-on face kept coming back** (2026-12-13). A RAM boot of build
  #34 never suspended (mce held `mce_mux` from boot on), and neither did a RAM boot of debug build #39: mce still
  held two locks, `dbus_call_51` and `dbus_call_52`, both "set ambient mode" requests to the compositor sent within
  a few ms of each other at 09:46:20. That request comes from AsteroidOS's mce patch 0004
  (`compositor_stm_send_lpm_request`, meta-asteroid `recipes-nemomobile/mce`): it waits forever
  (`DBUS_TIMEOUT_INFINITE`) and keeps one pointer, `csi_lpm_request_pc`, which a second request overwrites without
  cancelling the first. mce holds a wake lock for each pending call until the call object is freed
  (`mdb_callgate_attach`, mce-dbus.c), so the overwritten call and its lock are never released. Upstream's ctrl
  request (`display.c:6452`) cancels and unrefs a pending call before sending; the lpm request needs the same.
  **Fixed** by `mce-patches/0001` (cancel and release a pending lpm request before sending a new one, and when the
  compositor stops), built by `tools/build-mce-display.sh` (also called by `tools/build-rootfs.sh`) and installed on
  the watch on 2026-12-13 18:02 (`/usr/lib/mce/modules/display.so`, md5 `be23832a…`; the stock module is kept as
  `/usr/lib/mce/display.so.stock`). The build matches the stock module: same meta-asteroid patch set as the
  2026-11-30 nightly (369b868: patches 0001–0007, developer logging on), every stock string present, same mce and
  glib/dbus symbols. Test (`probes/lpm-overlap.sh`: asteroid-launcher paused with SIGSTOP for 2 s, as a
  compositor that is still starting, while four ambient-mode changes go to mce): stock module 3 requests, 2
  `dbus_call` wake locks still held afterwards; fixed module 4 requests, 3 "forget lpm request", none held. Then a
  3 min fake unplug: 3 suspends, −4.0 mA.
  The two requests came from the launcher, and so did the always-on face: AsteroidOS's Settings preference
  `/org/asteroidos/settings/always-on-display` (dconf, user ceres) was `true`, and the launcher sets mce's
  `use_low_power_mode` from it at boot and every time nightstand mode ends (`/desktop/asteroid/nightstand`: enabled,
  brightness 30; while charging it sets always-on at brightness 30, on unplug it restores the preference and
  brightness 60). `mcetool -E disabled` lasted only until the next boot or unplug. The preference is now `false`
  (`dconf write /org/asteroidos/settings/always-on-display false`, same as switching it off in Settings); checked
  with a 20 s fake unplug: on unplug the launcher set `use_low_power_mode` false. Earlier fake-unplug runs started
  with it true; they still slept normally because nothing turned the display on. After a reboot of #38 with the new
  preference: one ambient-mode request at boot, no lock left held. `overlay/etc/dconf/db/mooneye.d/01-always-on`
  makes it the image's default. The debug drop-in `mce.service.d/zz-debug-tmp.conf` (`mce -v` ×5) was removed on
  2026-12-13 18:06; mce runs at its normal verbosity again.

### Measuring on the cradle: fake_unplug (2026-12-12)

On the cradle the watch cannot be measured: the battery driver holds a wake lock while a charger is present (this
kernel has no `CONFIG_CHARGING_ON_SUSPEND_SUPPORT`), USB holds its own and keeps the USB clocks on (they block deep
idle), and the charger feeds the battery, so the gauge reads the charge current. So every measurement needed the
watch lifted off and put back by hand.

- **Kernel patch 0012 adds `/sys/devices/platform/battery/fake_unplug`.** Writing N seconds makes the driver report
  no charger (`get_charger_detect_status()`), turns charging off and runs the path a real unplug takes
  (`do_chrdet_int_task()`): the battery wake lock is dropped and USB disconnects. An alarm (`ALARM_BOOTTIME`, wakes
  the watch) ends it after N seconds, at most 6 h; writing 0 ends it at once; reading gives the seconds left. While
  it is on there is no USB, so a test is a script started with `systemd-run` that writes the switch, measures, and
  ends it or lets the alarm do so.
- **On the cradle under fake_unplug the watch runs on its battery and sleeps:** battery status "Not charging" (what
  the driver also reports off the cradle), the gauge reports discharge, 15 suspends in 7 minutes
  (`probes/fu-check.sh`).
- **After a fake unplug during which the watch slept, USB did not come back** until the watch was lifted and put
  back; after one during which it stayed awake, it came back 1 s after the end (`probes/fu-usb.sh`). The USB
  controller loses its state in suspend (FIFO, DMA and endpoint registers read 0 afterwards; VUSB stays on): it
  raised its pullup again but the PC never saw a device (address 0) until the pullup was toggled (`soft_connect`
  off and on brought it back in 2 s). A real plug runs the charger-type detection (BC1.1) before USB starts; the
  fake one skipped it, as the type is cached until VBUS drops. With the cache cleared at the end, USB came back
  1 s after the end of each sleeping run: twice from RAM (#35) and once after flashing it.
- **Does a reading under fake_unplug equal one off the cradle? Not settled.** In one run (16:00–16:07, S10+
  connected, screen off), the quiet samples read −2 to −4 mA on the cradle under fake_unplug and −4 mA after the
  watch was lifted mid-run; the gauge resolves 1 mA, the samples were few and a notification fell in between.
  `probes/fu-ab.sh` does it properly (fake on the cradle, then one lift, same kernel and phone) and needs one lift.
- The phone is now a Samsung S10+ (Gadgetbridge, LE link to `mooneye` <watch-bt-address>, reachable over adb); the
  Pixel 7a is no longer used. Older probes wait for the Pixel's address; fu-ab.sh waits for the S10+.

## Feature status

| Feature | Port wiki | Here |
| --- | --- | --- |
| Display, touch | good | work |
| Haptics | good | **works**: `/sys/class/timed_output/vibrator`, felt on 2026-12-07 |
| Compass | good | **works** with our overlay (sensorfw plugin link fix); needle follows north off the cradle |
| Always-on display | good | **works**: dimmed face shown while the screen is off, updated each minute (see "What the sleeping watch draws") |
| Bluetooth | good | factory address; **pairs with Gadgetbridge, shows notifications, stays connected through sleep**; holds with Wi-Fi power save on since `mt6630-ble-fix` (see [Bluetooth connections](#bluetooth-connections)) |
| USB networking + SSH | good | **works** with our overlay; broken on the plain nightly |
| ADB on AsteroidOS | good | broken on the plain nightly; disabled in ours |
| Wi-Fi | bad | **works** with our overlay: factory MAC, connects at boot, ping and HTTPS OK, stays connected through sleep. Power save on (as stock) since the firmware fix; without it the watch drew 60 mA vs about 6 mA with Wi-Fi off, see "Battery drain" |
| Microphone, speaker | bad | **work** with our overlay: speaker heard, microphone records |
| Steps, heart rate | bad / missing | **hardware and HAL work** (measured); nothing in the image displays them. asteroid-sensorlogd from the feed records them but its heart-rate sampling never stops off the wrist (6.8 mA; masked). Our sensorlogd branch (`sensorlogd-patches/`) records both worn, through suspend, skips heart rate while charging; the image runs it as the user service `asteroid-sensorlogd` |
| GPS | bad | **works** with our overlay: fix outdoors (4 m), orbit predictions downloaded. Nothing in AsteroidOS uses it |
| Light sensor, NFC | missing | **not present**: no such sensor in the HAL, no NFC device or driver |

## Log

- 2026-12-07: unlocked the bootloader. The nightly booted, but no USB mode held. Patched the rootfs for fixed RNDIS + SSH;
  first flash failed ("Unknown chunk type", img2simg FILL chunks), fixed with one RAW chunk. SSH works. Found the
  preloader `FASTBOOT` handshake. Backed up all partitions except `userdata`.
- 2026-12-07: Wi-Fi up with `echo 1 > /dev/wmtWifi`. Its MAC changed at each boot, so connman never reconnected. Found
  the NVRAM handover in the driver source and the factory record in the `nvram` partition; with it Wi-Fi keeps the
  factory MAC and reconnects after a reboot. Android's `servicemanager` aborts at start (signal 6), seen in dmesg.
- 2026-12-07: service managers abort on missing SELinux context files and `selinux=0`; a stub gets two of three
  running, but the HALs that matter are passthrough. Heart rate, touch, step counter and accelerometer deliver data
  through the HAL. PulseAudio runs but logs "failed to write stream (-1)" in a loop.
- 2026-12-07: audio works. The HAL open waits for `servicemanager`; with the managers started from `/init.rc` and
  `/dev/eac` given to the `audio` group, the speaker plays and the microphone records.
- 2026-12-07: GPS works. `mnld` was never started; with it, the chip heard satellites but had no fix after 2 min
  outside. MediaTek's EPO orbit file, downloaded every 6 h, gave a fix within seconds on the next try.
- 2026-12-07: Wi-Fi dropped at the first suspend and never came back: cfg80211 disconnects when no wake-on-WLAN is
  set. With it set, Wi-Fi stays up through sleep. Wake-ups from Wi-Fi traffic cut by ~40% with the driver's
  screen-off suspend mode.
- 2026-12-07: `vndservicemanager` disabled (restart loop), `/dev/pts` fstab line fixed (boot no longer "degraded"),
  haptics checked, compass fixed (sensorfw plugin link error).
