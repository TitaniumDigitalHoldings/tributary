/* SPDX-License-Identifier: Apache-2.0 */
#include <gtest/gtest.h>

#include <string>

extern "C" {
#include "topic_name.h"
}

TEST(TopicName, AcceptsRos2Names)
{
    for (const char *name : {"chatter", "robot/status", "a", "Joint_states", "a1/b2/c3", "x_y_z"}) {
        EXPECT_TRUE(ros2fs_topic_name_valid(name)) << name;
    }
}

TEST(TopicName, RejectsBadNames)
{
    for (const char *name : {"", "/chatter", "chatter/", "a//b", "1abc", "a/1b", "_a", "a_", "a__b",
                             "a_/b", "a-b", "a b", "a.b", ".status", "..", "a\nb"}) {
        EXPECT_FALSE(ros2fs_topic_name_valid(name)) << name;
    }
    EXPECT_FALSE(ros2fs_topic_name_valid(nullptr));
}

TEST(TopicName, EnforcesTheLengthLimit)
{
    std::string longest(ROS2FS_TOPIC_MAX, 'a');
    EXPECT_TRUE(ros2fs_topic_name_valid(longest.c_str()));
    longest.push_back('a');
    EXPECT_FALSE(ros2fs_topic_name_valid(longest.c_str()));
}

TEST(TopicName, MapsToTheRos2WireName)
{
    char out[ROS2FS_TOPIC_MAX + 4];
    ASSERT_TRUE(ros2fs_dds_topic_name("robot/status", out, sizeof(out)));
    EXPECT_STREQ(out, "rt/robot/status");

    std::string longest(ROS2FS_TOPIC_MAX, 'a');
    ASSERT_TRUE(ros2fs_dds_topic_name(longest.c_str(), out, sizeof(out)));
    EXPECT_EQ(std::string(out), "rt/" + longest);
}

TEST(TopicName, RefusesASmallBufferOrABadName)
{
    // "rt/chatter" needs 11 bytes with its NUL.
    char out[16] = "keep";
    EXPECT_FALSE(ros2fs_dds_topic_name("chatter", out, 10));
    EXPECT_STREQ(out, "keep");
    EXPECT_TRUE(ros2fs_dds_topic_name("chatter", out, 11));
    EXPECT_STREQ(out, "rt/chatter");
    EXPECT_FALSE(ros2fs_dds_topic_name("bad name", out, sizeof(out)));
    EXPECT_FALSE(ros2fs_dds_topic_name("chatter", nullptr, 64));
}
