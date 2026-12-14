#!/bin/sh
# Pair the watch with the S10+ again, with no one touching either device.
# Worked on 2026-12-12 at 23:08: bond made, LongTermKey Authenticated=1, Gadgetbridge connected.
#
# Why it is done this way:
# - asteroid-btsyncd's characteristics are encrypt-authenticated-read/write/notify. A bond made
#   with a NoInputNoOutput agent ("Just Works") is unauthenticated: both sides show it bonded but
#   Gadgetbridge gets GATT_INSUFFICIENT_AUTHENTICATION on 00007005-... and stays "Connexion en cours".
# - With a DisplayYesNo agent on the watch the link uses passkey entry: the watch shows 6 digits
#   (bluetoothctl prints "[agent] Passkey: NNNNNN") and the phone asks for them ("Code PIN").
#   The phone gives 30 s, so this script reads the code on the watch and types it on the phone.
# - Pairing starts by itself when Gadgetbridge connects and touches a protected characteristic.
# - Never use "bluetoothctl block" to drop the link: it made Android delete the bond.
#
# Needs: adb to the S10+ (screen unlocked; taps are for its 1440x3040 screen in French),
# "ssh watch" working, and the sudo password empty on the watch.
# Usage: probes/pair-s10.sh

. "$(dirname "$0")/../local/devices.env"  # PHONE_BT, WATCH_BT: kept out of git
PHONE=$PHONE_BT
WATCH=$WATCH_BT
GB=nodomain.freeyourgadget.gadgetbridge/.activities.ControlCenterv2
w() { ssh watch "$@"; }
sudo_w() { ssh watch "echo | sudo -S -p '' $*"; }
dialog_up() { adb shell dumpsys window | grep -q "mCurrentFocus.*BluetoothPairingDialog"; }
# Not "grep BluetoothPairingDialog" alone: dumpsys keeps a stale KEYCODE_HOME line naming it.

# 1. Gadgetbridge: Disconnect (card menu, then "Déconnecter"), so it does not reconnect mid-way.
adb shell input keyevent KEYCODE_WAKEUP
adb shell am start -n $GB >/dev/null 2>&1; sleep 2
adb shell input tap 1299 504; sleep 1.5    # the card's menu
adb shell input tap 558 705; sleep 2       # Déconnecter

# 2. Watch: an agent that answers like a screen with yes/no (shows the passkey), made default.
sudo_w systemctl stop bt-agent 2>/dev/null
sudo_w systemctl reset-failed bt-agent 2>/dev/null
sudo_w "systemd-run --unit=bt-agent /usr/bin/sh -c \"(sleep 1; echo default-agent; i=0; while [ \\\$i -lt 300 ]; do sleep 2; echo yes; i=\\\$((i+1)); done) | bluetoothctl --agent DisplayYesNo > /tmp/bt-agent.log 2>&1\""
sleep 3
w 'grep -a -q "Default agent request successful" /tmp/bt-agent.log' || { echo "agent not default"; exit 1; }

# 3. Watch: drop the old bond. Android drops its copy when the old key is refused.
w "bluetoothctl remove $PHONE" >/dev/null 2>&1
n0=$(w 'grep -a -c Passkey /tmp/bt-agent.log')

# 4. Gadgetbridge: connect (tap the card). This starts the pairing.
adb shell input tap 450 480

# 5. Read the passkey on the watch, type it on the phone, press Associer.
i=0; pk=""
while [ $i -lt 60 ]; do
  n=$(w 'grep -a -c Passkey /tmp/bt-agent.log')
  if [ "$n" -gt "$n0" ]; then
    pk=$(w 'grep -a Passkey /tmp/bt-agent.log | tail -n 1' | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '[0-9]{6}' | tail -n 1)
    break
  fi
  sleep 2; i=$((i+1))
done
[ -n "$pk" ] || { echo "no passkey within 120 s; tap the Gadgetbridge card again and rerun"; exit 1; }
echo "passkey $pk at $(date +%T)"
j=0; until dialog_up || [ $j -ge 10 ]; do sleep 1; j=$((j+1)); done
sleep 1
adb shell input text "$pk"; sleep 1
k=0; while dialog_up && [ $k -lt 6 ]; do adb shell input tap 1011 1515; sleep 2; k=$((k+1)); done   # Associer
echo "Associer taps: $k"

# 6. Stop the agent (its loop wakes the watch every 2 s) and check the result.
sleep 10
sudo_w systemctl stop bt-agent
w "bluetoothctl info $PHONE" | grep -E "Bonded|Connected"
sudo_w grep Authenticated "/var/lib/bluetooth/$WATCH/$PHONE/info"     # must be Authenticated=1
adb shell 'logcat -d | grep -E "auth_cmpl|checkWaitingCharacteristic" | tail -n 2'
echo "Gadgetbridge should show Connecté."
