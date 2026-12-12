/* SPDX-License-Identifier: Apache-2.0 */
// libFuzzer target: a random sequence of pushes and pops on the queue,
// checked against a reference model (order, content, the full and empty
// cases, and the size limit).
#include <cstdint>
#include <cstdlib>
#include <deque>
#include <string>

extern "C" {
#include "msgq.h"
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static struct ros2fs_msgq q;
    static bool ready = ros2fs_msgq_init(&q) == 0;
    std::deque<std::pair<uint16_t, std::string>> model;
    struct ros2fs_msg m;

    if (!ready) {
        abort();
    }
    while (ros2fs_msgq_pop(&q, &m, 0)) {
    }
    for (size_t i = 0; i + 2 < size; i += 3) {
        uint16_t topic = data[i + 1];
        size_t len = (size_t)data[i + 2] * 2U;
        if ((data[i] & 1U) == 0U) {
            std::string text(len, static_cast<char>('a' + (data[i] % 26U)));
            bool pushed = ros2fs_msgq_push(&q, topic, text.data(), text.size());
            bool expected = len <= ROS2FS_MSG_MAX && model.size() < ROS2FS_QUEUE_DEPTH;
            if (pushed != expected) {
                abort();
            }
            if (pushed) {
                model.emplace_back(topic, text);
            }
        } else {
            bool popped = ros2fs_msgq_pop(&q, &m, 0);
            if (popped != !model.empty()) {
                abort();
            }
            if (popped) {
                if (m.topic != model.front().first ||
                    std::string(m.data, m.len) != model.front().second) {
                    abort();
                }
                model.pop_front();
            }
        }
        if (ros2fs_msgq_count(&q) != model.size()) {
            abort();
        }
    }
    return 0;
}
