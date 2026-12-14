# 0001: Share the mooneye work with AsteroidOS

Status: open, not scheduled (opened 2026-12-14). Nothing is decided; this keeps what we know until then.

## Goal

Offer the mooneye fixes to AsteroidOS so every TicWatch E/S owner gets them. Before sharing anything, split the
work into:

- **public**: bug, driver and power fixes any mooneye owner wants;
- **personal**: choices made for this owner's use (a week per charge, Wi-Fi and GPS off, always-on display off,
  still mesh), development helpers, and anything carrying this watch's data.

## Rules before anything is published

- Publishing (issues, PRs, posts) is the owner's decision and goes out under the owner's account.
- No personal data: the README has MAC addresses and the phone's details; `images/nvram`, `BT_Addr` and the
  backups are this watch's factory data. Never push this repository as is.
- AI-assisted code must be disclosed where the project asks for it (Gadgetbridge does; check AsteroidOS).
- Each fix goes to the project that owns the code, not all into one place.

## Inventory (2026-12-14, first rough pass: the "where" and "public/personal" columns are guesses to check)

### Kernel (`kernel-patches/`, on AsteroidOS's mooneye kernel; upstream: meta-smartwatch `linux-mooneye` recipe)

| Patch | What | Guess |
|---|---|---|
| 0001 | hci_stp reads `/data/BT_Addr` | public (needs a BT_Addr story for every watch) |
| 0002 | battery: no full update and uevent on every resume | public |
| 0003 | per-suspend driver messages at debug level | public |
| 0004 | wlan: thread-owned wake locks | public |
| 0005 | eMMC stays asleep after resume | public |
| 0006 | mmc: skip cache flushes when nothing was written | public, maybe upstream Linux-style |
| 0007 | wlan suspend mode drops other networks' broadcasts | public |
| 0008 | wlan suspend mode lengthens DTIM | public, tradeoff (latency) |
| 0009 | BT LE peripheral asks for slave latency | superseded in effect by 0015; fold together |
| 0010 | BT: register SMP before power-on | public |
| 0011 | uart: give back the clocks the preloader left on | public |
| 0012 | battery `fake_unplug` | measurement tool; public only as a debug option |
| 0013 | bq27xxx reports Discharging without charger | public |
| 0014 | gauge told about charger changes | public |
| 0015 | BT LE keeps 400-500 ms, re-asks on a wakeup alarm | public, but the interval is a tradeoff to discuss |
| debug/0001-0008 | Wi-Fi measurement patches | not for release |

### Userspace fixes in other projects

| Item | Where it belongs | Guess |
|---|---|---|
| `mce-patches/0001` pending ambient request leaked a wakelock | mce (Sailfish) / AsteroidOS mce recipe | public |
| `hwc-patches/0001` panel stays in doze after ambient disabled | qt*-qpa-hwcomposer-plugin | public |
| `asteroid-launcher-ambient-fix` (redraw on every resume, timerfd cancel) | asteroid-launcher (lipstick compositor) | public, as a source fix not a runtime patch |
| `asteroid-flatmesh-still` (FlatMesh starts still) | qml-asteroid | owner's choice; upstream could get a setting |
| `mt6630-ble-fix` | already in meta-smartwatch (copied from b6a24ea2ab) | nothing to do |

### Image overlay (`overlay/`, mostly meta-smartwatch `meta-mooneye`)

| Item | Guess |
|---|---|
| `firmwared` before android-init (BT failed to power on) | public |
| `66-mooneye-audio.rules` (no sound, silent mic) | public |
| `sensorfwd` compass drop-in (plugin link fix) | public, better fixed in sensorfw packaging |
| `systemd-random-seed` credit + `60-mooneye-random.conf` (90 s boot delay) | public, check security reasoning with maintainers |
| `journald` in RAM | public, maybe all MTK watches |
| `fstab` `/dev/pts` fix | public |
| `mooneye-wifi-on`, `wmt-wifi-nvram`, `wifi-pm`, `mtk-wifi-cmd`, `mooneye-wifi-screen` | public in substance (Wi-Fi does not come up otherwise); power-save defaults to discuss |
| `mooneye-gps-epo`, `mooneye-gps-guard` | public |
| `libselinux_stubs` (bionic) | public |
| `mooneye-usb-net`, `mooneye-sshd`, usb-moded/adbd masked, `connman` USB exclusion | development setup; usb-moded failing is a public bug to report |
| dconf `01-always-on` off, `00-wallpaper` still | owner's choices |
| `BT_Addr` sleep bytes, `images/nvram`, stock SELinux contexts | per-watch data: needs a generic extraction step, never our files |

