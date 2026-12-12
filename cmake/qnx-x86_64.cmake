# SPDX-License-Identifier: Apache-2.0
# Toolchain for our own code and for the projects QNX has no recipe for yet
# (Micro-CDR, the XRCE-DDS Client and Agent): QNX SDP 8.0, x86_64, the same
# compiler options QNX's recipes use (qcc/q++ with -Vgcc_ntox86_64, LLVM
# libc++), so everything links against the dependencies deps.sh built.
set(CMAKE_SYSTEM_NAME QNX)
set(CMAKE_SYSTEM_PROCESSOR x86_64)

set(QNX_HOST "$ENV{QNX_HOST}")
set(QNX_TARGET "$ENV{QNX_TARGET}")
if(NOT QNX_HOST OR NOT QNX_TARGET)
  message(FATAL_ERROR "QNX_HOST and QNX_TARGET must be set (source scripts/env.sh)")
endif()
file(TO_CMAKE_PATH "${QNX_HOST}" QNX_HOST)
file(TO_CMAKE_PATH "${QNX_TARGET}" QNX_TARGET)

set(_exe "")
if(CMAKE_HOST_WIN32)
  set(_exe ".exe")
endif()
set(CMAKE_C_COMPILER "${QNX_HOST}/usr/bin/qcc${_exe}")
set(CMAKE_CXX_COMPILER "${QNX_HOST}/usr/bin/q++${_exe}")
set(CMAKE_C_COMPILER_TARGET gcc_ntox86_64)
set(CMAKE_CXX_COMPILER_TARGET gcc_ntox86_64)
set(CMAKE_AR "${QNX_HOST}/usr/bin/ntox86_64-ar${_exe}" CACHE FILEPATH "archiver")
set(CMAKE_RANLIB "${QNX_HOST}/usr/bin/ntox86_64-ranlib${_exe}" CACHE FILEPATH "ranlib")

set(CMAKE_FIND_ROOT_PATH "${QNX_TARGET}" "${QNX_TARGET}/x86_64")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)

set(CMAKE_PROJECT_INCLUDE "${CMAKE_CURRENT_LIST_DIR}/qnx-project-hook.cmake")
