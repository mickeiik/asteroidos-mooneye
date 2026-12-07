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
| `tools/build-rootfs.sh` | nightly rootfs + `overlay/` + `native/` + `images/nvram/` + unit changes → `images/build/rootfs.simg` (no root needed, uses debugfs) |
| `tools/extract-nvram.py` | pulls the factory files (`WIFI`, `BT_Addr`, `GPS`, …) out of the `nvram` partition backup into `images/nvram/` |
| `tools/raw-simg.py` | wraps the ext4 in a one-RAW-chunk sparse image; the bootloader refuses FILL chunks |
| `tools/preloader-fastboot.py` | puts the watch in fastboot from power-on, no adb or swipe needed |
| `tools/backup-partitions.sh` | copies every partition except `userdata` to `backup/<date>/`, checked by sha256 |
| `images/`, `backup/`, `src/` | downloads, builds, backups, this watch's NVRAM files and the kernel source; not in git |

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

Build, flash and boot (the extract step is needed once, after a fresh clone):

```bash
python3 -I tools/extract-nvram.py backup/2026-12-07/nvram.img images/nvram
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

## NVRAM

`nvdata` is all zeros on this watch. The factory data is in the `nvram` partition, a MediaTek NVRAM backup region:
a table at 0x34 of 0x8c-byte entries (flags, offset, size, path), data from 0x20000, each size 2 bytes over the file.
It holds `BT_Addr` (64), `WIFI` (512), `WIFI_CUSTOM` (4), `GPS` (52), `FILE_VER`, `AUXADC`, `MD_SBP`.

- Wi-Fi MAC: `<watch-wifi-address>` (used).
- Bluetooth address in `BT_Addr`: `<watch-bt-address>`. Not used yet: AsteroidOS shows the placeholder `00:00:46:66:20:01`.
- `WIFI` country code is empty, so the driver picks its default power table (index 234).

## Feature status

| Feature | Port wiki | Here |
| --- | --- | --- |
| Display, touch | good | work |
| Haptics, always-on display, compass | good | not tried |
| Bluetooth | good | `hci0` up; placeholder address; pairing not tried |
| USB networking + SSH | good | **works** with our overlay; broken on the plain nightly |
| ADB on AsteroidOS | good | broken on the plain nightly; disabled in ours |
| Wi-Fi | bad | **works** with our overlay: factory MAC, connects at boot, ping and HTTPS OK. Power save is CAM (always on); battery cost not measured |
| Microphone, speaker | bad | not tried |
| Steps, heart rate | bad / missing | not tried |
| GPS | bad | not tried |
| Light sensor, NFC | missing | not tried |

## Log

- 2026-12-07: unlocked the bootloader. The nightly booted, but no USB mode held. Patched the rootfs for fixed RNDIS + SSH;
  first flash failed ("Unknown chunk type", img2simg FILL chunks), fixed with one RAW chunk. SSH works. Found the
  preloader `FASTBOOT` handshake. Backed up all partitions except `userdata`.
- 2026-12-07: Wi-Fi up with `echo 1 > /dev/wmtWifi`. Its MAC changed at each boot, so connman never reconnected. Found
  the NVRAM handover in the driver source and the factory record in the `nvram` partition; with it Wi-Fi keeps the
  factory MAC and reconnects after a reboot. Android's `servicemanager` aborts at start (signal 6), seen in dmesg.
