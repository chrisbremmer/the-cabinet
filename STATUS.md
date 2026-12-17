# Project handoff · 0.1.0 preview

The SwiftPM targets build a macOS 14+ app and a stand-alone manifest validator. The game projects own their metadata. The Cabinet owns only private copies, selections, archives and preferences. See [the architecture](ARCHITECTURE.md), [manifest](MANIFEST.md), [player](EMULATOR.md), [USB rules](HARDWARE.md) and [test guide](TESTING.md).

The native library, embedded emulator, public GitHub releases, confirmed installation workflow and game starter are implemented. USB verification beyond discovery and ROM inspection is simulated. No physical write, cartridge read-back, on-device boot, save transfer, physical controller or speaker qualification is claimed. This is an ad hoc local build. Distribution signing and notarization remain open.

Before further changes run the tests, review the privacy boundary and check the package on a Mac. Keep personal QA material outside Git. The next hardware qualification requires separate authorization for the exact target, binary and erase risk. Never interpret this handoff as that authorization.
