/*
 * LD_PRELOAD stub for Android's servicemanager and hwservicemanager.
 *
 * This kernel boots with selinux=0, so the managers cannot read their own
 * context and abort ("Failed to acquire hwservicemanager context"). Other
 * AsteroidOS ports preload hybris' libselinux_stubs.so for this; the mooneye
 * image does not ship it, so this is a minimal one covering exactly the
 * functions the two binaries import from libselinux. Loading the
 * service_contexts files stays with the real libselinux.
 *
 * Built as a bionic-loadable shared object with no libc dependency:
 * contexts are static strings and freecon() does nothing.
 *
 * Used by overlay/init.rc:
 *   setenv LD_PRELOAD /usr/libexec/hal-droid/system/lib/libselinux_stubs.so
 *
 * Built by tools/build-rootfs.sh with zig, no libc:
 *   zig cc -target arm-linux-musleabi -mcpu=cortex_a7 -Os -shared -fPIC -nostdlib
 *
 * hwservicemanager and servicemanager run with it (and the stock
 * *service_contexts files at /). vndservicemanager still aborts. The audio HAL
 * needs servicemanager; the sensors HAL works without either.
 */

typedef char *security_context_t;
typedef int pid_t;

static char context[] = "u:r:init:s0";

int getcon(security_context_t *con)
{
	*con = context;
	return 0;
}

int getpidcon(pid_t pid, security_context_t *con)
{
	(void)pid;
	*con = context;
	return 0;
}

void freecon(security_context_t con)
{
	(void)con;
}

/* 0 means "allowed". With selinux=0 the kernel enforces nothing either. */
int selinux_check_access(const char *scon, const char *tcon, const char *tclass,
			 const char *perm, void *auditdata)
{
	(void)scon; (void)tcon; (void)tclass; (void)perm; (void)auditdata;
	return 0;
}

/* 1 means "opened in fallback mode": no status page, which is right here. */
int selinux_status_open(int fallback)
{
	(void)fallback;
	return 1;
}

/* 0 means "no policy change since the last call". */
int selinux_status_updated(void)
{
	return 0;
}
