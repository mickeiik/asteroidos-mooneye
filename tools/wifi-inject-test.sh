#!/bin/sh
# Test source for the watch's Wi-Fi receive filters: send broadcast 802.11 action frames on the access point's
# channel from this PC's Wi-Fi card, through a temporary monitor interface. Run as root:
#     sudo sh tools/wifi-inject-test.sh [CHANNEL] [SECONDS]
# Every 100 ms it sends two frames, both to ff:ff:ff:ff:ff:ff, vendor-specific action (category 0x7f):
#   foreign: BSSID <nearby-device-bssid> and Apple's OUI 00:17:f2 type 8, like the AWDL frames Apple devices send;
#   own BSS: BSSID and sender = the access point (<access-point-bssid>), local OUI 02:00:00 (no one acts on it).
# The watch's debug kernel logs each one that reaches the driver ("mwl: mgmt").
# On exit (end, Ctrl-C) the monitor interface is removed and the Wi-Fi radio is blocked again if it was before.
set -eu
. "$(dirname "$0")/../local/devices.env"  # AP_BSSID, NEARBY_BSSID: kept out of git
CH=${1:-6}; SECS=${2:-900}; PHY=phy0; MON=mwlmon0
blocked=$(cat /sys/class/ieee80211/$PHY/rfkill*/soft 2>/dev/null || echo 0)
cleanup() {
    iw dev $MON del 2>/dev/null || true
    [ "$blocked" = 1 ] && rfkill block wifi
    echo "cleaned up (radio soft-blocked again: $blocked)"
}
trap cleanup EXIT INT TERM
rfkill unblock wifi
iw phy $PHY interface add $MON type monitor
ip link set $MON up
iw dev $MON set channel "$CH"
echo "sending on channel $CH for $SECS s"
python3 -I - "$MON" "$SECS" "$NEARBY_BSSID" "$AP_BSSID" <<'EOF'
import socket, sys, time
mon, secs = sys.argv[1], float(sys.argv[2])
nearby, ap = (a.replace(':', '').lower() for a in sys.argv[3:5])
rt = bytes([0, 0, 8, 0, 0, 0, 0, 0])  # minimal radiotap header
def action(sender, bssid, body):
    return rt + bytes.fromhex('d000 0000 ffffffffffff') + bytes.fromhex(sender + bssid) + b'\0\0' + body
foreign = action('02a0b1c2d3e4', nearby, bytes.fromhex('7f0017f208') + b'\0' * 40)
own = action(ap, ap, bytes.fromhex('7f020000') + b'MWLTEST' + b'\0' * 20)
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind((mon, 0))
end, n = time.time() + secs, 0
while time.time() < end:
    s.send(foreign); s.send(own); n += 1
    time.sleep(0.1)
print(f'sent {n} of each')
EOF
