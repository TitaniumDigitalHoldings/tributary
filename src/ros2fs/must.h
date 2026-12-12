/* SPDX-License-Identifier: Apache-2.0 */
/*
 * RULEBOOK 4.3: no result is ignored. Some calls work on objects this code
 * initialised and owns (unlock, signal, destroy). POSIX lets them fail only
 * when they are misused, so a failure means a broken invariant, and there is
 * no caller that could do better: log it with the error and stop.
 */
#ifndef ROS2FS_MUST_H
#define ROS2FS_MUST_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline void ros2fs_must(int rc, const char *what)
{
    if (rc != 0) {
        (void)fprintf(stderr, "ros2fs: %s failed: %s\n", what, strerror(rc));
        abort();
    }
}

#endif /* ROS2FS_MUST_H */
