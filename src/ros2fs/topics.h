/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The topics /dev/ros2 has seen, shared by the resource manager thread (which
 * adds them when a client opens a new name) and the publisher thread (which
 * creates the matching XRCE-DDS entities). Entries are only ever added, never
 * changed or removed, so an index stays valid for the life of the process.
 */
#ifndef ROS2FS_TOPICS_H
#define ROS2FS_TOPICS_H

#include "topic_name.h"

#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>

/* Distinct topics at most; each one costs an XRCE-DDS topic, publisher and
 * data writer in the Agent. */
#define ROS2FS_TOPICS_MAX 16

struct ros2fs_topics {
    pthread_mutex_t lock;
    unsigned count;
    char names[ROS2FS_TOPICS_MAX][ROS2FS_TOPIC_MAX + 1];
};

/* Returns 0 or an errno value. */
int ros2fs_topics_init(struct ros2fs_topics *t);
void ros2fs_topics_destroy(struct ros2fs_topics *t);

/* Index of NAME, or -1 if the table does not hold it. */
int ros2fs_topics_find(struct ros2fs_topics *t, const char *name);

/* Index of NAME, adding it if it is new. Returns -1 if NAME is not a valid
 * topic name or the table is full. */
int ros2fs_topics_find_or_add(struct ros2fs_topics *t, const char *name);

/* Copies the name at INDEX into OUT. Returns false if INDEX is unused or OUT
 * is too small. */
bool ros2fs_topics_name(struct ros2fs_topics *t, unsigned index, char *out, size_t out_size);

#endif /* ROS2FS_TOPICS_H */
