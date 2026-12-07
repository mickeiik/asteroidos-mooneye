/*
 * Read or set a Bluetooth controller's public address through the kernel's
 * management socket (what btmgmt public-addr does; the image has no btmgmt).
 *
 *   bt-public-addr                    print config info (supported/missing options)
 *   bt-public-addr XX:XX:XX:XX:XX:XX  set the public address of hci0
 *
 * The kernel stores the address and applies it at every power-on of the
 * controller, through the driver's set_bdaddr hook. A driver without that
 * hook reports no "public address" option, and the set fails.
 *
 * On mooneye (2026-12-07): supported options 0. The stock kernel's hci_stp
 * driver has no set_bdaddr, and the kernel has no module support.
 *
 * Build: mise exec -- zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -Os -static \
 *            -o images/bt-public-addr probes/bt-public-addr.c
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#define AF_BLUETOOTH_ 31
#define BTPROTO_HCI 1
#define HCI_DEV_NONE 0xffff
#define HCI_CHANNEL_CONTROL 3

#define MGMT_OP_READ_CONFIG_INFO 0x0037
#define MGMT_OP_SET_PUBLIC_ADDRESS 0x0039
#define MGMT_EV_CMD_COMPLETE 0x0001
#define MGMT_EV_CMD_STATUS 0x0002

struct sockaddr_hci {
	sa_family_t hci_family;
	unsigned short hci_dev;
	unsigned short hci_channel;
};

struct mgmt_hdr {
	uint16_t opcode;
	uint16_t index;
	uint16_t len;
} __attribute__((packed));

static int mgmt_cmd(int fd, uint16_t op, const void *param, uint16_t plen, uint8_t *reply, int *rlen)
{
	uint8_t buf[512];
	struct mgmt_hdr h = { op, 0, plen };
	memcpy(buf, &h, sizeof h);
	if (plen)
		memcpy(buf + sizeof h, param, plen);
	if (write(fd, buf, sizeof h + plen) < 0)
		return -errno;
	for (;;) {
		int n = read(fd, buf, sizeof buf);
		if (n < (int)sizeof h + 3)
			return n < 0 ? -errno : -EIO;
		struct mgmt_hdr *e = (struct mgmt_hdr *)buf;
		uint16_t ev_op = buf[6] | buf[7] << 8;
		if ((e->opcode != MGMT_EV_CMD_COMPLETE && e->opcode != MGMT_EV_CMD_STATUS) || ev_op != op)
			continue; /* some other event */
		uint8_t status = buf[8];
		*rlen = n - 9;
		if (reply && *rlen > 0)
			memcpy(reply, buf + 9, *rlen);
		return status;
	}
}

int main(int argc, char **argv)
{
	int fd = socket(AF_BLUETOOTH_, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
	struct sockaddr_hci a = { AF_BLUETOOTH_, HCI_DEV_NONE, HCI_CHANNEL_CONTROL };
	if (fd < 0 || bind(fd, (struct sockaddr *)&a, sizeof a) < 0) {
		perror("mgmt socket");
		return 1;
	}

	uint8_t r[64];
	int rlen;
	int st = mgmt_cmd(fd, MGMT_OP_READ_CONFIG_INFO, NULL, 0, r, &rlen);
	if (st != 0 || rlen < 10) {
		fprintf(stderr, "read config info: status %d\n", st);
		return 1;
	}
	uint32_t supported = r[2] | r[3] << 8 | r[4] << 16 | (uint32_t)r[5] << 24;
	uint32_t missing = r[6] | r[7] << 8 | r[8] << 16 | (uint32_t)r[9] << 24;
	printf("manufacturer %u, supported options %#x, missing options %#x (bit 1 = public address)\n",
	       r[0] | r[1] << 8, supported, missing);

	if (argc < 2)
		return 0;

	unsigned int b[6];
	if (sscanf(argv[1], "%x:%x:%x:%x:%x:%x", &b[0], &b[1], &b[2], &b[3], &b[4], &b[5]) != 6) {
		fprintf(stderr, "bad address %s\n", argv[1]);
		return 1;
	}
	uint8_t bdaddr[6]; /* little-endian on the wire */
	for (int i = 0; i < 6; i++)
		bdaddr[i] = b[5 - i];
	st = mgmt_cmd(fd, MGMT_OP_SET_PUBLIC_ADDRESS, bdaddr, 6, r, &rlen);
	printf("set public address %s: status %d%s\n", argv[1], st,
	       st == 0x0c ? " (not supported by the driver)" : st == 0x0d ? " (invalid parameters)" : "");
	return st != 0;
}
