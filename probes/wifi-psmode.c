/*
 * wifi-psmode: set the MT6630 driver's power-save mode through its own wireless-extensions handler
 * (wext_set_power in gen3/os/linux/gl_wext.c): 0 = CAM (always listening), 1 = MAX_PSP, 2 = FAST_PSP.
 * nl80211 "power save on" (wifi-pm) always gives FAST_PSP; MAX_PSP is only reachable this way.
 * Build: arm-linux-gnueabihf-gcc -O2 -static -o wifi-psmode wifi-psmode.c     Run as root: wifi-psmode wlan0 1
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <linux/wireless.h>

int main(int argc, char **argv)
{
	struct iwreq w;
	int fd;

	if (argc != 3) {
		fprintf(stderr, "usage: wifi-psmode IF 0|1|2  (CAM, MAX_PSP, FAST_PSP)\n");
		return 2;
	}
	memset(&w, 0, sizeof(w));
	strncpy(w.ifr_name, argv[1], IFNAMSIZ - 1);
	w.u.power.value = atoi(argv[2]);
	w.u.power.disabled = 0;
	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0 || ioctl(fd, SIOCSIWPOWER, &w) < 0) {
		perror("SIOCSIWPOWER");
		return 1;
	}
	close(fd);
	return 0;
}
