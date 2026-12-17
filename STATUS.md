# Project handoff · 1.0.0

The Cabinet is ready for local use on macOS 14 or newer. The Apple Silicon release is ad hoc signed. Developer ID signing, notarization and automatic updates remain future work.

## Since the 1.0.0 release

The [current source](CHANGELOG.md#unreleased) also refreshes explicitly watched game folders under hidden parent directories. This matters when a game project lives in a nested workspace. The fix is pending the next packaged release.

The current checkout passed 48 Swift tests, including the optional public release import run separately, and four starter tests. The [README screenshots](README.md#inside-the-app) show a sample collection with USB disabled and the embedded player. The games live in independent repositories.

## Starting another game

Use the [game development skill](Skills/chromatic-game-development/SKILL.md) and [starter](Starter/README.md) in a separate game repository. The manifest makes an unbuilt project discoverable. Publish the exact tested candidate with its SHA-256. The Cabinet watches for the manifest change. Keep the app and game histories independent. See [architecture](ARCHITECTURE.md), [manifest](MANIFEST.md), [player](EMULATOR.md), [USB](HARDWARE.md) and [testing](TESTING.md).

## Release evidence

- The local release run passed 47 Swift tests with optional coverage enabled and four starter tests. The package was inspected at standard and compact sizes. The archive carries only the Mac app, validator, icon, bundle metadata, signature and emulator notice.
- A user-operated write during the preview received a matching vendor success result. The 1.0 release tests used simulated writes and verified receipt presentation, reconnect, refusal and recovery. No new cartridge write was performed for the release.
- Neither USB discovery nor a saved receipt establishes current cartridge contents. Read-back, console boot, physical controls, speaker output and cartridge save compatibility remain unverified. Save archive imports are manual.
- Preserve the pending operation and private app data across upgrades. Never replay a write. A new physical test requires direct authorization for the intended device, exact homebrew artifact and erase risk.

Before a future release run the full tests and review the packaged app on a Mac. Keep personal QA material outside Git. Track remaining work in the [roadmap](ROADMAP.md).
