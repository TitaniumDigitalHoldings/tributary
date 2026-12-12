/* SPDX-License-Identifier: Apache-2.0 */
#include "topic_name.h"

#include <string.h>

static bool is_alpha(char c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}

static bool is_digit(char c)
{
    return c >= '0' && c <= '9';
}

bool ros2fs_topic_name_valid(const char *name)
{
    size_t len;
    size_t i;
    bool token_start = true;

    if (name == NULL) {
        return false;
    }
    len = strnlen(name, ROS2FS_TOPIC_MAX + 1);
    if (len == 0 || len > ROS2FS_TOPIC_MAX) {
        return false;
    }
    for (i = 0; i < len; ++i) {
        char c = name[i];

        if (token_start) {
            if (!is_alpha(c)) {
                return false;
            }
            token_start = false;
            continue;
        }
        if (c == '/') {
            if (name[i - 1] == '_') {
                return false;
            }
            token_start = true;
        } else if (c == '_') {
            if (name[i - 1] == '_') {
                return false;
            }
        } else if (!is_alpha(c) && !is_digit(c)) {
            return false;
        }
    }
    return !token_start && name[len - 1] != '_';
}

bool ros2fs_dds_topic_name(const char *name, char *out, size_t out_size)
{
    static const char prefix[] = "rt/";
    size_t len;

    if (!ros2fs_topic_name_valid(name) || out == NULL) {
        return false;
    }
    len = strlen(name);
    if (out_size < sizeof(prefix) + len) {
        return false;
    }
    memcpy(out, prefix, sizeof(prefix) - 1);
    memcpy(out + sizeof(prefix) - 1, name, len + 1);
    return true;
}