### Not code

- README findings (measurements, root causes) are the most useful part for others; they need rewriting without
  personal data.
- Probes and tools: keep private or publish separately; not part of an image.

## Research notes (2026-12-14)

- **History** (meta-smartwatch `meta-mooneye`, 63 commits): Florent Revest made the port in 2019 (initial commit
  2019-05-04: USB and graphics, then Bluetooth, vibrator, firmwared, underclock). Darrel Griët (MagneFire) kept it
  building through Yocto updates 2020-2026. asteroidos.org lists `eLtMosen` as maintainer and kido, MagneFire as
  contributors; "supported", 3 stars; listed in the AsteroidOS 2.0 release (2026-02-17).
- **Active work right now, overlapping ours** (after the 2026-12-07 nightly this image is built from):
  - meta-smartwatch #381 (moWerk, merged 2026-12-01): MT6630 firmware fix for LE links (our `mt6630-ble-fix`),
    factory Bluetooth address.
  - #380 (ScanuNicco, merged 2026-12-08): Wi-Fi bring-up with NVRAM MAC restore (`nvram_daemon`, table walked by
    path), connman, wake-on-WLAN (`iw ... wowlan enable any`), servicemanager with `libselinux_stubs.so`, chip-reset
    recovery for Bluetooth and Wi-Fi, systemd-resolved masked, serial console moved off (`CONFIG_CMDLINE`, shutdown
    hangs). Known issue: freeze some time after a whole-chip reset.
  - #389 (ulisesflynn, merged 2026-12-09): Bluetooth address from nvram_daemon's record.
  - #382 (ScanuNicco, open, reworked after review 2026-12-09/11): audio (`/dev/eac` udev rule,
    MACHINE_HAS_SPEAKER), GPS (mnld from init.rc, `inet` group, optional EPO download, `/data/misc/gps` root only),
    heart rate (`asteroid-hrm`).
  - #387 (moWerk, open): mooneye to the shared usb-moded configuration (with meta-asteroid#344).
  - So much of our Wi-Fi, NVRAM, SELinux-stub, audio and GPS work now exists upstream in another form. What is
    probably still ours alone: kernel power patches 0002-0008, 0010, 0011, 0013-0015, the mce and hwc fixes, the
    launcher resume-redraw fix, the random-seed boot delay, journald in RAM, and the measurements.
- **How the maintainer reviews** (Florent Revest on #380/#382): keep custom services and binaries few; prefer
  init.rc and existing shared mechanisms (udev rules, pike's approach, CONFIG_CMDLINE); testers report on real
  watches (moWerk tests on a TicWatch). Merges take days to two weeks.
- **Users seen on GitHub** (issues mentioning mooneye/TicWatch E/S): bellicapax (2019 flashing), ItsVixano (2019
  Bluetooth won't connect, meta-smartwatch#57 open), wannaphong (2022 USB, #56 open), fluffysfriends (2023 SSH/ADB
  #179/#180, 2025 "issues when perma install" #267 open, 2026 asteroid-health#8 Gadgetbridge sync), QueenAshford
  (2026-01 Bluetooth, AsteroidOSSync#225 open), plus the developers above. Forums: Reddit and XDA could not be read
  automatically; Hacker News has nothing on mooneye.
- Related: asteroid-settings#143 (open) asks for a setting to disable the live wallpaper, our `flatmesh-still`
  choice.

## Open questions for later

- Rebase our image on a newer nightly that has #380/#381/#389 (and #382 once merged), drop what they replace, and
  see which of our fixes are still needed.
- Who to talk to first (Florent Revest reviews; moWerk and ScanuNicco test on TicWatches).
