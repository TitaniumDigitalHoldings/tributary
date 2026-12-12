/* SPDX-License-Identifier: Apache-2.0 */
/*
 * ros2fs: a QNX resource manager that turns a plain write() into a ROS 2
 * publish. It registers /dev/ros2; a client opens /dev/ros2/<topic> and every
 * write() becomes one std_msgs/msg/String message on the ROS 2 topic
 * /<topic>, sent through a Micro XRCE-DDS session to the Agent.
 *
 *   echo "hello" > /dev/ros2/chatter      publishes "hello" on /chatter
 *   cat /dev/ros2/.status                 shows the bridge's counters
 *
 * The thread that answers clients only copies the data into a fixed queue
 * and replies; the network work happens on the publisher thread. A full queue
 * is answered at once with EAGAIN, so a writer never waits on the network.
 */
/* iofunc.h before dispatch.h: it sets the OCB type that resmgr.h then uses. */
#include <sys/iofunc.h>

#include <sys/dispatch.h>

#include "msgq.h"
#include "publisher.h"
#include "topic_name.h"
#include "topics.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/neutrino.h>
#include <sys/stat.h>
#include <unistd.h>

#define MOUNT_POINT "/dev/ros2"
#define STATUS_NAME ".status"

static struct ros2fs_msgq queue;
static struct ros2fs_topics topics;
static struct ros2fs_stats stats;
static struct ros2fs_publisher publisher;

static iofunc_attr_t dir_attr;
static iofunc_attr_t status_attr;
/* The access check for a new topic uses this copy of a topic's ownership
 * and mode. It is not served at any path, so chmod or chown on a served
 * topic cannot change it. */
static iofunc_attr_t new_topic_attr;
static iofunc_attr_t topic_attr[ROS2FS_TOPICS_MAX];
static mode_t topic_mode = 0220;

static resmgr_connect_funcs_t connect_funcs;
static resmgr_io_funcs_t io_funcs;

static int topic_index_of(const iofunc_attr_t *attr)
{
    if (attr < &topic_attr[0] || attr >= &topic_attr[ROS2FS_TOPICS_MAX]) {
        return -1;
    }
    return (int)(attr - &topic_attr[0]);
}

/* EOK if the client sending this open may write a topic, else an errno:
 * checked against a topic's ownership and mode before a new topic is given a
 * slot, so a client without write access cannot use up the table. */
static int may_write_topic(resmgr_context_t *ctp, const io_open_t *msg)
{
    struct _client_info *info = NULL;
    int status;

    status =
        iofunc_client_info_ext(ctp, (int)msg->connect.ioflag, &info, IOFUNC_CLIENTINFO_GETGROUPS);
    if (status != EOK) {
        return status;
    }
    status = iofunc_check_access(ctp, &new_topic_attr, S_IWRITE, info);
    if (iofunc_client_info_ext_free(&info) != EOK) {
        (void)fprintf(stderr, "ros2fs: iofunc_client_info_ext_free failed\n");
    }
    return status;
}

static int ros2fs_open(resmgr_context_t *ctp, io_open_t *msg, RESMGR_HANDLE_T *handle, void *extra)
{
    const char *path = msg->connect.path;
    int index;

    (void)handle;
    if (path[0] == '\0') {
        return iofunc_open_default(ctp, msg, &dir_attr, extra);
    }
    if (strcmp(path, STATUS_NAME) == 0) {
        return iofunc_open_default(ctp, msg, &status_attr, extra);
    }
    if (!ros2fs_topic_name_valid(path)) {
        return ENOENT;
    }
    if ((msg->connect.ioflag & _IO_FLAG_RD) != 0) {
        /* Topics are write-only; reading a ROS 2 topic is not offered. */
        return EACCES;
    }
    index = ros2fs_topics_find(&topics, path);
    if (index < 0) {
        int status;

        /* Only an open for writing, by a client allowed to write, adds a
         * topic: stat() and refused opens never take a slot. */
        if ((msg->connect.ioflag & _IO_FLAG_WR) == 0) {
            return ENOENT;
        }
        status = may_write_topic(ctp, msg);
        if (status != EOK) {
            return status;
        }
        index = ros2fs_topics_find_or_add(&topics, path);
        if (index < 0) {
            return ENOSPC;
        }
    }
    return iofunc_open_default(ctp, msg, &topic_attr[index], extra);
}

