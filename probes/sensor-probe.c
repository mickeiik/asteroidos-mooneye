/*
 * Talk to the Android sensors HAL (CyWee on mooneye) through libhybris, the
 * same way sensorfw does, and print raw events with their version field.
 *
 *   sensor-probe                 list sensors (handle, type, name)
 *   sensor-probe HANDLE SECONDS  enable one sensor and print its events
 *
 * Stop sensorfwd first: the HAL serves one client.
 *
 * The structures below are the 32-bit layouts from Android 8's
 * hardware/libhardware/include/hardware/{hardware,sensors}.h.
 * Linked against glibc; libhardware.so.2 (libhybris) is dlopen()ed.
 *
 * Build: mise exec -- zig cc -target arm-linux-gnueabihf.2.31 -mcpu=cortex_a7 -O2 \
 *            -o images/sensor-probe probes/sensor-probe.c -ldl
 */
#include <dlfcn.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

struct hw_module_t;
struct hw_device_t;

struct hw_module_methods_t {
	int (*open)(const struct hw_module_t *module, const char *id, struct hw_device_t **device);
};

struct hw_module_t {
	uint32_t tag;
	uint16_t module_api_version;
	uint16_t hal_api_version;
	const char *id;
	const char *name;
	const char *author;
	struct hw_module_methods_t *methods;
	void *dso;
	uint32_t reserved[32 - 7];
};

struct hw_device_t {
	uint32_t tag;
	uint32_t version;
	struct hw_module_t *module;
	uint32_t reserved[12];
	int (*close)(struct hw_device_t *device);
};

struct sensor_t {
	const char *name;
	const char *vendor;
	int version;
	int handle;
	int type;
	float maxRange;
	float resolution;
	float power;
	int32_t minDelay;
	uint32_t fifoReservedEventCount;
	uint32_t fifoMaxEventCount;
	const char *stringType;
	const char *requiredPermission;
	int32_t maxDelay;
	uint32_t flags;
	void *reserved[2];
};

struct sensors_module_t {
	struct hw_module_t common;
	int (*get_sensors_list)(struct sensors_module_t *module, struct sensor_t const **list);
	int (*set_operation_mode)(unsigned int mode);
};

typedef struct {
	int32_t version;
	int32_t sensor;
	int32_t type;
	int32_t reserved0;
	int64_t timestamp;
	union {
		float data[16];
		uint64_t step_counter;
	};
	uint32_t flags;
	uint32_t reserved1[3];
} sensors_event_t;

struct sensors_poll_device_1 {
	struct hw_device_t common;
	int (*activate)(struct sensors_poll_device_1 *dev, int handle, int enabled);
	int (*setDelay)(struct sensors_poll_device_1 *dev, int handle, int64_t period_ns);
	int (*poll)(struct sensors_poll_device_1 *dev, sensors_event_t *data, int count);
	int (*batch)(struct sensors_poll_device_1 *dev, int handle, int flags, int64_t period_ns,
		     int64_t timeout);
	int (*flush)(struct sensors_poll_device_1 *dev, int handle);
	void *reserved[8];
};

_Static_assert(sizeof(sensors_event_t) == 104, "sensors_event_t must be 104 bytes");

/* poll() blocks while no event comes, so the time limit is a SIGALRM. */
static struct sensors_poll_device_1 *g_dev;
static int g_handle;
static unsigned long g_counts[256];

static void stop(int sig)
{
	(void)sig;
	if (g_dev)
		g_dev->activate(g_dev, g_handle, 0);
	for (int h = 0; h < 256; h++)
		if (g_counts[h])
			printf("events from handle %d: %lu\n", h, g_counts[h]);
	fflush(stdout);
	_exit(0);
}

int main(int argc, char **argv)
{
	void *lib = dlopen("libhardware.so.2", RTLD_NOW);
	if (!lib) {
		fprintf(stderr, "dlopen: %s\n", dlerror());
		return 1;
	}
	int (*hw_get_module)(const char *, const struct hw_module_t **) = dlsym(lib, "hw_get_module");
	const struct hw_module_t *mod;
	if (!hw_get_module || hw_get_module("sensors", &mod) != 0) {
		fprintf(stderr, "hw_get_module(sensors) failed\n");
		return 1;
	}
	struct sensors_module_t *sm = (struct sensors_module_t *)mod;
	struct sensor_t const *list;
	int n = sm->get_sensors_list(sm, &list);

	if (argc < 3) {
		for (int i = 0; i < n; i++)
			printf("%3d  type %-9d %s\n", list[i].handle, list[i].type, list[i].name);
		return 0;
	}

	int handle = atoi(argv[1]);
	int seconds = atoi(argv[2]);
	struct hw_device_t *dev0;
	if (mod->methods->open(mod, "poll", &dev0) != 0) {
		fprintf(stderr, "open poll device failed\n");
		return 1;
	}
	struct sensors_poll_device_1 *dev = (struct sensors_poll_device_1 *)dev0;
	printf("poll device version %#x\n", dev0->version);
	if (dev0->version >= 0x1000001 && dev->batch)
		printf("batch -> %d\n", dev->batch(dev, handle, 0, 200000000LL, 0));
	else
		printf("setDelay -> %d\n", dev->setDelay(dev, handle, 200000000LL));
	printf("activate -> %d\n", dev->activate(dev, handle, 1));
	fflush(stdout);

	g_dev = dev;
	g_handle = handle;
	signal(SIGALRM, stop);
	signal(SIGINT, stop);
	signal(SIGTERM, stop);
	alarm(seconds);

	/* Print the first 5 events of each handle, then only count. */
	sensors_event_t ev[16];
	for (;;) {
		int got = dev->poll(dev, ev, 16);
		for (int i = 0; i < got; i++) {
			int h = ev[i].sensor & 0xff;
			if (g_counts[h]++ < 5)
				printf("v=%d sensor=%d type=%d ts=%lld data=%.3f %.3f %.3f step=%llu\n",
				       ev[i].version, ev[i].sensor, ev[i].type, (long long)ev[i].timestamp,
				       ev[i].data[0], ev[i].data[1], ev[i].data[2],
				       (unsigned long long)ev[i].step_counter);
		}
		fflush(stdout);
	}
}
