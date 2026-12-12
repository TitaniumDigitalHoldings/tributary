/* SPDX-License-Identifier: Apache-2.0 */
/*
 * cpu_hog: keeps one CPU busy for SECONDS seconds without making kernel
 * calls in its loop, as background load for the kernel traces
 * (scripts/trace.sh). A shell busy loop is no good for this: QNX's sh makes
 * a kernel call on every pass and floods the trace.
 *
 *   cpu_hog <seconds>
 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

int main(int argc, char **argv)
{
    struct timespec start;
    struct timespec now;
    volatile unsigned long spin = 0;
    long seconds;

    if (argc != 2) {
        (void)fprintf(stderr, "usage: %s <seconds>\n", argv[0]);
        return EXIT_FAILURE;
    }
    seconds = strtol(argv[1], NULL, 10);
    (void)clock_gettime(CLOCK_MONOTONIC, &start);
    do {
        unsigned long i;

        for (i = 0; i < 10000000UL; ++i) {
            spin = spin + i;
        }
        (void)clock_gettime(CLOCK_MONOTONIC, &now);
    } while (now.tv_sec - start.tv_sec < seconds);
    return EXIT_SUCCESS;
}
