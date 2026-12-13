/*
 * currlog: sample the battery current with little bias from the sampling itself.
 *
 * The bq27421 gauge's AverageCurrent (current_now) is a 1-second average. A plain loop or an SSH read samples
 * only moments when the watch is awake. currlog instead wakes the watch with an alarm timer (CLOCK_BOOTTIME_ALARM,
 * fires through suspend) every INTERVAL seconds and reads current_now right away, so the value covers the second
 * before the wake: whatever the watch was doing, mostly asleep. EPOLLWAKEUP keeps the system awake from the timer
 * expiry until the read is done. Each line: boottime, awake time (CLOCK_MONOTONIC), current (mA, negative =
 * discharge), voltage (mV), charge (mAh), successful suspends, and "hold" when the kernel's alarmtimer wakeup
 * source fired since the last sample. alarmtimer refuses a suspend attempt that comes less than 2 s before a
 * pending alarm and keeps the system awake 2 s instead; with frequent wakes, that often happens just before our
 * own alarm, and the 1 s window read then shows the watch awake because of the sampling. Those samples are left
 * out of the clean mean. The last lines have the means and their standard errors.
 *
 * Build: mise exec -- zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -O2 -s -static -o currlog currlog.c -lm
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

/* active_count of one wakeup source, from /sys/kernel/debug/wakeup_sources */
static long ws_count(const char *name)
{
	char buf[512];
	FILE *f = fopen("/sys/kernel/debug/wakeup_sources", "r");
	long v = -1;

	if (!f)
		return -1;
	while (fgets(buf, sizeof(buf), f))
		if (!strncmp(buf, name, strlen(name)) && (buf[strlen(name)] == ' ' || buf[strlen(name)] == '\t')) {
			v = strtol(buf + strlen(name), NULL, 10);
			break;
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
	double sum = 0, sum2 = 0, csum = 0, csum2 = 0;
	int tfd, ep, n = 0, nc = 0;
	long holds = ws_count("alarmtimer");

	tfd = timerfd_create(CLOCK_BOOTTIME_ALARM, 0);
	ep = epoll_create1(0);
	if (tfd < 0 || ep < 0 || epoll_ctl(ep, EPOLL_CTL_ADD, tfd, &ev) < 0 ||
	    timerfd_settime(tfd, 0, &its, NULL) < 0) {
		fprintf(stderr, "currlog: %s (needs root: CAP_WAKE_ALARM, CAP_BLOCK_SUSPEND)\n", strerror(errno));
		return 1;
	}
	/*
	 * CURRLOG_RELEASE=name: release the caller's kernel wake lock of that name now that the alarm is armed. A
	 * script that released its lock itself before starting currlog could be suspended in between, before any
	 * alarm existed, and then slept until some unrelated wake (30 min on 2026-12-13, blelat-ab.sh lat4-2).
	 */
	if (getenv("CURRLOG_RELEASE")) {
		FILE *w = fopen("/sys/power/wake_unlock", "w");

		if (w) {
			fputs(getenv("CURRLOG_RELEASE"), w);
			fclose(w);
		}
	}
	printf("# boottime_s awake_s current_mA voltage_mV charge_mAh suspends [hold]\n");
	while (n < count) {
		uint64_t ticks;
		long ua, uv, uah, susp, h;
		int hold;

		if (epoll_wait(ep, &ev, 1, -1) < 1)
			continue;
		ua = read_long(GAUGE "current_now", NULL);	/* first: closest to the wake */
		if (read(tfd, &ticks, sizeof(ticks)) != sizeof(ticks))
			continue;
		uv = read_long(GAUGE "voltage_now", NULL);
		uah = read_long(GAUGE "charge_now", NULL);
		susp = read_long("/sys/kernel/debug/suspend_stats", "success:");
		h = ws_count("alarmtimer");
		hold = h != holds;
		holds = h;
		printf("%.3f %.3f %.1f %.1f %.1f %ld%s\n", now(CLOCK_BOOTTIME), now(CLOCK_MONOTONIC),
		       ua / 1000.0, uv / 1000.0, uah / 1000.0, susp, hold ? " hold" : "");
		fflush(stdout);
		sum += ua / 1000.0;
		sum2 += (ua / 1000.0) * (ua / 1000.0);
		n++;
		if (!hold) {
			csum += ua / 1000.0;
			csum2 += (ua / 1000.0) * (ua / 1000.0);
			nc++;
		}
	}
	{
		double mean = sum / n, var = n > 1 ? (sum2 - n * mean * mean) / (n - 1) : 0;

		printf("# n=%d mean_mA=%.2f stderr_mA=%.2f\n", n, mean, sqrt(var / n));
		mean = nc ? csum / nc : 0;
		var = nc > 1 ? (csum2 - nc * mean * mean) / (nc - 1) : 0;
		printf("# clean n=%d mean_mA=%.2f stderr_mA=%.2f\n", nc, mean, nc ? sqrt(var / nc) : 0);
	}
	/*
	 * CURRLOG_HOLD=name: before exiting (still awake through EPOLLWAKEUP), take a 10 s kernel wake lock of that name,
	 * so the calling script runs its next command before the watch suspends again; the script takes its own lock
	 * and releases this one. Without it, a script that runs between currlog calls is frozen at the next suspend
	 * until some unrelated wake.
	 */
	if (getenv("CURRLOG_HOLD")) {
		FILE *w = fopen("/sys/power/wake_lock", "w");

		if (w) {
			fprintf(w, "%s 10000000000", getenv("CURRLOG_HOLD"));
			fclose(w);
		}
	}
	return 0;
}
