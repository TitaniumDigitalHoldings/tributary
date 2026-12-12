# SPDX-License-Identifier: Apache-2.0
# Loads QNX's own toolchain file for a port (path in the environment variable
# QNX_RECIPE_TOOLCHAIN, so CMake's try_compile projects see it too). QNX's
# files are written for a Linux host; on a Windows host the SDP's tools end
# in ".exe", which those files never append. See DECISIONS.md D4.
# Nested builds (ExternalProject) get this file but not the processor, and
# QNX's files build the compiler's -V option from it.
if(NOT CMAKE_SYSTEM_PROCESSOR)
  set(CMAKE_SYSTEM_PROCESSOR x86_64)
endif()
include("$ENV{QNX_RECIPE_TOOLCHAIN}")
if(CMAKE_HOST_WIN32)
  set(_bin "${QNX_HOST}/usr/bin")
  set(CMAKE_C_COMPILER "${_bin}/qcc.exe")
  set(CMAKE_CXX_COMPILER "${_bin}/q++.exe")
  set(CMAKE_ASM_COMPILER "${_bin}/qcc.exe")
  set(CMAKE_AR "${_bin}/ntox86_64-ar.exe" CACHE FILEPATH "archiver" FORCE)
  set(CMAKE_RANLIB "${_bin}/ntox86_64-ranlib.exe" CACHE FILEPATH "ranlib" FORCE)
endif()
