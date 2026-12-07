/*
 * Push the 512-byte Wi-Fi NVRAM record (MAC address, country code, TX power
 * calibration) into the MT6630 driver, as Android's MediaTek stack does.
 *
 * The driver copies it at power-on (glLoadNvram in gen3/os/linux/gl_init.c),
 * so this must run before "echo 1 > /dev/wmtWifi". Without it the driver logs
 * "load manufacture data fail" and makes up a new MAC address at every boot.
 *
 * Usage: wmt-wifi-nvram /usr/share/mooneye/WIFI
 */
#include <fcntl.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* drivers/misc/mediatek/connectivity/wlan/wmt_chrdev_wifi.c */
#define WIFI_IOCTL_MAGIC 'k'
#define WIFI_IOCTL_SET_NVRAM _IOW(WIFI_IOCTL_MAGIC, 0x1a, int)
#define NVRAM_SIZE 512

int main(int argc, char **argv)
{
	unsigned char buf[NVRAM_SIZE];
	int in, dev;
	ssize_t got;

	if (argc != 2) {
		fprintf(stderr, "usage: %s NVRAM_FILE\n", argv[0]);
		return 2;
	}
	in = open(argv[1], O_RDONLY);
	if (in < 0) {
		perror(argv[1]);
		return 1;
	}
	got = read(in, buf, sizeof(buf));
	close(in);
	if (got != NVRAM_SIZE) {
		fprintf(stderr, "%s: read %zd bytes, need %d\n", argv[1], got, NVRAM_SIZE);
		return 1;
	}
	dev = open("/dev/wmtWifi", O_RDWR);
	if (dev < 0) {
		perror("/dev/wmtWifi");
		return 1;
	}
	if (ioctl(dev, WIFI_IOCTL_SET_NVRAM, buf) != 0) {
		perror("WIFI_IOCTL_SET_NVRAM");
		close(dev);
		return 1;
	}
	close(dev);
	printf("nvram set, mac %02x:%02x:%02x:%02x:%02x:%02x\n",
	       buf[4], buf[5], buf[6], buf[7], buf[8], buf[9]);
	return 0;
}
