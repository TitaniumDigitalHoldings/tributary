/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The hand-off between the resource manager thread, which takes writes from
 * clients, and the publisher thread, which talks to the XRCE-DDS Agent.
 * Fixed size: a push never waits for space and never allocates. When the queue is full
 * the push fails, and the resource manager answers the writer with EAGAIN.
 */
#ifndef ROS2FS_MSGQ_H
#define ROS2FS_MSGQ_H

#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Largest message, in bytes, one write() can publish. It keeps a serialized
 * std_msgs/String inside one XRCE-DDS UDP packet (512-byte MTU). */
#define ROS2FS_MSG_MAX 400

/* Messages waiting for the publisher at most. */
#define ROS2FS_QUEUE_DEPTH 64

struct ros2fs_msg {
    uint16_t topic;
    uint16_t len;
    char data[ROS2FS_MSG_MAX];
};

struct ros2fs_msgq {
    pthread_mutex_t lock;
    pthread_cond_t nonempty;
    struct ros2fs_msg slots[ROS2FS_QUEUE_DEPTH];
    unsigned head;
    unsigned count;
};

/* Returns 0 or an errno value. */
int ros2fs_msgq_init(struct ros2fs_msgq *q);
void ros2fs_msgq_destroy(struct ros2fs_msgq *q);

/* Copies LEN bytes of DATA for TOPIC into the queue. Returns false, without
 * waiting, if the queue is full or LEN is larger than ROS2FS_MSG_MAX. */
bool ros2fs_msgq_push(struct ros2fs_msgq *q, uint16_t topic, const void *data, size_t len);

/* Takes the oldest message into OUT. Waits up to TIMEOUT_MS milliseconds for
 * one; returns false if none arrived. */
bool ros2fs_msgq_pop(struct ros2fs_msgq *q, struct ros2fs_msg *out, unsigned timeout_ms);

/* Messages currently queued. */
unsigned ros2fs_msgq_count(struct ros2fs_msgq *q);

#endif /* ROS2FS_MSGQ_H */