static int ros2fs_write(resmgr_context_t *ctp, io_write_t *msg, RESMGR_OCB_T *ocb)
{
    char buf[ROS2FS_MSG_MAX + 1];
    size_t nbytes;
    size_t len;
    int index;
    int status;

    status = iofunc_write_verify(ctp, msg, ocb, NULL);
    if (status != EOK) {
        return status;
    }
    if ((msg->i.xtype & _IO_XTYPE_MASK) != _IO_XTYPE_NONE) {
        return ENOSYS;
    }
    index = topic_index_of(ocb->attr);
    if (index < 0) {
        return EBADF;
    }
    nbytes = (size_t)_IO_WRITE_GET_NBYTES(msg);
    /* One trailing newline is allowed on top of the maximum (echo adds one). */
    if (nbytes > sizeof(buf)) {
        return EMSGSIZE;
    }
    if (nbytes == 0) {
        _IO_SET_WRITE_NBYTES(ctp, 0);
        return EOK;
    }
    if (resmgr_msgget(ctp, buf, nbytes, sizeof(msg->i)) != (ssize_t)nbytes) {
        return EFAULT;
    }
    len = nbytes;
    if (buf[len - 1] == '\n') {
        --len;
    }
    if (len > ROS2FS_MSG_MAX) {
        return EMSGSIZE;
    }
    if (memchr(buf, '\0', len) != NULL) {
        /* A ROS 2 string cannot hold a NUL byte. */
        return EINVAL;
    }
    if (!ros2fs_msgq_push(&queue, (uint16_t)index, buf, len)) {
        atomic_fetch_add(&stats.refused, 1UL);
        return EAGAIN;
    }
    atomic_fetch_add(&stats.accepted, 1UL);
    _IO_SET_WRITE_NBYTES(ctp, (long)nbytes);
    return EOK;
}

static int format_status(char *out, size_t size)
{
    return snprintf(out, size,
                    "agent: %s\nsessions: %u\ntopics: %u\nqueued: %u\naccepted: %lu\n"
                    "refused: %lu\npublished: %lu\nlost: %lu\n",
                    atomic_load(&stats.connected) ? "connected" : "not connected",
                    atomic_load(&stats.sessions), topics.count, ros2fs_msgq_count(&queue),
                    atomic_load(&stats.accepted), atomic_load(&stats.refused),
                    atomic_load(&stats.published), atomic_load(&stats.lost));
}

static int ros2fs_read(resmgr_context_t *ctp, io_read_t *msg, RESMGR_OCB_T *ocb)
{
    static char text[256];
    size_t length;
    size_t nbytes = 0;
    int n;
    int status;

    status = iofunc_read_verify(ctp, msg, ocb, NULL);
    if (status != EOK) {
        return status;
    }
    if ((msg->i.xtype & _IO_XTYPE_MASK) != _IO_XTYPE_NONE) {
        return ENOSYS;
    }
    if (ocb->attr != &status_attr) {
        /* The directory lists nothing; topics cannot be read. */
        _IO_SET_READ_NBYTES(ctp, 0);
        return EOK;
    }
    n = format_status(text, sizeof(text));
    length = (n < 0) ? 0 : ((size_t)n < sizeof(text) ? (size_t)n : sizeof(text) - 1);
    if (ocb->offset < (off_t)length) {
        nbytes = length - (size_t)ocb->offset;
        if (nbytes > (size_t)_IO_READ_GET_NBYTES(msg)) {
            nbytes = (size_t)_IO_READ_GET_NBYTES(msg);
        }
    }
    _IO_SET_READ_NBYTES(ctp, (long)nbytes);
    if (nbytes == 0) {
        return EOK;
    }
    SETIOV(ctp->iov, text + ocb->offset, nbytes);
    ocb->offset += (off_t)nbytes;
    return _RESMGR_NPARTS(1);
}

static void usage(const char *prog)
{
    (void)fprintf(
        stderr,
        "usage: %s [-a agent_ip] [-p agent_port] [-d domain_id] [-k session_key]\n"
        "          [-m topic_mode] [-P publisher_priority] [-U uid:gid [-x]]\n"
        "defaults: -a 127.0.0.1 -p 8888 -d 0 -m 0220 -P 10, and -k 0x5232 followed by\n"
        "          the low 16 bits of the process ID (4 hex digits)\n"
        "-U: after registering /dev/ros2, give up root and run as uid:gid (both non-zero)\n"
        "-x: with -U, skip the check that root cannot be regained (only while recording\n"
        "    a security policy with secpolgenerate, DECISIONS.md D17)\n",
        prog);
}

