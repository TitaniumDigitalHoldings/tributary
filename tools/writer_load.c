/* SPDX-License-Identifier: Apache-2.0 */
/*
 * writer_load: a high-priority writer for the kernel-trace evidence. It
 * stands in for a control loop that reports to ROS 2 through /dev/ros2:
 * it writes COUNT messages, one every PERIOD_MS milliseconds, at real-time
 * priority PRIORITY, and counts how each write ended. It prints no timings;
 * the kernel trace shows what the thread waited on (scripts/trace.sh).
 *
 *   writer_load <path> <count> <period_ms> <priority>
 */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    struct sched_param param;
    struct timespec period;
    long count;
    long period_ms;
    long accepted = 0;
    long refused = 0;
    long other = 0;
    long i;
    int fd;

    if (argc != 5) {
        (void)fprintf(stderr, "usage: %s <path> <count> <period_ms> <priority>\n", argv[0]);
        return EXIT_FAILURE;
    }
    count = strtol(argv[2], NULL, 10);
    period_ms = strtol(argv[3], NULL, 10);
    param.sched_priority = (int)strtol(argv[4], NULL, 10);
    if (count <= 0 || period_ms < 0 || period_ms > 10000 ||
        pthread_setschedparam(pthread_self(), SCHED_FIFO, &param) != 0) {
        (void)fprintf(stderr, "writer_load: bad arguments or priority\n");
        return EXIT_FAILURE;
    }
    fd = open(argv[1], O_WRONLY);
    if (fd < 0) {
        (void)fprintf(stderr, "writer_load: open %s: %s\n", argv[1], strerror(errno));
        return EXIT_FAILURE;
    }
    period.tv_sec = (time_t)(period_ms / 1000);
    period.tv_nsec = (period_ms % 1000) * 1000000L;
    for (i = 0; i < count; ++i) {
        char text[64];
        int n = snprintf(text, sizeof(text), "joint state %ld", i);

        if (write(fd, text, (size_t)n) == n) {
            ++accepted;
        } else if (errno == EAGAIN) {
            ++refused;
        } else {
            ++other;
        }
        (void)nanosleep(&period, NULL);
    }
    (void)close(fd);
    (void)printf("writer_load (pid %d): %ld writes: %ld accepted, %ld refused with EAGAIN, "
                 "%ld other errors\n",
                 (int)getpid(), count, accepted, refused, other);
    return other == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
