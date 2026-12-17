# The Cabinet

A native macOS app for Game Boy and Game Boy Color homebrew. Browse your collection, play a build offline, and review that same build for a ModRetro Chromatic cartridge.

**[Download v1.0.0 for Apple Silicon](https://github.com/chrisbremmer/the-cabinet/releases/tag/v1.0.0)** · [Quick start](#play-your-first-game) · [Project status](#project-status) · [Build from source](#build-on-macos) · [Add your own game](#make-a-new-game)

![The Cabinet in grid view, showing Buttonbug, Cinder Comet, Tidal Redline and Wickwing with their versions and development status](docs/screenshots/library.png)

*The sample collection shows four independent homebrew projects. The app ships without games. The illustrated covers are promotional art.*

## Play your first game

1. **Install on macOS 14 or later.** Download the [Apple Silicon ZIP](https://github.com/chrisbremmer/the-cabinet/releases/download/v1.0.0/The-Cabinet-macOS-arm64.zip) and [SHA-256 file](https://github.com/chrisbremmer/the-cabinet/releases/download/v1.0.0/The-Cabinet-macOS-arm64.zip.sha256). Verify the archive, unzip it and move **The Cabinet.app** to Applications. The build is ad hoc signed and lacks Apple notarization. If macOS blocks it, keep security protections enabled and [build locally](#build-on-macos).
2. **Add a game.** Drag a homebrew `.gb` or `.gbc` file into the window, or choose **Add games → Import ROM**. For a playable example, get `cinder-comet.gbc` from [Cinder Comet v1.1.0](https://github.com/chrisbremmer/cinder-comet/releases/tag/v1.1.0).
3. **Open the game and choose Play in emulator.** Use the arrow keys to move, **Z** for A, **X** for B, **Return** for Start, **Space** for Select and **Esc** to pause. [Player guide](EMULATOR.md)

Local play works offline without a console, account, Codex session or development server.

<details>
<summary>Verify the download or upgrade an existing installation</summary>

Run this in the folder containing both downloads. Check for an `OK` result before opening the archive.

```sh
shasum -a 256 -c The-Cabinet-macOS-arm64.zip.sha256
```

When upgrading, let any device operation finish and quit the old app before replacing it. Leave the library in Application Support intact.

</details>

## Inside the app

| Choose a build | Play offline |
| --- | --- |
| [![Buttonbug details with a development build, controls and gameplay captures](docs/screenshots/detail.png)](docs/screenshots/detail.png) | [![Tidal Redline running in the embedded player with volume, pause, restart and screenshot controls](docs/screenshots/player.png)](docs/screenshots/player.png) |
| Pin a version, read the controls and browse captures. | Remap buttons, connect a controller or take a screenshot. |

- **Find a game.** Search with ⌘F, switch to the [compact list](docs/screenshots/list.png), or filter by favorites, recent play, collections and development status. Press ⌘R to refresh.
- **Compare your picks.** On the current source build, [Leaderboard](LEADERBOARD.md) puts your order beside three agent reviews per game. Click a score for a private design experiment, then [compare the next build](LEADERBOARD.md#from-a-review-to-the-next-build) by feel, depth and replay. [Sample leaderboard](docs/screenshots/leaderboard.png)
- **Keep a playable copy.** Imported builds are stored locally by SHA-256. You can play a previous build even when its source folder goes offline.
- **Follow releases.** Open **Builds & project → Releases** for a linked public GitHub project. Choose whether to import an eligible ROM with a matching checksum. Automatic checks are opt-in.

## Project status

| Area | Where it stands |
| --- | --- |
| [v1.0.0](https://github.com/chrisbremmer/the-cabinet/releases/tag/v1.0.0) | The Mac app, local player, project discovery, version history, USB review and manual save archive have shipped. |
| [On main](CHANGELOG.md#unreleased) | The [leaderboard](LEADERBOARD.md), optional council workflow and refresh fix for explicitly watched nested folders are available from source. The v1.0.0 download predates these changes. |
| [Next](ROADMAP.md) | Broader Mac, controller and accessibility testing. Developer ID signing, notarization and automatic updates remain open. |

[Verification record](STATUS.md) · [Mac build and test runs](https://github.com/chrisbremmer/the-cabinet/actions/workflows/verify.yml) · [Changelog](CHANGELOG.md)

## Before switching cartridges

**Writing erases the current game and may erase saves.** The Cabinet cannot automatically back up or restore cartridge saves. Use ModRetro Updater’s Cart Clinic where supported. **Save archive** stores manual backups separately from emulator saves.

USB requires the separately installed ModRetro Chromatic plugin, Node.js, a compatible cartridge and a USB data cable. **Flash to Chromatic** opens a review. Check the selected device, version and ROM digest before giving erase and write consent. Connecting a console or importing a game never starts a write.

A vendor success receipt records a past operation. It cannot establish the cartridge’s current contents or confirm that the game boots. The automated tests use simulated devices. [Hardware setup, save handling and recovery](HARDWARE.md)

## Build on macOS

Use macOS 14 or later, Git and Xcode with Swift 5.10 or newer. The emulator source and its [MIT notice](Sources/CBinjGB/LICENSE.txt) are included.

```sh
git clone https://github.com/chrisbremmer/the-cabinet.git
cd the-cabinet
swift test
scripts/package
```

The packaging script verifies the app signature and archive contents, then prints the output location. The folder contains the app, a ZIP for the build Mac’s architecture and its checksum. The app includes the standalone `cabinet-validate` tool.

## Make a new game

Each game lives in its own repository. From a checkout of The Cabinet, use the [starter kit](Starter/README.md) to create a project with a `cabinet.json` manifest, artwork guides, tests and a release workflow.

```sh
scripts/new-game moon-post "Moon Post"
```

The Cabinet watches `~/Projects` and its direct children by default. Use **Add games → Watch folder** for another location. A valid manifest puts a project on the shelf before its first build. Publish a tested ROM and its checksum using the starter’s helper to make the game playable. The Cabinet never runs build commands from discovered projects.

[Buttonbug](https://github.com/chrisbremmer/buttonbug) and [Starlace](https://github.com/chrisbremmer/starlace) are working examples from game jams. Both include original artwork, gameplay captures, build instructions and controller replay tests. The jam workflow runs separately from the app.

| For contributors | Start here |
| --- | --- |
| Integrate a game | [Manifest guide](MANIFEST.md) · [JSON schema](schema/cabinet.schema.json) |
| Work on the app | [Architecture](ARCHITECTURE.md) · [Design](DESIGN.md) · [Security](SECURITY.md) |
| Test or contribute | [Testing](TESTING.md) · [Contributing](CONTRIBUTING.md) · [Project instructions](AGENTS.md) |
| Use optional Codex skills | [Game development](Skills/chromatic-game-development/SKILL.md) · [Library maintenance](Skills/cabinet-management/SKILL.md) · [Council reviews](Skills/cabinet-council/SKILL.md) |

To use either skill, install its folder with the Codex skill installer and start a new session. Ask for `$chromatic-game-development` to create a game or `$cabinet-management` to audit a collection.
