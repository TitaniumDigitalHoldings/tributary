# Draft PR: qnx-ports/aports

**Title:** extra/micro-cdr, extra/micro-xrce-dds-client, extra/micro-xrce-dds-agent: new

## Summary

The same three projects as the build-files ports, as aports for QNX
Developer Desktop, with the same upstream patches.

**Prerequisite:** `micro-xrce-dds-agent` needs Fast-DDS 2.14 as a package
(`fast-dds-dev`). Today Fast-DDS 2.14.5 is built inside `extra/ros2-jazzy`, so
a `fast-dds` aport would have to come first. It could use the qnx-ports
`qnx_v2.14.4` branch, as the build-files port does. `micro-cdr` and
`micro-xrce-dds-client` have no such dependency.

## Testing

- **Not built with abuild:** we had no QNX Developer Desktop.
- **What was checked:**
  - every sha512 matches;
  - the patches are byte-for-byte the build-files ports' copies;
  - every patch applies to the tagged release.
- The same sources and options were built and tested on QNX 8.0 with the
  build-files ports.
- **One check exclusion:** the Client's `check()` skips the serial transport
  test, for the reason in its README.
