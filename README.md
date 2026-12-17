# The Cabinet

A native macOS library for original Game Boy and Game Boy Color games. Browse a shelf of illustrated covers, choose a build and play it offline. Connect a ModRetro Chromatic to review that same build for installation.

## First launch

Open **The Cabinet.app** from Applications. The Cabinet checks the top level of `~/Projects` and its direct children. Use **Add games** to watch another folder or import homebrew ROMs. You can also drop folders, manifests or ROM files into the library. A project can appear before it has a playable build.

- Search with ⌘F, open a cover, then choose **Play in emulator**. The defaults are arrows to move, Z for A, X for B, Space for Select and Return for Start. Esc pauses the emulator. See [player controls and local saves](EMULATOR.md).
- Use the version menu or **Builds & project** to choose another copy. A pin remembers your preferred digest for the next launch. The original game files can go offline after import.
- Open the game menu for favorites, collections and hiding. Library settings show import issues, watched folders and the private library location. ⌘R refreshes manually. The View menu offers standard and compact window sizes.
- **Builds & project → Releases** checks public GitHub releases on request. Opt in separately for launch checks. Only published ROM assets with a matching SHA-256 and a valid Game Boy header can be imported. No auto-downloads or automatic installs.

## Before switching cartridges

**Flash to Chromatic** opens a review. There is no default device and no write on connection. Check the ROM, version, target and consent controls. Writing erases the existing game and may lose saves. The plugin cannot automatically back up the cartridge. Keep a manual backup from ModRetro Updater’s Cart Clinic when supported. Use **Save archive** under the exact game and version that produced the file. Check [hardware setup, evidence and recovery](HARDWARE.md) before installation.

The library and player work without Codex, USB, Node, a development server or an account. Hardware uses the separately installed ModRetro Chromatic plugin and a compatible Node runtime. This preview has only simulated write verification.

## Build on macOS

Use a Mac with macOS 14 or newer, Xcode with Swift 5.10 or newer, and the standard macOS command-line utilities. The tested build used Xcode with Swift 6.4.4 on Apple Silicon. No Swift dependencies need downloading. The pinned emulator sources and their [MIT notice](Sources/CBinjGB/LICENSE.txt) are included.

```sh
swift test
scripts/package
```

Packaging prints the paths to a local, ad hoc signed app and a ZIP for the build Mac’s architecture. Copy the app into your Applications folder. The package includes a standalone validator under Contents/MacOS. No Developer ID signing or notarization is included. Build from reviewed source for local use. Keep macOS security protections enabled.

## Make a new game

From this checkout run `scripts/new-game moon-post "Moon Post"`. The independent project appears as in development immediately. Its publishing helper stages verified artifacts without running discovered code. Read the [starter kit](Starter/README.md), [manifest contract](MANIFEST.md) and [JSON schema](schema/cabinet.schema.json).

The optional [game development](Skills/chromatic-game-development/SKILL.md) and [library maintenance](Skills/cabinet-management/SKILL.md) skills are scoped to Chromatic projects. Install their folders with the Codex skill installer, then start a new session. Ask for `$chromatic-game-development` when creating a game or `$cabinet-management` to audit a collection. The starter also carries project-specific instructions. No global agent instructions or Codex session history are needed.

## Development

[Status](STATUS.md) · [Architecture](ARCHITECTURE.md) · [Design](DESIGN.md) · [Security](SECURITY.md) · [Testing](TESTING.md) · [Contributing](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) · [Changes](CHANGELOG.md)
