# SPDX-License-Identifier: Apache-2.0
cmake_minimum_required(VERSION 3.16)
project(micro_ros_bridge C CXX)

# Our code: the /dev/ros2 resource manager and its tests. On QNX it links the
# Micro XRCE-DDS Client that scripts/xrce.sh builds; the pure parts (topic
# names, the queue) also build on a Linux host for the static checks.
set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

option(ROS2FS_BUILD_TESTS "Build the unit tests" ON)
add_compile_options(-Wall -Wextra -Werror)

add_library(ros2fs_core STATIC
  src/ros2fs/topic_name.c
  src/ros2fs/msgq.c
  src/ros2fs/topics.c)
target_include_directories(ros2fs_core PUBLIC src/ros2fs)
find_package(Threads REQUIRED)
target_link_libraries(ros2fs_core PUBLIC Threads::Threads)

if(CMAKE_SYSTEM_NAME STREQUAL "QNX")
  find_package(microxrcedds_client REQUIRED)
  add_executable(ros2fs src/ros2fs/ros2fs.c src/ros2fs/publisher.c)
  target_link_libraries(ros2fs PRIVATE ros2fs_core microxrcedds_client)
  install(TARGETS ros2fs RUNTIME DESTINATION bin)

  # Checks a running ros2fs through real open() and write() calls.
  add_executable(ros2fs_integration tests/ros2fs_integration.c)
  install(TARGETS ros2fs_integration RUNTIME DESTINATION bin)

  # A high-priority writer for the kernel-trace evidence (scripts/trace.sh).
  add_executable(writer_load tools/writer_load.c)
  add_executable(cpu_hog tools/cpu_hog.c)
  install(TARGETS writer_load cpu_hog RUNTIME DESTINATION bin)

  # A test tool: reads one ROS 2 topic straight from DDS with Fast-DDS.
  find_package(fastcdr REQUIRED)
  find_package(fastrtps REQUIRED)
  add_executable(dds_echo tools/dds_echo.cpp)
  target_link_libraries(dds_echo PRIVATE fastrtps fastcdr)
  install(TARGETS dds_echo RUNTIME DESTINATION bin)
endif()

if(ROS2FS_BUILD_TESTS)
  find_package(GTest REQUIRED)
  add_executable(ros2fs_unit_tests tests/topic_name_test.cpp tests/msgq_test.cpp tests/topics_test.cpp)
  target_link_libraries(ros2fs_unit_tests PRIVATE ros2fs_core GTest::gtest_main)
  install(TARGETS ros2fs_unit_tests RUNTIME DESTINATION bin)
endif()
