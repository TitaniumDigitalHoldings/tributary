# Specification: QNX make files for three CMake projects

*The specification the clean-room writer worked from (DECISIONS.md D18), as it was given,
except that the build machine's folders are written `<sdp>` (the QNX SDP) and `<repo>`
(this repository). The writer's `docs/` folder held the saved pages named below;
they are QNX's and Kitware's and are not copied here.*

Written by Room C from its own needs (its build and test scripts) and from
QNX's and CMake's public documentation. It contains no text from any other
set of QNX build files.

## The job

Write, from scratch, the files that let the QNX SDP 8.0 `make` build,
install and clean three CMake projects for QNX OS 8.0, following QNX's
conventions for recursive makefiles (`docs/make_convent*.txt`) and CMake's
rules for cross compiling to QNX (`docs/cmake-toolchains.txt`, section
"Cross Compiling for QNX").

The three projects, by the folder name each gets:

- `Micro-CDR` (eProsima Micro-CDR v2.0.1, C)
- `Micro-XRCE-DDS-Client` (eProsima Micro XRCE-DDS Client v2.4.3, C)
- `Micro-XRCE-DDS-Agent` (eProsima Micro XRCE-DDS Agent v2.4.3, C++)

Their CMake options are in `docs/project-options.txt`.

## Files to write

In `out/<project>/`, for each of the three:

1. `Makefile`: the top of the tree. Running `make` here builds every CPU
   variant below it; `CPULIST` limits which ones.
2. `common.mk`: the rules every variant shares (configure, build, install,
   clean with CMake).
3. `nto-x86_64-o/Makefile` and `nto-aarch64-le/Makefile`: the two variant
   folders (QNX OS on x86_64, and on 64-bit Arm, little endian). Name the
   folders exactly so.
4. A CMake toolchain file for QNX, used by both variants (one file with the
   CPU passed in, or one per CPU: your choice). Name it as you like.

The folder already holds `project_hooks.cmake` (Room C's own file, in
`docs/project_hooks.cmake`; do not change it). CMake must load it at the end
of every `project()` call: pass it as `CMAKE_PROJECT_INCLUDE`.

Every file you write starts with the line
`# SPDX-License-Identifier: Apache-2.0`, then a short comment saying what
the file is for. Plain comments, no em dashes. LF line endings.

Keep the three projects' files as alike as possible; they should differ only
where the projects differ (their options).

## How the files are run (fixed: our test script does exactly this)

From the project's folder, on Windows, in Git Bash:

```
make.exe QNX_PROJECT_ROOT=<source folder> INSTALL_ROOT=<staging folder> \
  USE_INSTALL_ROOT=1 JLEVEL=<n> CPULIST=x86_64 [more variables] clean install
```

- `make.exe`, `qcc.exe`, `q++.exe`, `sh` and the binutils are the SDP's
  (its `host/win64/x86_64/usr/bin`, first in `PATH`). CMake 3.31 and Ninja
  are also in `PATH`.
- `QNX_HOST` and `QNX_TARGET` are set to the SDP's host and target folders.
- `MAKEFLAGS` holds `-I<QNX_TARGET>/usr/include`, so `include qconfig.mk`
  and `include recurse.mk` resolve to the SDP's make files.
- Folders are given in the mixed Windows form, `C:/a/b`.
- The files must also work unchanged with a Linux-hosted SDP: no hard-coded
  `.exe` names, no Windows-only commands. On a Windows host the SDP's tools
  do carry `.exe` (`qcc.exe`, `ntox86_64-ar.exe` and so on).

The variables, as our scripts set them:

