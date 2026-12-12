/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Integration test for a running ros2fs on QNX: every promise /dev/ros2 makes
 * to a writer, checked through the real open() and write() calls.
 *
 *   ros2fs_integration up     the Agent is running: writes are accepted,
 *                             bad writes and names get the documented errno
 *   ros2fs_integration down   the Agent is stopped: the queue fills, and the
 *                             next write is refused at once with EAGAIN
 *   ros2fs_integration noperm run as a user without write access (ros2fs's
 *                             default mode 0220, root:root): new topics are
 *                             refused and use up no slot
 *
 * Exit status 0 when every check passes. Each check prints one line.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define MSG_MAX 400
#define QUEUE_DEPTH 64
#define TOPICS_MAX 16

static int failures;

static void expect(bool ok, const char *what)
{
    (void)printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) {
        ++failures;
    }
}

/* Writes LEN bytes of BUF to PATH; returns the errno, or 0 on a full write. */
static int write_to(const char *path, const char *buf, size_t len)
{
    int fd = open(path, O_WRONLY);
    int err = 0;
    ssize_t n;

    if (fd < 0) {
        return errno;
    }
    n = write(fd, buf, len);
    if (n < 0) {
        err = errno;
    } else if ((size_t)n != len) {
        err = EIO;
    }
    (void)close(fd);
    return err;
}

static int open_errno(const char *path, int flags)
{
    int fd = open(path, flags);

    if (fd < 0) {
        return errno;
    }
    (void)close(fd);
    return 0;
}

static void agent_up(void)
{
    char big[MSG_MAX + 2];
    char status[512];
    char path[64];
    int err;
    int fd;
    int i;
    ssize_t n;

    expect(write_to("/dev/ros2/chatter", "hello\n", 6) == 0, "a short write is accepted");
    memset(big, 'a', sizeof(big));
    expect(write_to("/dev/ros2/chatter", big, MSG_MAX) == 0, "a 400-byte write is accepted");
    big[MSG_MAX] = '\n';
    expect(write_to("/dev/ros2/chatter", big, MSG_MAX + 1) == 0,
           "400 bytes plus a newline are accepted");
    big[MSG_MAX] = 'a';
    expect(write_to("/dev/ros2/chatter", big, MSG_MAX + 1) == EMSGSIZE,
           "401 bytes without a newline get EMSGSIZE");
    expect(write_to("/dev/ros2/chatter", big, MSG_MAX + 2) == EMSGSIZE, "402 bytes get EMSGSIZE");
    expect(write_to("/dev/ros2/chatter", "a\0b", 3) == EINVAL, "a NUL byte gets EINVAL");
    expect(write_to("/dev/ros2/chatter", "", 0) == 0, "an empty write is accepted and ignored");
    expect(open_errno("/dev/ros2/bad name", O_WRONLY) == ENOENT, "a bad topic name gets ENOENT");
    expect(open_errno("/dev/ros2/1abc", O_WRONLY) == ENOENT,
           "a name starting with a digit gets ENOENT");
    expect(open_errno("/dev/ros2/chatter", O_RDONLY) == EACCES, "reading a topic gets EACCES");
    expect(open_errno("/dev/ros2/chatter", O_RDWR) == EACCES, "read-write on a topic gets EACCES");
    expect(write_to("/dev/ros2/robot/status", "ok", 2) == 0, "a namespaced topic is accepted");
    /* Root may open it (mode 0444 does not bind root), but the write is
     * refused; anyone else is refused at open. */
    err = write_to("/dev/ros2/.status", "x", 1);
    expect(err == EBADF || err == EACCES, "the status file cannot be written");

    for (i = 0; i < TOPICS_MAX + 2; ++i) {
        (void)snprintf(path, sizeof(path), "/dev/ros2/t%d", i);
        if (open_errno(path, O_WRONLY) != 0) {
            break;
        }
    }
    /* chatter and robot/status already use two of the sixteen. */
    expect(i == TOPICS_MAX - 2, "topics beyond sixteen are refused");
    (void)snprintf(path, sizeof(path), "/dev/ros2/t%d", i);
    expect(open_errno(path, O_WRONLY) == ENOSPC, "the seventeenth topic gets ENOSPC");

    fd = open("/dev/ros2/.status", O_RDONLY);
    n = (fd >= 0) ? read(fd, status, sizeof(status) - 1) : -1;
    if (fd >= 0) {
        (void)close(fd);
    }
    status[n > 0 ? n : 0] = '\0';
    expect(n > 0 && strstr(status, "agent: connected") != NULL, "the status file says connected");
}

/* The "topics:" counter from /dev/ros2/.status, or -1. */
static int status_topics(void)
{
    char status[512];
    const char *at;
    int fd = open("/dev/ros2/.status", O_RDONLY);
    ssize_t n;

    if (fd < 0) {
        return -1;
    }
    n = read(fd, status, sizeof(status) - 1);
    (void)close(fd);
    if (n <= 0) {
        return -1;
    }
    status[n] = '\0';
    at = strstr(status, "topics: ");
    return at != NULL ? atoi(at + 8) : -1;
}

static void no_permission(void)
{
    struct stat st;
    char path[64];
    int before = status_topics();
    int refused = 0;
    int i;

    expect(getuid() != 0, "this check runs as a user other than root");
    for (i = 0; i < 20; ++i) {
        (void)snprintf(path, sizeof(path), "/dev/ros2/np%d", i);
        if (open_errno(path, O_WRONLY) == EACCES) {
            ++refused;
        }
    }
    expect(refused == 20, "a new topic without write access gets EACCES");
    expect(stat("/dev/ros2/np0", &st) != 0 && errno == ENOENT,
           "stat of a topic that does not exist gets ENOENT");
    expect(before >= 0 && status_topics() == before, "refused opens use up no topic slot");
}

static void agent_down(void)
{
    int fd = open("/dev/ros2/chatter", O_WRONLY);
    int accepted = 0;
    int err = 0;
    int i;

    expect(fd >= 0, "a topic opens while the Agent is down");
    for (i = 0; fd >= 0 && i < QUEUE_DEPTH * 2; ++i) {
        if (write(fd, "queued while the Agent is down", 30) == 30) {
            ++accepted;
        } else {
            err = errno;
            break;
        }
    }
    if (fd >= 0) {
        (void)close(fd);
    }
    (void)printf("     %d writes accepted before the first refusal\n", accepted);
    /* One more fits if the publisher took a message off just before it saw
     * the Agent was gone (that message is then counted as lost). */
    expect(accepted >= QUEUE_DEPTH && accepted <= QUEUE_DEPTH + 1,
           "writes are accepted until the queue is full");
    expect(err == EAGAIN, "the next write is refused with EAGAIN instead of waiting");
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        (void)fprintf(stderr, "usage: %s up|down|noperm\n", argv[0]);
        return 2;
    }
    if (strcmp(argv[1], "up") == 0) {
        agent_up();
    } else if (strcmp(argv[1], "down") == 0) {
        agent_down();
    } else if (strcmp(argv[1], "noperm") == 0) {
        no_permission();
    } else {
        (void)fprintf(stderr, "usage: %s up|down|noperm\n", argv[0]);
        return 2;
    }
    (void)printf("%s: %d failed\n", argv[1], failures);
    return failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
