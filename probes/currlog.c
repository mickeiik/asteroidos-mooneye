/*
 * currlog: sample the battery current with little bias from the sampling itself.
 *
 * The bq27421 gauge's AverageCurrent (current_now) is a 1-second average. A plain loop or an SSH read samples
 * only moments when the watch is awake. currlog instead wakes the watch with an alarm timer (CLOCK_BOOTTIME_ALARM,
 * fires through suspend) every INTERVAL seconds and reads current_now right away, so the value covers the second
 * before the wake: whatever the watch was doing, mostly asleep. EPOLLWAKEUP keeps the system awake from the timer
 * expiry until the read is done. Each line: boottime, awake time (CLOCK_MONOTONIC), current (mA, negative =
 * discharge), voltage (mV), charge (mAh), successful suspends. The last line has the mean and its standard error.
 *
 * Build: arm-linux-gnueabihf-gcc -O2 -static -o currlog currlog.c
 * Run as root:  currlog INTERVAL_S COUNT > log   (e.g. systemd-run --unit=currlog currlog 20 45 ...)
 */
#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>

#define GAUGE "/sys/class/power_supply/bq27421-0/"

static long read_long(const char *path, const char *key)
{
	char buf[4096];
	FILE *f = fopen(path, "r");
	long v = -1;

	if (!f)
		return -1;
	if (!key) {
		if (fscanf(f, "%ld", &v) != 1)
			v = -1;
	} else {
		while (fgets(buf, sizeof(buf), f))
			if (!strncmp(buf, key, strlen(key))) {
				v = strtol(buf + strlen(key), NULL, 10);
				break;
			}
	}
	fclose(f);
	return v;
}

static double now(clockid_t c)
{
	struct timespec ts;

	clock_gettime(c, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
	int interval = argc > 1 ? atoi(argv[1]) : 20, count = argc > 2 ? atoi(argv[2]) : 45;
	struct itimerspec its = { { interval, 0 }, { interval, 0 } };
	struct epoll_event ev = { .events = EPOLLIN | EPOLLWAKEUP };
	double sum = 0, sum2 = 0;
	int tfd, ep, n = 0;

	tfd = timerfd_create(CLOCK_BOOTTIME_ALARM, 0);
	ep = epoll_create1(0);
	if (tfd < 0 || ep < 0 || epoll_ctl(ep, EPOLL_CTL_ADD, tfd, &ev) < 0 ||
	    timerfd_settime(tfd, 0, &its, NULL) < 0) {
		fprintf(stderr, "currlog: %s (needs root: CAP_WAKE_ALARM, CAP_BLOCK_SUSPEND)\n", strerror(errno));
		return 1;
	}
	printf("# boottime_s awake_s current_mA voltage_mV charge_mAh suspends\n");
	while (n < count) {
		uint64_t ticks;
		long ua, uv, uah, susp;

		if (epoll_wait(ep, &ev, 1, -1) < 1)
			continue;
		ua = read_long(GAUGE "current_now", NULL);	/* first: closest to the wake */
		if (read(tfd, &ticks, sizeof(ticks)) != sizeof(ticks))
			continue;
		uv = read_long(GAUGE "voltage_now", NULL);
		uah = read_long(GAUGE "charge_now", NULL);
		susp = read_long("/sys/kernel/debug/suspend_stats", "success:");
		printf("%.3f %.3f %.1f %.1f %.1f %ld\n", now(CLOCK_BOOTTIME), now(CLOCK_MONOTONIC),
		       ua / 1000.0, uv / 1000.0, uah / 1000.0, susp);
		fflush(stdout);
		sum += ua / 1000.0;
		sum2 += (ua / 1000.0) * (ua / 1000.0);
		n++;
	}
	{
		double mean = sum / n, var = n > 1 ? (sum2 - n * mean * mean) / (n - 1) : 0;

		printf("# n=%d mean_mA=%.2f stderr_mA=%.2f\n", n, mean, sqrt(var / n));
	}
	return 0;
}
