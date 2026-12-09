/*
 * Read MT6630 Wi-Fi chip registers in a range, through the FWREAD private command of the debug kernel
 * (kernel-patches/debug/0005), one ioctl per word; prints the non-zero ones. About 1 ms per read.
 *
 *   fwscan 0x60000000 0x60400000 0x40
 *
 * Build: zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -Os -static -o fwscan probes/fwscan.c
 */
#include <net/if.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
struct cmd { char buf[512]; int used_len, total_len; };
int main(int argc, char **argv)
{
	unsigned long a = strtoul(argv[1], 0, 0), end = strtoul(argv[2], 0, 0), step = strtoul(argv[3], 0, 0);
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	for (; a < end; a += step) {
		struct cmd c = { .total_len = 512 };
		struct ifreq ifr = { 0 };
		snprintf(c.buf, sizeof c.buf, "FWREAD 0x%08lx", a);
		c.used_len = strlen(c.buf) + 1;
		strcpy(ifr.ifr_name, "wlan0");
		ifr.ifr_data = (void *)&c;
		if (ioctl(fd, SIOCDEVPRIVATE + 1, &ifr) < 0) { perror("ioctl"); return 1; }
		unsigned long ad, v, st;
		if (sscanf(c.buf, "%lx %lx %lx", &ad, &v, &st) == 3 && (v || st))
			printf("%08lx %08lx%s\n", ad, v, st ? " ERR" : "");
	}
	return 0;
}
