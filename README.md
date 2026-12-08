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
| `images/`, `backup/`, `src/` | downloads, builds, backups, this watch's NVRAM and stock context files, and the kernel source; not in git |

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
fastboot boot images/asteroidos-nightly/asteroid-mooneye-boot.img
```

Shell: `ssh watch` (`ceres`, empty password; `sudo` works with an empty password). The `watch` host is in
`~/.ssh/config`: 192.168.2.15, the PC gets 192.168.2.1 by DHCP. sshd listens on 22 (socket) and 2222 (`mooneye-sshd`).

Back to Wear OS: `fastboot -w`, then reboot. **Never relock the bootloader with AsteroidOS on it**: that leaves the watch
unrecoverable.

Booting the stock kernel while AsteroidOS is on `userdata` boot-loops and ends on "Can't load Android system" with only
"Factory data reset" offered. That reset formats `userdata` and gives a working Wear OS.

## Backup

`backup/2026-12-07/`: every partition except `userdata`, plus `boot0`/`boot1` (preloader) and the first 1024 sectors
(partition table), 1.3 GB in all. Each file matches a sha256 taken on the watch (`SHA256SUMS`). `boot`, `system` and
`recovery` are the stock Wear OS ones, never flashed.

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
the firmware drops broadcast/multicast and answers ARP itself), which its wpa_supplicant turns on at screen off with
the private command `SETSUSPENDMODE 1` (the driver's own early-suspend hook is compiled out). `mtk-wifi-cmd` sends it
(`SIOCDEVPRIVATE+1`), and `mooneye-wifi-screen` follows mce's `display_status_ind` signal: off → 1, on/dimmed → 0.
With it: 69 cycles in 2 minutes, with stretches of ~20 s asleep. What still wakes it is not known yet.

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
exists on GitHub but is not packaged for mooneye. There is no QML runner in the image to test the chain headless.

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

After the combo chip's first power-on at boot, every LE connection to the watch drops (seen with a Pixel 7a in
Gadgetbridge, "connected" then a PIN/passkey error, and with a PC running BlueZ, `le-connection-abort-by-local`). In
`btmon` on the watch the link gets `LE Connection Complete`, then nothing from the other side, then
`Disconnect Complete`, reason `Connection Timeout (0x08)`; the watch's own ACL packets are never reported sent.
Adverts work (-53 dBm at the PC).

A whole-chip reset fixes it: `echo 0x6 0x0 0x0 > /proc/driver/wmt_dbg` (command 6 is `wmt_dbg_chip_rst`, read from
the kernel's handler table; it runs `wmt_lib_cmb_rst`), then `systemctl restart bluetooth` and
`bluetoothctl power on`. Checked on 2026-12-08 after such a reset: connections hold, GATT discovery reads the
AsteroidOS services, the Pixel 7a paired and bonded from Gadgetbridge, and a test notification from Gadgetbridge
showed on the watch. Off the cradle the link held through 25 minutes of sleep (181 suspends, no disconnect in `btmon`), and a notification sent after that arrived. (`hciconfig hci0 down`/`up` alone powers the Bluetooth function off and on but does not help.)

Not settled: how to automate it. Measured on 2026-12-08 (PC connection plus a fresh `btmon` per test):

- A reset made while the Wi-Fi function is off never fixed it: 5 of 5 failed (one at boot, four on a running
  watch, whatever the order of starting Wi-Fi and Bluetooth afterwards).
- A reset made while Wi-Fi is on fixed it every time the Wi-Fi driver came back afterwards and the reset was later
  than 30 s after boot (7 times). One at 26 s did not.
- But with Wi-Fi on, the reset depends on the Wi-Fi driver recovering by itself, and that failed 2 times: once
  `init MET procfs failed` and no `wlan0`; once no `wlan0` and `ksdioirqd/mmc1` spinning at 97% CPU (load 25, SSH
  barely usable, a reboot request then hung in shutdown). The driver also drops power save and WoWLAN on recovery.

So a boot-time reset is not safe yet. The experiment script is `overlay/usr/sbin/mooneye-combo-reset` (not
enabled). Next idea: find what the reset path does that the first power-on at boot does not (both download the
same patches), so the first power-on can be made right instead of resetting.

What the driver source shows so far (`common/common_main`, read only, not yet tested on the watch):
- Both paths run the same chip init (`wmt_core_stp_init`: config file, patch download, coex, init tables). What
  differs is the hardware sequence. The first power-on (`mtk_wcn_cmb_hw_pwr_on`, `platform/mtk_wcn_cmb_hw.c`) raises
  the supply, exports the 32 kHz RTC clock to the chip (only that first time: "rtc clock exported" at 10.09 s, after
  `rtc_gpio_enable_32k` at 8.67 s and 9.98 s), then pulses PMU_EN (GPIO65) and RST (GPIO66). The reset
  (`mtk_wcn_cmb_hw_rst`) only pulses PMU_EN and RST, with the clock left running.
- A reset with Wi-Fi on (`opfunc_hw_rst`, `core/wmt_core.c`) also switches the Wi-Fi SDIO function off before the
  pulses. That is the only kind of reset that fixed connections.
- Not the cause: the chip config `mt6630_ant_m1.cfg` (`coex_wmt_ant_mode=1`). Its direct load fails at boot (error -2;
  the files are in `/system/etc/firmware`), but so do the patches, which still load through the fallback. The driver
  never logs "cfgExist == 0, skip config chip", so the config is applied at boot as well as after a reset.

Ruled out as the cause, each tested with a fresh connection: Wi-Fi traffic (off in connman, and the Wi-Fi function
powered off), the STP power save (`echo 0x0 0x0 0x0 > /proc/driver/wmt_dbg`, command 0 `wmt_dbg_psm_ctrl`), suspend
and deep idle (a wakelock and `echo dpidle 0 > /sys/power/dpidle_state`), the factory vs default radio values, the BT
sleep setting, the loopback function toggles seen at boot, and restarting `mnld`. AsteroidOS runs BlueZ LE-only
(`ControllerMode = le`), so "discoverable" fails by design; phones find the watch by its LE advert.

## Feature status

| Feature | Port wiki | Here |
| --- | --- | --- |
| Display, touch | good | work |
| Haptics | good | **works**: `/sys/class/timed_output/vibrator`, felt on 2026-12-07 |
| Compass | good | **works** with our overlay (sensorfw plugin link fix); needle follows north off the cradle |
| Always-on display | good | not tried |
| Bluetooth | good | factory address; **pairs with Gadgetbridge, shows notifications, stays connected through sleep, after a chip reset**; connections drop without one (see [Bluetooth connections](#bluetooth-connections)) |
| USB networking + SSH | good | **works** with our overlay; broken on the plain nightly |
| ADB on AsteroidOS | good | broken on the plain nightly; disabled in ours |
| Wi-Fi | bad | **works** with our overlay: factory MAC, connects at boot, ping and HTTPS OK, power save on, stays connected through sleep. Still wakes the watch often; battery cost not measured |
| Microphone, speaker | bad | **work** with our overlay: speaker heard, microphone records |
| Steps, heart rate | bad / missing | **hardware and HAL work** (measured); nothing in the image displays them |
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
