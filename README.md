# The Cabinet

A local-first macOS library for homebrew games on the ModRetro Chromatic.

The Cabinet is in development. The first milestone is to discover games from
local folders, display their artwork and build status, and identify the exact
ROM selected for preview or installation.

## Design commitments

- Games keep their own repositories and build tools. The library can discover
  new builds without modifying source files or running imported scripts.
- Local games stay available offline. Personal collections, saves, and device
  history stay on the player's Mac.
- Connecting a device or discovering a build never starts a cartridge write.
  Installation requires a deliberate choice of game, version, and target.
- The library distinguishes a successful write from a verified boot and
  explains what happens to save data before installation.
