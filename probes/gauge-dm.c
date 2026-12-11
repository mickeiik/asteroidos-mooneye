/*
 * gauge-dm: read (never write) the bq27421 gauge's data memory blocks, to see its current thresholds and
 * calibration (for example whether currents below a deadband are ignored).
 *
 * The gauge sits at 0x55 on an I2C bus already bound to the kernel's bq27xxx driver, hence I2C_SLAVE_FORCE (needs
 * CONFIG_I2C_CHARDEV). Data memory is read through the standard block commands: BlockDataControl (0x61) = 0,
 * DataClass (0x3E) = subclass, DataBlock (0x3F) = block of 32 bytes, then 32 bytes from BlockData (0x40) and the
 * checksum from 0x60. A sealed gauge refuses this; with "unseal" the tool sends the default unseal key (the same one
 * the kernel driver sends at every boot) and seals the gauge again before it exits. Nothing else is written.
 *
 * Usage (root): gauge-dm /dev/i2c-N [unseal] SUBCLASS[:BLOCK] ...
 *               gauge-dm /dev/i2c-N write SUBCLASS:OFFSET:SIZE:VALUE ...
 * The write form changes data memory (RAM: kept until the battery is disconnected) as in TRM SLUUAC5C section 3.1:
 * unseal, SET_CFGUPDATE, per value: select the block, write the bytes (big-endian), write the new checksum, read
 * back; then EXIT_CFGUPDATE (0x0043: no OCV measurement, no resimulation of StateOfCharge) and seal again.
 * Build: zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -Os -static -o gauge-dm probes/gauge-dm.c
 */
#include <fcntl.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int fd;

/*
 * MediaTek's kernel (CONFIG_MTK_I2C_EXTENSION) adds timing and ext_flag to struct i2c_msg. Plain read()/write() on
 * i2c-dev go through i2c_master_send/recv, which leave both uninitialised on the stack, so every transfer failed.
 * I2C_RDWR copies the messages from user space as they are: zero both, as the kernel's gauge driver does (memset).
 */
struct mtk_i2c_msg {
	unsigned short addr, flags, len;
	unsigned char *buf;
	unsigned int timing, ext_flag;
};

struct mtk_rdwr {
	struct mtk_i2c_msg *msgs;
	unsigned int nmsgs;
};

static void ms(int n)
{
	struct timespec t = { n / 1000, (n % 1000) * 1000000L };

	nanosleep(&t, NULL);
}

static int xfer(struct mtk_i2c_msg *m, int n)
{
	struct mtk_rdwr d = { m, n };

	return ioctl(fd, I2C_RDWR, &d) == n ? 0 : -1;
}

static int wr(const unsigned char *b, int n)
{
	struct mtk_i2c_msg m = { 0x55, 0, n, (unsigned char *)b, 0, 0 };

	return xfer(&m, 1);
}

/* The MediaTek controller moves at most 8 bytes per message without DMA: longer reads go in 8-byte pieces. */
static int rd(unsigned char reg, unsigned char *b, int n)
{
	for (; n > 0; reg += 8, b += 8, n -= 8) {
		struct mtk_i2c_msg m[2] = { { 0x55, 0, 1, &reg, 0, 0 }, { 0x55, I2C_M_RD, n > 8 ? 8 : n, b, 0, 0 } };

		if (xfer(m, 2))
			return -1;
	}
	return 0;
}

static int ctrl(unsigned short sub)
{
	unsigned char b[3] = { 0x00, sub & 0xff, sub >> 8 };

	return wr(b, 3);
}

static int status(void)
{
	unsigned char b[2];

	if (ctrl(0x0000))
		return -1;
	ms(5);
	if (rd(0x00, b, 2))
		return -1;
	return b[0] | b[1] << 8;
}

static int sealed(void)
{
	int s = status();

	return s < 0 ? -1 : !!(s & (1 << 13));
}

static int flags(void)
{
	unsigned char b[2];

	return rd(0x06, b, 2) ? -1 : (b[0] | b[1] << 8);
}

static int select_block(int sub, int blk, unsigned char *d, unsigned char *ck)
{
	unsigned char b[2];

	b[0] = 0x61; b[1] = 0x00; wr(b, 2); ms(5);
	b[0] = 0x3e; b[1] = sub; wr(b, 2); ms(5);
	b[0] = 0x3f; b[1] = blk; wr(b, 2); ms(10);
	return rd(0x40, d, 32) || rd(0x60, ck, 1) ? -1 : 0;
}

static unsigned char cksum(const unsigned char *d)
{
	unsigned sum = 0;
	int j;

	for (j = 0; j < 32; j++)
		sum += d[j];
	return 255 - (sum & 0xff);
}

