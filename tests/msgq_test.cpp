/* SPDX-License-Identifier: Apache-2.0 */
#include <gtest/gtest.h>

#include <atomic>
#include <chrono>
#include <cstring>
#include <string>
#include <thread>

extern "C" {
#include "msgq.h"
}

class Msgq : public ::testing::Test
{
  protected:
    void SetUp() override { ASSERT_EQ(ros2fs_msgq_init(&q), 0); }
    void TearDown() override { ros2fs_msgq_destroy(&q); }
    struct ros2fs_msgq q;
};

TEST_F(Msgq, KeepsOrderAndContent)
{
    ASSERT_TRUE(ros2fs_msgq_push(&q, 1, "one", 3));
    ASSERT_TRUE(ros2fs_msgq_push(&q, 2, "two!", 4));
    struct ros2fs_msg m;
    ASSERT_TRUE(ros2fs_msgq_pop(&q, &m, 0));
    EXPECT_EQ(m.topic, 1u);
    EXPECT_EQ(std::string(m.data, m.len), "one");
    ASSERT_TRUE(ros2fs_msgq_pop(&q, &m, 0));
    EXPECT_EQ(m.topic, 2u);
    EXPECT_EQ(std::string(m.data, m.len), "two!");
    EXPECT_FALSE(ros2fs_msgq_pop(&q, &m, 0));
}

TEST_F(Msgq, RefusesWhenFullWithoutWaiting)
{
    for (unsigned i = 0; i < ROS2FS_QUEUE_DEPTH; ++i) {
        ASSERT_TRUE(ros2fs_msgq_push(&q, 0, "x", 1));
    }
    auto start = std::chrono::steady_clock::now();
    EXPECT_FALSE(ros2fs_msgq_push(&q, 0, "x", 1));
    EXPECT_LT(std::chrono::steady_clock::now() - start, std::chrono::milliseconds(100));
    EXPECT_EQ(ros2fs_msgq_count(&q), (unsigned)ROS2FS_QUEUE_DEPTH);
}

TEST_F(Msgq, WrapsAroundTheRing)
{
    struct ros2fs_msg m;
    for (unsigned round = 0; round < 3 * ROS2FS_QUEUE_DEPTH; ++round) {
        std::string text = std::to_string(round);
        ASSERT_TRUE(ros2fs_msgq_push(&q, (uint16_t)(round % 7), text.data(), text.size()));
        ASSERT_TRUE(ros2fs_msgq_pop(&q, &m, 0));
        EXPECT_EQ(std::string(m.data, m.len), text);
        EXPECT_EQ((unsigned)m.topic, round % 7);
    }
}

TEST_F(Msgq, EnforcesTheSizeLimit)
{
    char big[ROS2FS_MSG_MAX + 1];
    std::memset(big, 'a', sizeof(big));
    EXPECT_TRUE(ros2fs_msgq_push(&q, 0, big, ROS2FS_MSG_MAX));
    EXPECT_FALSE(ros2fs_msgq_push(&q, 0, big, ROS2FS_MSG_MAX + 1));
    EXPECT_TRUE(ros2fs_msgq_push(&q, 0, nullptr, 0));
    EXPECT_FALSE(ros2fs_msgq_push(&q, 0, nullptr, 1));
}

TEST_F(Msgq, PopTimesOutWhenEmpty)
{
    struct ros2fs_msg m;
    auto start = std::chrono::steady_clock::now();
    EXPECT_FALSE(ros2fs_msgq_pop(&q, &m, 50));
    EXPECT_GE(std::chrono::steady_clock::now() - start, std::chrono::milliseconds(45));
}

TEST_F(Msgq, HandsOverBetweenThreads)
{
    constexpr unsigned total = 10000;
    std::atomic<unsigned> refused{0};
    std::thread producer([&] {
        for (unsigned i = 0; i < total;) {
            std::string text = std::to_string(i);
            if (ros2fs_msgq_push(&q, 3, text.data(), text.size())) {
                ++i;
            } else {
                ++refused;
                std::this_thread::yield();
            }
        }
    });
    struct ros2fs_msg m;
    for (unsigned expected = 0; expected < total; ++expected) {
        ASSERT_TRUE(ros2fs_msgq_pop(&q, &m, 2000));
        ASSERT_EQ(std::string(m.data, m.len), std::to_string(expected));
    }
    producer.join();
    EXPECT_EQ(ros2fs_msgq_count(&q), 0u);
}
