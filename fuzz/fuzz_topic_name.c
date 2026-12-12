/* SPDX-License-Identifier: Apache-2.0 */
/*
 * libFuzzer target: any byte string as a /dev/ros2 name. Checks that the
 * validator never reads past the name and that every name it accepts maps
 * to exactly "rt/" + name.
 */
#include "topic_name.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    char name[ROS2FS_TOPIC_MAX + 8];
    char wire[ROS2FS_TOPIC_MAX + 4];
    size_t n = size < sizeof(name) - 1 ? size : sizeof(name) - 1;

    memcpy(name, data, n);
    name[n] = '\0';
    if (ros2fs_topic_name_valid(name)) {
        if (!ros2fs_dds_topic_name(name, wire, sizeof(wire)) || strncmp(wire, "rt/", 3) != 0 ||
            strcmp(wire + 3, name) != 0) {
            abort();
        }
    } else if (ros2fs_dds_topic_name(name, wire, sizeof(wire))) {
        abort();
    }
    return 0;
}