static int do_write(int argc, char **argv)
{
	int i, n, ok = 1, was_sealed = sealed();

	if (was_sealed == 1) {
		ctrl(0x8000); ms(5); ctrl(0x8000); ms(100);
		if (sealed() != 0) {
			printf("unseal failed\n");
			return 1;
		}
	}
	ctrl(0x0013);
	for (n = 0; n < 100 && !(flags() & 0x10); n++)
		ms(20);
	if (!(flags() & 0x10)) {
		printf("CONFIG UPDATE mode not entered\n");
		ok = 0;
		goto out;
	}
	for (i = 0; i < argc; i++) {
		unsigned sub, off, size, j;
		long val;
		unsigned char d[32], d2[32], ck, nb[2];

		if (sscanf(argv[i], "%u:%u:%u:%li", &sub, &off, &size, &val) != 4 || size < 1 || size > 2) {
			printf("bad spec %s\n", argv[i]);
			ok = 0;
			continue;
		}
		if (select_block(sub, off / 32, d, &ck) || ck != cksum(d)) {
			printf("subclass %u: read failed\n", sub);
			ok = 0;
			continue;
		}
		printf("subclass %u offset %u: old", sub, off);
		for (j = 0; j < size; j++)
			printf(" %02x", d[off % 32 + j]);
		for (j = 0; j < size; j++)
			d[off % 32 + j] = (val >> (8 * (size - 1 - j))) & 0xff;
		for (j = 0; j < size; j++) {
			nb[0] = 0x40 + off % 32 + j;
			nb[1] = d[off % 32 + j];
			wr(nb, 2);
			ms(5);
		}
		nb[0] = 0x60; nb[1] = cksum(d); wr(nb, 2); ms(50);
		if (select_block(sub, off / 32, d2, &ck) || memcmp(d, d2, 32)) {
			printf(" -> readback differs\n");
			ok = 0;
		} else {
			printf(" -> new");
			for (j = 0; j < size; j++)
				printf(" %02x", d2[off % 32 + j]);
			printf("\n");
		}
	}
out:
	ctrl(0x0043);
	for (n = 0; n < 100 && (flags() & 0x10); n++)
		ms(20);
	printf("config update exited=%d\n", !(flags() & 0x10));
	if (was_sealed == 1) {
		ctrl(0x0020);
		ms(100);
		printf("sealed again=%d\n", sealed() == 1);
	}
	printf("control_status=0x%04x\n", status());
	return ok ? 0 : 1;
}

int main(int argc, char **argv)
{
	int i = 2, unsealed_here = 0, s;

	if (argc < 3) {
		fprintf(stderr, "usage: %s /dev/i2c-N [unseal] SUBCLASS[:BLOCK] ...\n"
				"       %s /dev/i2c-N write SUBCLASS:OFFSET:SIZE:VALUE ...\n", argv[0], argv[0]);
		return 2;
	}
	fd = open(argv[1], O_RDWR);
	if (fd < 0 || ioctl(fd, I2C_SLAVE_FORCE, 0x55) < 0) {
		perror(argv[1]);
		return 1;
	}
	s = status();
	printf("control_status=0x%04x sealed=%d\n", s, s < 0 ? -1 : !!(s & (1 << 13)));
	if (!strcmp(argv[2], "write"))
		return do_write(argc - 3, argv + 3);
	if (!strcmp(argv[i], "unseal")) {
		i++;
		if (sealed() == 1) {
			ctrl(0x8000);
			ms(5);
			ctrl(0x8000);
			ms(100);
			unsealed_here = 1;
			printf("unsealed=%d\n", sealed() == 0);
		}
	}
	for (; i < argc; i++) {
		unsigned char b[2], d[32], ck;
		unsigned sum = 0;
		int sub = atoi(argv[i]), blk = 0, j;
		char *c = strchr(argv[i], ':');

		if (c)
			blk = atoi(c + 1);
		b[0] = 0x61; b[1] = 0x00; wr(b, 2); ms(5);
		b[0] = 0x3e; b[1] = sub; wr(b, 2); ms(5);
		b[0] = 0x3f; b[1] = blk; wr(b, 2); ms(10);
		if (rd(0x40, d, 32) || rd(0x60, &ck, 1)) {
			printf("subclass %d block %d: read failed\n", sub, blk);
			continue;
		}
		for (j = 0; j < 32; j++)
			sum += d[j];
		printf("subclass %3d block %d %s:", sub, blk, (unsigned char)(255 - (sum & 0xff)) == ck ? "ok " : "BAD");
		for (j = 0; j < 32; j++)
			printf(" %02x", d[j]);
		printf("\n");
	}
	if (unsealed_here) {
		ctrl(0x0020);
		ms(100);
		printf("sealed again=%d\n", sealed() == 1);
	}
	return 0;
}
