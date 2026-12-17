# Project handoff · 0.1.1 preview

The SwiftPM targets build a macOS 14+ app and a stand-alone manifest validator. The game projects own their metadata. The Cabinet owns only private copies, selections, archives and preferences. See [the architecture](ARCHITECTURE.md), [manifest](MANIFEST.md), [player](EMULATOR.md), [USB rules](HARDWARE.md) and [test guide](TESTING.md).

The native library, embedded emulator, public GitHub releases, confirmed installation workflow and game starter are implemented. USB verification beyond discovery and ROM inspection is simulated. No physical write, cartridge read-back, on-device boot, save transfer, physical controller or speaker qualification is claimed. This is an ad hoc local build. Distribution signing and notarization remain open.

The 0.1.1 launcher restores system utility lookup for the vendor process. Tests cover the restricted environment and simulated identity failures across relaunch. A successful lookup alone cannot confirm that the vendor's identity check or a cartridge write will succeed. See [recovery guidance](HARDWARE.md#if-the-tool-could-not-determine-the-current-user-id).

Before further changes run the tests, review the privacy boundary and check the package on a Mac. Keep personal QA material outside Git. The next hardware qualification requires separate authorization for the exact target, binary and erase risk. Never interpret this handoff as that authorization.