static bool parse_ulong(const char *text, unsigned long max, unsigned long *out)
{
    char *end = NULL;
    unsigned long value;

    errno = 0;
    value = strtoul(text, &end, 0);
    if (errno != 0 || end == text || *end != '\0' || value > max) {
        return false;
    }
    *out = value;
    return true;
}

/* Parses "uid:gid" into two non-root IDs. */
static bool parse_ids(const char *text, uid_t *uid, gid_t *gid)
{
    char buf[32];
    char *colon;
    unsigned long u;
    unsigned long g;

    if (strlen(text) >= sizeof(buf)) {
        return false;
    }
    memcpy(buf, text, strlen(text) + 1);
    colon = strchr(buf, ':');
    if (colon == NULL) {
        return false;
    }
    *colon = '\0';
    if (!parse_ulong(buf, 0x7fffffffUL, &u) || !parse_ulong(colon + 1, 0x7fffffffUL, &g) ||
        u == 0 || g == 0) {
        return false;
    }
    *uid = (uid_t)u;
    *gid = (gid_t)g;
    return true;
}

static void *signal_main(void *arg)
{
    sigset_t *set = arg;
    int sig = 0;

    while (sigwait(set, &sig) != 0) {
        /* sigwait fails only for a bad set, which this code never passes;
         * keep waiting rather than exit without closing the session. */
        (void)fprintf(stderr, "ros2fs: sigwait failed, waiting again\n");
        (void)sleep(1); /* returns the seconds left, not an error */
    }
    (void)fprintf(stderr, "ros2fs: signal %d, closing the session\n", sig);
    ros2fs_publisher_stop(&publisher);
    exit(EXIT_SUCCESS);
}

