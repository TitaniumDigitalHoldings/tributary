# Upstream contributions

Opened December 14, 2026. The files here are the texts as drafted; the pull
requests and the issue on GitHub are the live versions.

| Text | Opened as | What it carries |
|---|---|---|
| [PR-eprosima-client.md](PR-eprosima-client.md) | [eProsima/Micro-XRCE-DDS-Client#432](https://github.com/eProsima/Micro-XRCE-DDS-Client/pull/432) | 4 patches: QNX build, one header, one test guard, zeroed buffers |
| [PR-eprosima-agent.md](PR-eprosima-agent.md) | [eProsima/Micro-XRCE-DDS-Agent#426](https://github.com/eProsima/Micro-XRCE-DDS-Agent/pull/426) | 4 patches: QNX build and the serial transport on QNX, rebased onto the Agent's master |
| [ISSUE-eprosima-client-fatigue.md](ISSUE-eprosima-client-fatigue.md) | [eProsima/Micro-XRCE-DDS-Client#433](https://github.com/eProsima/Micro-XRCE-DDS-Client/issues/433) | the serial fatigue test that loses 2 frames |
| [PR-qnx-ports-build-files.md](PR-qnx-ports-build-files.md) | [qnx-ports/build-files#386](https://github.com/qnx-ports/build-files/pull/386) | 3 ports: Micro-CDR, Client, Agent |
| [PR-qnx-ports-aports.md](PR-qnx-ports-aports.md) | [qnx-ports/aports#996](https://github.com/qnx-ports/aports/pull/996) | 3 aports, waiting on a fast-dds package |

## The Agent's tests on the rebased pull request

The Agent pull request (#426) is rebased onto the Agent's current master
(9aa21cb, v3.0.2) with Fast DDS 3.3.1. Tested there on QNX 8.0 x86_64 in QEMU,
10 of its 11 unit test programs pass. In `agent-unit-tests`, 11 of 17 tests
pass and 6 fail: `CreatePublisherByXml`, `CreateSubscriberByXml`, `CreateDataWriterByRef`, `CreateDataWriterByXml`, `CreateDataReaderByRef` and `CreateDataReaderByXml`. The same six fail on Linux (Ubuntu 24.04) on
unpatched master, so our changes do not cause them. #426 says so, and notes
that upstream CI does not show them because its test filter matches none of
these parameterized tests. The v2.4.3 port this repository builds passes all
of the Agent's tests (README.md).
