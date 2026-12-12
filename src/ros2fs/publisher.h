/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The publisher thread: the only code in ros2fs that talks to the network.
 * It owns one XRCE-DDS session with the Agent, creates a ROS 2 topic, publisher
 * and data writer for each /dev/ros2 name on first use, and publishes queued
 * writes as std_msgs/msg/String. If the Agent stops answering it drops the
 * session and keeps trying to open a new one, then recreates the entities of
 * every topic that had been used.
 */
#ifndef ROS2FS_PUBLISHER_H
#define ROS2FS_PUBLISHER_H

#include "msgq.h"
#include "topics.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>

struct ros2fs_stats {
    atomic_bool connected;
    atomic_uint sessions;   /* sessions opened with the Agent */
    atomic_ulong accepted;  /* writes queued */
    atomic_ulong refused;   /* writes answered EAGAIN: queue full */
    atomic_ulong published; /* messages the Agent confirmed */
    atomic_ulong lost;      /* messages taken off the queue but not confirmed */
};

struct ros2fs_publisher_config {
    const char *agent_ip;
    const char *agent_port;
    uint32_t session_key;
    uint16_t domain_id;
    int priority; /* scheduling priority of the publisher thread */
};

struct ros2fs_publisher {
    struct ros2fs_publisher_config config;
    struct ros2fs_msgq *queue;
    struct ros2fs_topics *topics;
    struct ros2fs_stats *stats;
    atomic_bool stop;
    atomic_bool started;
    pthread_t thread;
};

/* Starts the publisher thread. Returns 0 or an errno value. */
int ros2fs_publisher_start(struct ros2fs_publisher *p);

/* Asks the thread to stop, closes the session and waits for it. Does nothing
 * if the thread was never started. */
void ros2fs_publisher_stop(struct ros2fs_publisher *p);

#endif /* ROS2FS_PUBLISHER_H */