int main(int argc, char **argv)
{
    dispatch_t *dpp;
    dispatch_context_t *ctp;
    resmgr_attr_t rattr;
    sigset_t signals;
    pthread_t signal_thread;
    unsigned long value;
    bool drop_root = false;
    bool check_regain = true;
    uid_t run_uid = 0;
    gid_t run_gid = 0;
    unsigned i;
    int opt;
    int rc;

    publisher.config.agent_ip = "127.0.0.1";
    publisher.config.agent_port = "8888";
    publisher.config.domain_id = 0;
    /* "R2" and the process ID: a restarted ros2fs is a new client to the
     * Agent, which drops the old one's entities after its dead time
     * (DECISIONS.md D10). */
    publisher.config.session_key = 0x52320000UL | ((uint32_t)getpid() & 0xffffUL);
    publisher.config.priority = 10;

    while ((opt = getopt(argc, argv, "a:p:d:k:m:P:U:xh")) != -1) {
        switch (opt) {
        case 'a':
            publisher.config.agent_ip = optarg;
            break;
        case 'p':
            publisher.config.agent_port = optarg;
            break;
        case 'd':
            if (!parse_ulong(optarg, 232, &value)) {
                usage(argv[0]);
                return EXIT_FAILURE;
            }
            publisher.config.domain_id = (uint16_t)value;
            break;
        case 'k':
            if (!parse_ulong(optarg, 0xffffffffUL, &value)) {
                usage(argv[0]);
                return EXIT_FAILURE;
            }
            publisher.config.session_key = (uint32_t)value;
            break;
        case 'm':
            if (!parse_ulong(optarg, 0777, &value)) {
                usage(argv[0]);
                return EXIT_FAILURE;
            }
            topic_mode = (mode_t)value;
            break;
        case 'P':
            if (!parse_ulong(optarg, 255, &value) ||
                (int)value < sched_get_priority_min(SCHED_RR) ||
                (int)value > sched_get_priority_max(SCHED_RR)) {
                usage(argv[0]);
                return EXIT_FAILURE;
            }
            publisher.config.priority = (int)value;
            break;
        case 'U':
            if (!parse_ids(optarg, &run_uid, &run_gid)) {
                usage(argv[0]);
                return EXIT_FAILURE;
            }
            drop_root = true;
            break;
        case 'x':
            check_regain = false;
            break;
        default:
            usage(argv[0]);
            return (opt == 'h') ? EXIT_SUCCESS : EXIT_FAILURE;
        }
    }

    /* SIGTERM and SIGINT are taken by one thread, so the session is closed. */
    if (sigemptyset(&signals) != 0 || sigaddset(&signals, SIGTERM) != 0 ||
        sigaddset(&signals, SIGINT) != 0) {
        (void)fprintf(stderr, "ros2fs: cannot build the signal set: %s\n", strerror(errno));
        return EXIT_FAILURE;
    }
    rc = pthread_sigmask(SIG_BLOCK, &signals, NULL);
    if (rc == 0) {
        rc = pthread_create(&signal_thread, NULL, signal_main, &signals);
    }
    if (rc != 0) {
        (void)fprintf(stderr, "ros2fs: signal setup: %s\n", strerror(rc));
        return EXIT_FAILURE;
    }

    if (ros2fs_msgq_init(&queue) != 0 || ros2fs_topics_init(&topics) != 0) {
        (void)fprintf(stderr, "ros2fs: cannot set up the queue\n");
        return EXIT_FAILURE;
    }
    publisher.queue = &queue;
    publisher.topics = &topics;
    publisher.stats = &stats;

    iofunc_attr_init(&dir_attr, S_IFDIR | 0555, NULL, NULL);
    iofunc_attr_init(&status_attr, S_IFREG | 0444, NULL, NULL);
    iofunc_attr_init(&new_topic_attr, S_IFREG | topic_mode, NULL, NULL);
    for (i = 0; i < ROS2FS_TOPICS_MAX; ++i) {
        iofunc_attr_init(&topic_attr[i], S_IFREG | topic_mode, NULL, NULL);
    }
    iofunc_func_init(_RESMGR_CONNECT_NFUNCS, &connect_funcs, _RESMGR_IO_NFUNCS, &io_funcs);
    connect_funcs.open = ros2fs_open;
    io_funcs.write = ros2fs_write;
    io_funcs.read = ros2fs_read;

    dpp = dispatch_create_channel(-1, DISPATCH_FLAG_NOLOCK);
    if (dpp == NULL) {
        (void)fprintf(stderr, "ros2fs: dispatch_create_channel: %s\n", strerror(errno));
        return EXIT_FAILURE;
    }
    memset(&rattr, 0, sizeof(rattr));
    rattr.nparts_max = 1;
    rattr.msg_max_size = 2048;
    if (resmgr_attach(dpp, &rattr, MOUNT_POINT, _FTYPE_ANY, _RESMGR_FLAG_DIR, &connect_funcs,
                      &io_funcs, &dir_attr) == -1) {
        (void)fprintf(stderr, "ros2fs: cannot register %s: %s\n", MOUNT_POINT, strerror(errno));
        return EXIT_FAILURE;
    }
    /* The publisher thread starts first, so its priority (-P) is set while
     * the process may still choose any priority. */
    rc = ros2fs_publisher_start(&publisher);
    if (rc != 0) {
        (void)fprintf(stderr, "ros2fs: cannot start the publisher thread: %s\n", strerror(rc));
        return EXIT_FAILURE;
    }
    /* Registering the path needs root; serving it does not. Supplementary
     * groups go first, then the group, then the user; afterwards root must
     * not be reachable again. */
    if (drop_root) {
        if (setgroups(0, NULL) != 0 || setgid(run_gid) != 0 || setuid(run_uid) != 0) {
            (void)fprintf(stderr, "ros2fs: cannot give up root: %s\n", strerror(errno));
            return EXIT_FAILURE;
        }
        /* Check that root cannot be regained. -x skips this, only while
         * QNX's policy generator records: it grants any ability asked for,
         * and would write this one into the policy (DECISIONS.md D17). */
        if (!check_regain) {
            (void)fprintf(stderr, "ros2fs: -x: not checking that root cannot be regained\n");
        } else if (setuid(0) == 0 || setgid(0) == 0) {
            (void)fprintf(stderr, "ros2fs: root could be regained; stopping\n");
            return EXIT_FAILURE;
        }
    }
    (void)fprintf(stderr, "ros2fs: serving %s, Agent at %s:%s\n", MOUNT_POINT,
                  publisher.config.agent_ip, publisher.config.agent_port);

    ctp = dispatch_context_alloc(dpp);
    if (ctp == NULL) {
        (void)fprintf(stderr, "ros2fs: dispatch_context_alloc: %s\n", strerror(errno));
        return EXIT_FAILURE;
    }
    for (;;) {
        dispatch_context_t *next = dispatch_block(ctp);

        if (next == NULL) {
            if (errno == EINTR) {
                continue;
            }
            (void)fprintf(stderr, "ros2fs: dispatch_block: %s\n", strerror(errno));
            return EXIT_FAILURE;
        }
        ctp = next;
        if (dispatch_handler(ctp) == -1) {
            /* A message the resource-manager library could not handle.
             * Keep serving the others. */
            (void)fprintf(stderr, "ros2fs: dispatch_handler failed: %s\n", strerror(errno));
        }
    }
}
