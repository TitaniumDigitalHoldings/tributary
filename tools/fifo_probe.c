/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Probes how a FIFO behaves when a non-blocking writer fills it, to explain
 * the Client's SerialComm.FatigueTest result on QNX. POSIX says a write of at
 * most PIPE_BUF bytes is all-or-nothing: with no room it must fail with
 * EAGAIN instead of writing part of the data.
 */
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void)
{
    const char *path = "/tmp/fifo_probe";
    static unsigned char buf[1500];
    long pipe_buf;
    size_t sizes[] = {1, 100, 513, 1000, 1500};
    size_t s;

    (void)unlink(path);
    if (mkfifo(path, S_IRUSR | S_IWUSR) != 0) {
        perror("mkfifo");
        return 1;
    }
    for (s = 0; s < sizeof(sizes) / sizeof(sizes[0]); ++s) {
        int fd = open(path, O_RDWR | O_NONBLOCK);
        size_t total = 0;
        unsigned short_writes = 0;
        ssize_t n;

        if (fd < 0) {
            perror("open");
            return 1;
        }
        pipe_buf = fpathconf(fd, _PC_PIPE_BUF);
        for (;;) {
            n = write(fd, buf, sizes[s]);
            if (n < 0) {
                break;
            }
            if ((size_t)n != sizes[s]) {
                ++short_writes;
            }
            total += (size_t)n;
        }
        printf("write size %4zu: PIPE_BUF %ld, filled %zu bytes, short writes %u, last error %s\n",
               sizes[s], pipe_buf, total, short_writes, strerror(errno));
        (void)close(fd);
    }
    (void)unlink(path);
    return 0;
}
