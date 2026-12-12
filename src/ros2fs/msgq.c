/* SPDX-License-Identifier: Apache-2.0 */
#include "msgq.h"

#include "must.h"

#include <errno.h>
#include <string.h>
#include <time.h>

int ros2fs_msgq_init(struct ros2fs_msgq *q)
{
    pthread_condattr_t attr;
    int rc;

    memset(q, 0, sizeof(*q));
    rc = pthread_mutex_init(&q->lock, NULL);
    if (rc != 0) {
        return rc;
    }
    rc = pthread_condattr_init(&attr);
    if (rc == 0) {
        /* Timed waits use CLOCK_MONOTONIC so a clock change cannot stall them. */
        rc = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
        if (rc == 0) {
            rc = pthread_cond_init(&q->nonempty, &attr);
        }
        ros2fs_must(pthread_condattr_destroy(&attr), "pthread_condattr_destroy");
    }
    if (rc != 0) {
        ros2fs_must(pthread_mutex_destroy(&q->lock), "pthread_mutex_destroy");
    }
    return rc;
}

void ros2fs_msgq_destroy(struct ros2fs_msgq *q)
{
    ros2fs_must(pthread_cond_destroy(&q->nonempty), "pthread_cond_destroy");
    ros2fs_must(pthread_mutex_destroy(&q->lock), "pthread_mutex_destroy");
}

bool ros2fs_msgq_push(struct ros2fs_msgq *q, uint16_t topic, const void *data, size_t len)
{
    bool pushed = false;

    if (len > ROS2FS_MSG_MAX || (len > 0 && data == NULL)) {
        return false;
    }
    if (pthread_mutex_lock(&q->lock) != 0) {
        return false;
    }
    if (q->count < ROS2FS_QUEUE_DEPTH) {
        struct ros2fs_msg *slot = &q->slots[(q->head + q->count) % ROS2FS_QUEUE_DEPTH];

        slot->topic = topic;
        slot->len = (uint16_t)len;
        if (len > 0) {
            memcpy(slot->data, data, len);
        }
        ++q->count;
        pushed = true;
        ros2fs_must(pthread_cond_signal(&q->nonempty), "pthread_cond_signal");
    }
    ros2fs_must(pthread_mutex_unlock(&q->lock), "pthread_mutex_unlock");
    return pushed;
}

/* Sets *TS to TIMEOUT_MS from now on CLOCK_MONOTONIC; false if the clock
 * cannot be read. */
static bool deadline_after(struct timespec *ts, unsigned timeout_ms)
{
    if (clock_gettime(CLOCK_MONOTONIC, ts) != 0) {
        return false;
    }
    ts->tv_sec += (time_t)(timeout_ms / 1000U);
    ts->tv_nsec += (long)(timeout_ms % 1000U) * 1000000L;
    if (ts->tv_nsec >= 1000000000L) {
        ts->tv_nsec -= 1000000000L;
        ++ts->tv_sec;
    }
    return true;
}

bool ros2fs_msgq_pop(struct ros2fs_msgq *q, struct ros2fs_msg *out, unsigned timeout_ms)
{
    struct timespec deadline;
    bool popped = false;

    if (!deadline_after(&deadline, timeout_ms) || pthread_mutex_lock(&q->lock) != 0) {
        return false;
    }
    while (q->count == 0) {
        int rc = pthread_cond_timedwait(&q->nonempty, &q->lock, &deadline);

        if (rc == ETIMEDOUT) {
            break;
        }
        if (rc != 0 && rc != EINTR) {
            break;
        }
    }
    if (q->count > 0) {
        *out = q->slots[q->head];
        q->head = (q->head + 1U) % ROS2FS_QUEUE_DEPTH;
        --q->count;
        popped = true;
    }
    ros2fs_must(pthread_mutex_unlock(&q->lock), "pthread_mutex_unlock");
    return popped;
}

unsigned ros2fs_msgq_count(struct ros2fs_msgq *q)
{
    unsigned n = 0;

    if (pthread_mutex_lock(&q->lock) == 0) {
        n = q->count;
        ros2fs_must(pthread_mutex_unlock(&q->lock), "pthread_mutex_unlock");
    }
    return n;
}
