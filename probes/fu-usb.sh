#!/bin/sh
# fu-usb.sh (probes/): why USB does not come back when fake_unplug (kernel patch 0012) ends. Watch on the cradle,
# fakes the unplug for $1 seconds (default 45). With "sleep" as $2 the script lets the watch suspend during the fake
# unplug, so the kernel's alarm has to wake it; otherwise it holds a wake lock throughout. It logs the musb registers (debugfs regdump) and the UDC
# state before, during and after. The UDC state stays "configured" through a fake unplug, so success is judged by the
# host giving the gadget a new address (FAddr non-zero and not the address it had before). If that has not happened
# 20 s after the end, it tries in turn:
# R1 soft_connect off/on (UDC pullup), R2 cmode 1 then 0 (mt_usb_disconnect + usb_check_connect), R3 unbind and
# rebind the configfs gadget, and logs suspends. Stops at the first that works. Log: /home/ceres/standby/fu-usb.txt. Run as root.
D=/home/ceres/standby; L=$D/fu-usb.txt; FU=/sys/devices/platform/battery/fake_unplug
U=/sys/class/udc/musb-hdrc.0.auto; C=/sys/devices/platform/mt_usb/cmode; G=$(ls -d /sys/kernel/config/usb_gadget/*)
mkdir -p $D
echo fu-usb > /sys/power/wake_lock
regs() { echo "$1 $(date +%T) udc=$(cat $U/state) usb=$(cat /sys/class/power_supply/usb/online) fu=$(cat $FU)" \
	"vusb=$(cat /sys/devices/platform/mt-pmic/LDO_VUSB_STATUS) susp=$(awk '/^success/ {print $2}' /sys/kernel/debug/suspend_stats) $(awk '/^(Power|DevCtl|MISC|FAddr) / {printf "%s=%s ", $1, $3}' /sys/kernel/debug/musb/regdump)" >> $L; }
fa() { awk '/^FAddr / {print $3}' /sys/kernel/debug/musb/regdump; }
ok() { i=0; while [ $i -lt 20 ]; do a=$(fa); [ "$a" != 00 ] && [ "$a" != "$A0" ] && return 0; sleep 1; i=$((i+1)); done
	return 1; }
echo "# start $(date)" > $L
regs before
A0=$(fa)
cp /sys/kernel/debug/musb/regdump $D/fu-usb-regs-before.txt
echo ${1:-45} > $FU
sleep 3; regs faked
[ "$2" = sleep ] && echo fu-usb > /sys/power/wake_unlock
until [ "$(cat $FU)" = 0 ]; do sleep 1; done
echo fu-usb > /sys/power/wake_lock
regs ended
cp /sys/kernel/debug/musb/regdump $D/fu-usb-regs-ended.txt
sleep 1; regs ended+1s
if ok; then regs ok-alone; else
	regs not-back
	echo disconnect > $U/soft_connect; sleep 1; echo connect > $U/soft_connect
	if ok; then regs ok-R1; else
		regs R1-failed
		echo 1 > $C; sleep 1; echo 0 > $C
		if ok; then regs ok-R2; else
			regs R2-failed
			echo "" > $G/UDC; sleep 1; echo musb-hdrc.0.auto > $G/UDC
			if ok; then regs ok-R3; else regs R3-failed; fi
		fi
	fi
fi
dmesg | grep -v 'Cable in, CHR_Type_num=1' | tail -n 40 >> $L
echo fu-usb > /sys/power/wake_unlock
true
