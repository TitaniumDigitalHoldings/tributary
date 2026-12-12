# SPDX-License-Identifier: Apache-2.0
# Runs after every project() call (CMAKE_PROJECT_INCLUDE, set by
# qnx-x86_64.cmake). On a Windows host CMake reads qcc's built-in header
# folder as "/usr/include" instead of the SDP's. Packages found there (such
# as OpenSSL, which Fast-DDS's config looks up) then add the SDP's C headers
# as an -isystem folder ahead of libc++'s, and libc++ refuses to build.
# Naming the real folder as built in stops CMake from adding it.
foreach(_lang C CXX)
  list(APPEND CMAKE_${_lang}_IMPLICIT_INCLUDE_DIRECTORIES "${QNX_TARGET}/usr/include")
endforeach()
