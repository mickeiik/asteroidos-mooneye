// keepalive-wake.cpp (probes/): does a user-session program get woken from suspend on time through nemo-keepalive's
// BackgroundActivity (libkeepalive → dsme's iphb), the way asteroid-launcher's low-battery reminder is? It asks
// for a wakeup N times in a row, each between MIN and MAX seconds away, and at each one prints the boottime clock,
// the time since the last one and how much of it the watch spent suspended (boottime minus monotonic: monotonic
// stops in suspend). It stays awake 1 s in the running state each time, like a short job.
//
// Build (src/sensorlogd-src from tools/build-sensorlogd.sh, plus the feed's libkeepalive-dev in dl/x and the
// watch's /usr/lib/libkeepalive.so.1 in watch/lib):
//   H=src/sensorlogd-src; X=$H/dl/x/usr/include; W=$H/watch/lib
//   T=src/toolchain/arm-gnu-toolchain-15.2.rel1-x86_64-arm-none-linux-gnueabihf/bin/arm-none-linux-gnueabihf-
//   ${T}g++ -std=gnu++17 -O2 -march=armv7ve -mfpu=neon -mfloat-abi=hard -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64 \
//     -I$X -I$X/QtCore -o images/build/keepalive-wake probes/keepalive-wake.cpp -no-pie -s -Wl,--as-needed \
//     -Wl,--dynamic-linker=/usr/lib/ld-linux-armhf.so.3 $W/libkeepalive.so.1 $W/libQt6Core.so.6 \
//     -Wl,--allow-shlib-undefined
// Run as ceres (system bus; no root needed): keepalive-wake [N=6] [MIN=60] [MAX=75]
#include <QCoreApplication>
#include <QTimer>
#include <keepalive/backgroundactivity.h>
#include <cstdio>
#include <cstdlib>
#include <ctime>

static double clk(clockid_t c)
{
    timespec t;
    clock_gettime(c, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    const int n = argc > 1 ? atoi(argv[1]) : 6;
    const int lo = argc > 2 ? atoi(argv[2]) : 60;
    const int hi = argc > 3 ? atoi(argv[3]) : 75;
    BackgroundActivity activity;
    int i = 0;
    double lastBoot = clk(CLOCK_BOOTTIME), lastMono = clk(CLOCK_MONOTONIC);
    printf("# n=%d range=%d-%d s\n# i boottime_s since_last_s suspended_s\n", n, lo, hi);
    fflush(stdout);
    QObject::connect(&activity, &BackgroundActivity::running, [&]() {
        const double boot = clk(CLOCK_BOOTTIME), mono = clk(CLOCK_MONOTONIC);
        printf("%d %.3f %.3f %.3f\n", ++i, boot, boot - lastBoot, (boot - lastBoot) - (mono - lastMono));
        fflush(stdout);
        if (i >= n) {
            activity.stop();
            app.quit();
            return;
        }
        QTimer::singleShot(1000, [&]() {
            lastBoot = clk(CLOCK_BOOTTIME);
            lastMono = clk(CLOCK_MONOTONIC);
            activity.wait(lo, hi);
        });
    });
    activity.wait(lo, hi);
    return app.exec();
}
