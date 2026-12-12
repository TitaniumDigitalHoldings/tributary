/* SPDX-License-Identifier: Apache-2.0 */
/*
 * flood: writes COUNT short messages to a path as fast as it can, at
 * real-time priority PRIORITY, and says how each write ended. Used in
 * docs/CODELAB.md to fill /dev/handoff's ring.
 *
 *   qcc -Vgcc_ntox86_64 -Wall -Wextra -o flood flood.c
 *   ./flood /dev/handoff 20 60
 *
 * The calls that only print to the terminal are not checked (RULEBOOK.md
 * 4.9): their failure changes nothing this example shows.
 */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    struct sched_param param;
    int count;
    int accepted = 0;
    int refused = 0;
    int fd;
    int i;

    if (argc != 4) {
        fprintf(stderr, "usage: %s <path> <count> <priority>\n", argv[0]);
        return EXIT_FAILURE;
    }
    count = atoi(argv[2]);
    param.sched_priority = atoi(argv[3]);
    if (pthread_setschedparam(pthread_self(), SCHED_FIFO, &param) != 0) {
        fprintf(stderr, "flood: cannot set priority %d\n", param.sched_priority);
        return EXIT_FAILURE;
    }
    fd = open(argv[1], O_WRONLY);
    if (fd < 0) {
        perror("flood: open");
        return EXIT_FAILURE;
    }
    for (i = 0; i < count; ++i) {
        char text[32];
        int n = snprintf(text, sizeof(text), "message %d", i);

        if (write(fd, text, (size_t)n) == n) {
            ++accepted;
        } else if (errno == EAGAIN) {
            ++refused;
        } else {
            perror("flood: write");
            break;
        }
    }
    close(fd);
    printf("flood (pid %d): %d accepted, %d refused with EAGAIN\n", (int)getpid(), accepted,
           refused);
    return EXIT_SUCCESS;
}
