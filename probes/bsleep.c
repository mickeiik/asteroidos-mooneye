/*
 * bsleep SECONDS: sleep SECONDS of wall time, counting time the watch spends suspended (CLOCK_BOOTTIME), without
 * waking it: returns at the first resume after the deadline. A shell `sleep` counts only awake time, and a polling
 * loop (`while [ $(date +%s) -lt $end ]; do sleep 1; done`) runs at every wake and shows up in traces.
 *
 * Build: zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -Os -static -o bsleep probes/bsleep.c
 */
#include <errno.h>
#include <stdlib.h>
#include <time.h>

int main(int argc, char **argv)
{
	struct timespec t;

	if (argc < 2)
		return 2;
	clock_gettime(CLOCK_BOOTTIME, &t);
	t.tv_sec += atol(argv[1]);
	while (clock_nanosleep(CLOCK_BOOTTIME, TIMER_ABSTIME, &t, NULL) == EINTR)
		;
	return 0;
}