| Variable | Meaning | If not set |
|---|---|---|
| `QNX_PROJECT_ROOT` | the project's source folder (holds its top `CMakeLists.txt`) | stop with a clear error |
| `INSTALL_ROOT` | the root of the installed tree | the SDP's `QNX_TARGET` |
| `USE_INSTALL_ROOT` | QNX's switch to install into `INSTALL_ROOT` (always 1 in our runs) | as QNX's make files treat it |
| `PREFIX` | the install prefix as seen on the target | `/usr/local` |
| `JLEVEL` | parallel jobs for the CMake build | 1 |
| `CPULIST` | the CPUs to build (QNX's own variable) | every variant folder |
| `BUILD_TESTING` | `ON` builds the project's upstream unit tests | `OFF` |
| `FLAGS` | extra flags for the C and the C++ compiler | none |
| `EXTRA_CMAKE_ARGS` | extra arguments for the CMake configure step | none |

`EXTRA_CMAKE_ARGS` goes onto the `cmake` command line as it is, so the shell
that runs the recipe removes its quotes: our values hold `;` lists quoted for
that shell, for example
`"-DCMAKE_PREFIX_PATH=C:/x/staging/x86_64/usr/local;C:/x/deps"`.

## What the targets do

- `all` (the default): configure with CMake if the variant has no
  configured build folder yet, then build.
- `install`: build, then install.
- `clean`: remove the variant's build folder.
- `make clean install` at the top runs both in every variant `CPULIST`
  allows, in that order.

The build folder of a variant is `build`, inside the variant folder
(`nto-x86_64-o/build`). Our test script takes the built unit test programs
from `nto-x86_64-o/build/test`. Use the Ninja generator.

## Where files install

Into `<INSTALL_ROOT>/<cpu folder><PREFIX>`, for example
`C:/x/staging/x86_64/usr/local`, where the CPU folder is the SDP's name for
the CPU (`x86_64`, `aarch64le`).

Set `CMAKE_INSTALL_PREFIX` to that full folder, rather than installing with
a prefix of `/usr/local` under a `DESTDIR`. Why: the next project's
configure finds this one's exported CMake package in the staging folder
(the Client finds Micro-CDR there), and the package files must describe
where the files really are.

## CMake settings for every project

- `CMAKE_BUILD_TYPE=Release`.
- The toolchain file, with the variant's CPU.
- `CMAKE_PROJECT_INCLUDE=<the project folder>/project_hooks.cmake`.
- `FLAGS`, when set, added to `CMAKE_C_FLAGS` and `CMAKE_CXX_FLAGS`.
- The install folder above in `CMAKE_PREFIX_PATH`, so a project installed
  earlier into the same staging folder is found. `EXTRA_CMAKE_ARGS` may add
  more folders (our scripts add a folder of prebuilt dependencies: Fast-DDS,
  Fast-CDR, spdlog, googletest). Packages in these folders, which are on the
  build machine and outside the SDP, must be found.
- `BUILD_TESTING` mapped onto the project's own test option.

## Per project

- **Micro-CDR:** a static library (`BUILD_SHARED_LIBS=OFF`);
  `UCDR_SUPERBUILD=OFF`; tests and examples off (its tests need its
  superbuild); installed directly under the prefix, not into a versioned
  folder of its own (`UCDR_ISOLATED_INSTALL=OFF`), so the Client finds it.
- **Micro XRCE-DDS Client:** a static library; `UCLIENT_SUPERBUILD=OFF`;
  `UCLIENT_BUILD_TESTS` from `BUILD_TESTING`; examples off;
  `UCLIENT_PROFILE_DISCOVERY=ON`; `UCLIENT_PROFILE_CAN=OFF` (QNX has no
  SocketCAN). It needs Micro-CDR from the staging folder.
- **Micro XRCE-DDS Agent:** a shared library (`BUILD_SHARED_LIBS=ON`) and
  its executable (`UAGENT_BUILD_EXECUTABLE=ON`); `UAGENT_SUPERBUILD=OFF`;
  `UAGENT_BUILD_TESTS` from `BUILD_TESTING`; Fast-DDS, Fast-CDR and spdlog
  found on the system (`UAGENT_USE_SYSTEM_FASTDDS=ON`,
  `UAGENT_USE_SYSTEM_FASTCDR=ON`, `UAGENT_USE_SYSTEM_LOGGER=ON`);
  `UAGENT_SOCKETCAN_PROFILE=OFF` (Linux's CAN API); `UAGENT_P2P_PROFILE=OFF`
  (it would build the Client into the Agent).

## The toolchain file

From CMake's documentation and our needs:

- `CMAKE_SYSTEM_NAME` is `QNX`; `CMAKE_SYSTEM_PROCESSOR` is the variant's
  CPU (`x86_64` or `aarch64`).
- C with `qcc`, C++ with `q++`, each with its compiler target for the CPU
  (`gcc_ntox86_64`, `gcc_ntoaarch64le`). Keep q++'s default C++ library
  (LLVM libc++ on SDP 8.0); our prebuilt dependencies use it.
- `QNX_HOST` and `QNX_TARGET` come from the environment; stop with a clear
  error if either is missing.
- The SDP's target folder is the sysroot. Programs are found on the host;
  headers, libraries and packages in the target folders and in the folders
  of `CMAKE_PREFIX_PATH`.
- It must work on a Windows-hosted SDP, where the archiver and the other
  binutils are `nto<cpu>-ar.exe` and so on.

## What you may read

- This file, and everything in `docs/` (saved copies of QNX's "Conventions
  for Recursive Makefiles and Directories" chapter and its sub-pages, CMake's
  cmake-toolchains(7), each project's option list, our `project_hooks.cmake`).
- The SDP's own make include files, which your files include:
  `<sdp>/target/qnx/usr/include/qconfig.mk`, `recurse.mk`
  and `mk/*.mk` there.
- CMake's own modules (for example `Platform/QNX.cmake`) in
  `<repo>/build/tools/venv/Lib/site-packages/cmake/data/share/cmake-3.31/Modules/`.

## What you must not read or use

- Any copy of qnx-ports/build-files or of any other project's QNX build
  files, on this machine or on the internet.
- The repository `<repo>` and its
  history (other than CMake's modules folder above, and the output that
  `try.sh` prints).
- The network. Work from these files only.

## Trying your files

`bash try.sh <project>` (in Git Bash, from this folder) runs `make` on
`out/<project>` exactly as our test script does, into `staging/`, and
prints all of make's and CMake's output. Build `Micro-CDR` first, then the
Client, then the Agent (each needs the ones before it in `staging/`).

When all three build and install, list what is in `staging/` and say in a
few lines how each file works. Room C then runs its own checks (the ports
built by its test script, the installed Agent and the unit tests run on
QNX) and sends you only the output of any check that fails.
