/* SPDX-License-Identifier: Apache-2.0 */
#include "topics.h"

#include "must.h"

#include <string.h>

int ros2fs_topics_init(struct ros2fs_topics *t)
{
    memset(t, 0, sizeof(*t));
    return pthread_mutex_init(&t->lock, NULL);
}

void ros2fs_topics_destroy(struct ros2fs_topics *t)
{
    ros2fs_must(pthread_mutex_destroy(&t->lock), "pthread_mutex_destroy");
}

/* Caller holds t->lock. */
static int find_locked(const struct ros2fs_topics *t, const char *name)
{
    unsigned i;

    for (i = 0; i < t->count; ++i) {
        if (strcmp(t->names[i], name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

int ros2fs_topics_find(struct ros2fs_topics *t, const char *name)
{
    int index;

    if (name == NULL || pthread_mutex_lock(&t->lock) != 0) {
        return -1;
    }
    index = find_locked(t, name);
    ros2fs_must(pthread_mutex_unlock(&t->lock), "pthread_mutex_unlock");
    return index;
}

int ros2fs_topics_find_or_add(struct ros2fs_topics *t, const char *name)
{
    int index;

    if (!ros2fs_topic_name_valid(name)) {
        return -1;
    }
    if (pthread_mutex_lock(&t->lock) != 0) {
        return -1;
    }
    index = find_locked(t, name);
    if (index < 0 && t->count < ROS2FS_TOPICS_MAX) {
        /* Valid names are at most ROS2FS_TOPIC_MAX bytes, so this fits. */
        memcpy(t->names[t->count], name, strlen(name) + 1);
        index = (int)t->count;
        ++t->count;
    }
    ros2fs_must(pthread_mutex_unlock(&t->lock), "pthread_mutex_unlock");
    return index;
}

bool ros2fs_topics_name(struct ros2fs_topics *t, unsigned index, char *out, size_t out_size)
{
    bool found = false;

    if (out == NULL || out_size == 0 || pthread_mutex_lock(&t->lock) != 0) {
        return false;
    }
    if (index < t->count && strlen(t->names[index]) < out_size) {
        memcpy(out, t->names[index], strlen(t->names[index]) + 1);
        found = true;
    }
    ros2fs_must(pthread_mutex_unlock(&t->lock), "pthread_mutex_unlock");
    return found;
}
