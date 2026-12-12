/* SPDX-License-Identifier: Apache-2.0 */
#include <gtest/gtest.h>

#include <string>

extern "C" {
#include "topics.h"
}

class Topics : public ::testing::Test
{
  protected:
    void SetUp() override { ASSERT_EQ(ros2fs_topics_init(&t), 0); }
    void TearDown() override { ros2fs_topics_destroy(&t); }
    struct ros2fs_topics t;
};

TEST_F(Topics, AddsOnceAndFindsAgain)
{
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "chatter"), 0);
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "robot/status"), 1);
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "chatter"), 0);
    char name[ROS2FS_TOPIC_MAX + 1];
    ASSERT_TRUE(ros2fs_topics_name(&t, 1, name, sizeof(name)));
    EXPECT_STREQ(name, "robot/status");
}

TEST_F(Topics, RefusesInvalidNamesAndAFullTable)
{
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "bad name"), -1);
    for (int i = 0; i < ROS2FS_TOPICS_MAX; ++i) {
        std::string name = "t" + std::to_string(i);
        EXPECT_EQ(ros2fs_topics_find_or_add(&t, name.c_str()), i);
    }
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "one_more"), -1);
    EXPECT_EQ(ros2fs_topics_find_or_add(&t, "t3"), 3);
}

TEST_F(Topics, NameLookupChecksBounds)
{
    char name[4];
    EXPECT_FALSE(ros2fs_topics_name(&t, 0, name, sizeof(name)));
    ASSERT_EQ(ros2fs_topics_find_or_add(&t, "chatter"), 0);
    EXPECT_FALSE(ros2fs_topics_name(&t, 0, name, sizeof(name)));
    EXPECT_FALSE(ros2fs_topics_name(&t, 0, nullptr, 64));
}

TEST_F(Topics, FindNeverAdds)
{
    EXPECT_EQ(ros2fs_topics_find(&t, "chatter"), -1);
    EXPECT_EQ(ros2fs_topics_find(&t, nullptr), -1);
    ASSERT_EQ(ros2fs_topics_find_or_add(&t, "chatter"), 0);
    EXPECT_EQ(ros2fs_topics_find(&t, "chatter"), 0);
    EXPECT_EQ(ros2fs_topics_find(&t, "other"), -1);
    EXPECT_EQ(t.count, 1u);
}
