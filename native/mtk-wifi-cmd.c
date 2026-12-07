/*
 * Send an Android "driver" private command to the MediaTek Wi-Fi driver, as
 * Android's wpa_supplicant does (ioctl SIOCDEVPRIVATE+1, handled by
 * priv_support_driver_cmd in gen3/os/linux/gl_wext_priv.c).
 *
 *   mtk-wifi-cmd wlan0 "SETSUSPENDMODE 1"
 *
 * SETSUSPENDMODE 1 makes the firmware drop broadcast and multicast frames and
 * answer ARP itself (wlanSetSuspendMode), so the host is not woken for each
 * packet on the network. Android sends it when the screen goes off;
 * AsteroidOS's wpa_supplicant does not.
 */
#include <net/if.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

#ifndef SIOCDEVPRIVATE
#define SIOCDEVPRIVATE 0x89F0
#endif

#define PRIV_CMD_SIZE 512

struct priv_driver_cmd {
	char buf[PRIV_CMD_SIZE];
	int used_len;
	int total_len;
};

int main(int argc, char **argv)
{
	if (argc != 3) {
		fprintf(stderr, "usage: %s IF \"COMMAND\"\n", argv[0]);
		return 2;
	}
	struct priv_driver_cmd cmd = { .total_len = PRIV_CMD_SIZE };
	snprintf(cmd.buf, sizeof cmd.buf, "%s", argv[2]);
	cmd.used_len = strlen(cmd.buf) + 1;

	struct ifreq ifr = { 0 };
	snprintf(ifr.ifr_name, sizeof ifr.ifr_name, "%s", argv[1]);
	ifr.ifr_data = (void *)&cmd;

	int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
	if (fd < 0 || ioctl(fd, SIOCDEVPRIVATE + 1, &ifr) < 0) {
		perror(argv[2]);
		return 1;
	}
	if (cmd.buf[0] && strcmp(cmd.buf, argv[2]) != 0)
		printf("%s\n", cmd.buf);
	return 0;
}
