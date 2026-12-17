# Architecture decision record · December 2026

The Cabinet targets macOS 14 and later. The app and validator build with Swift Package Manager. No service, sign-in, network listener, scripting engine or chat session runs the library.

| Option | Desktop and USB | Cost and portability |
| --- | --- | --- |
| SwiftUI, AppKit, Swift actors | Native panels, Finder, menus, GameController, file events and Process | System frameworks, low startup overhead, straightforward .app packaging. UI is Mac-specific. |
| Tauri and Rust | Good isolation with carefully scoped commands, custom web UI | Portable, adds a web view, IPC and a second toolchain |
| Electron | Broad design and emulator options, native work in main process | Portable, higher distribution size and ongoing Chromium patch burden |
| Browser and companion | Two separately permissioned surfaces for files and hardware | Requires companion lifecycle and strong origin checks even offline |
| Qt | Native process control, portable C++ | Extra runtime, licensing and packaging work for a Mac-first product |

Choose SwiftUI with AppKit for desktop integration and a pinned, locally compiled C emulator. These resource tradeoffs are engineering judgments, not benchmark measurements. Keep game repositories independent through a language-neutral data contract.

## Data and trust boundaries

1. Configured local roots feed a bounded scanner and a debounced watcher. Repository contents are data only. No build commands, plugins, shell snippets or custom URL schemes are read from manifests.
2. CabinetCore validates and snapshots games. Store ROMs by SHA-256 in a private vault and maintain an atomic, versioned local index. Treat invalid or missing source as a reason to preserve a prior good copy. A separate preference file binds collections, pins and play history to stable IDs. A desktop session holds a nonblocking exclusive directory lock for the library lifetime. A second instance cannot start watchers, connect a device or replace library data. The hardware journal has a separate lock.
3. Player and Hardware consume the same immutable selection. The native emulator keeps its own battery state. Physical saves, manual exports and emulator files are separate domains.
4. USB uses only the installed ModRetro plugin's documented public tools through local stdio. No redistribution of the vendor executable. Keep selection, fresh inspection, consent, original operation tracking and save warnings on that boundary. See [hardware](HARDWARE.md).
5. Optional release checks contact GitHub for explicitly enabled public repositories. The player can operate entirely offline. Downloaded ROMs undergo local validation. Only a player action may start playback or open a write review.

## Evidence

The installed ModRetro plugin's **Play your game on a Chromatic**, **Public tools** section documents the persistent device MCP client and workspace boundary. The [official updater](https://support.modretro.com/en_us/chromatic-firmware-updater-ryhoYnzCx) handles activation and compatible save transfers. The [binjgb source](https://github.com/binji/binjgb) supplies a portable in-memory core. Release metadata follows [GitHub's release API](https://docs.github.com/en/rest/releases/releases).

The [leaderboard](LEADERBOARD.md) joins player positions by game ID and council reviews by game ID plus the selected ROM digest. A separate local validator merges review evidence under a writer lock. The app never launches the external review workflow or accepts scores from a game manifest.

The local inventory and test captures stay outside source control. The game contract, player, USB client and presentation have separate targets so a platform port can reuse the schema and emulator.
