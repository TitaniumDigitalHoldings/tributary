/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Topic names that /dev/ros2 accepts, and how they map to ROS 2 on the wire.
 */
#ifndef ROS2FS_TOPIC_NAME_H
#define ROS2FS_TOPIC_NAME_H

#include <stdbool.h>
#include <stddef.h>

/* Longest topic name accepted under /dev/ros2, without the terminating NUL. */
#define ROS2FS_TOPIC_MAX 63

/*
 * True if NAME (a path under /dev/ros2, such as "chatter" or "robot/status")
 * is in the subset of ROS 2 topic names /dev/ros2 accepts: one or more tokens
 * separated by single '/', each token starting with a letter and holding only
 * letters, digits and single underscores. Stricter than ROS 2 itself: hidden
 * names (a token starting with '_') and a trailing '_' are refused too, as are
 * empty names, leading or trailing '/', "//", "__", and anything longer than
 * ROS2FS_TOPIC_MAX.
 */
bool ros2fs_topic_name_valid(const char *name);

/*
 * Writes the DDS topic name ROS 2 uses for NAME ("rt/" + NAME) into OUT.
 * Returns false, leaving OUT untouched, if NAME is invalid or OUT is too small.
 */
bool ros2fs_dds_topic_name(const char *name, char *out, size_t out_size);

#endif /* ROS2FS_TOPIC_NAME_H */
