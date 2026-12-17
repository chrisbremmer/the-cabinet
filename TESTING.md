# Verification

Run `swift test` at the project root. No physical device is required. The default tests use ephemeral folders, synthetic ROMs and an in-process simulated plugin. The player, file watcher, persistence and selection logic are production code.

- CabinetCoreTests cover metadata-only projects, version and extension checks, malformed files and media, unsafe paths, duplicates, moves, missing repositories, index migrations, interrupted updates and live file notifications.
- PlayerTests cover framebuffer and audio timing, exact ROM identity, restart, remapping, screenshots, battery integrity and save conflicts.
- HardwareTests cover selection, expiry, duplicate players, disconnects, consent, concurrent attempts, refusal, lost replies, uncertain outcomes, original-request recovery and archive integrity. The end-to-end test creates a project under a live watcher, observes its empty development build list, publishes a valid ROM and opens the resulting vault digest in the real player. A simulated device inspects and writes the same digest and reports a matching result while physical play remains unverified.
- IntegrationTests cover browsing, local preferences, missing pins, selection changes during review, startup with USB disabled, GitHub asset eligibility and optional real UI rendering and release import.

The plugin launch test runs only `/usr/bin/which` with the app's restricted child environment. It verifies that macOS system utilities resolve ahead of Homebrew without executing them or reading a machine identifier. A synthetic identity error checks that relaunch, refresh and acknowledgment preserve the original failure and never repeat a write.

In a Git checkout, `StarterOnboardingTests` scaffolds an independent repository, observes its first build through the watcher, moves the project offline and boots the vault copy after reopening. Source archives without Git history skip this test. `ImportProgressTests` play a battery fixture before project discovery and verify the saved byte after an offline restart. `LibrarySessionTests` check exclusive ownership and release. Simulated reconnect tests invalidate the old selection and require fresh consent.

## Optional coverage

Set these environment variables only for trusted inputs. Absent values skip the corresponding tests. Use a private, existing output directory for screenshots.

| Variable | Input |
| --- | --- |
| CABINET_TEST_ROMS | Colon-separated paths to homebrew ROMs for live emulator smoke tests |
| CABINET_VISUAL_ROOT | Local game parent folder |
| CABINET_CAPTURE_DIR | Private output folder for the native library, detail, compact, list and simulated USB review and confirmation screenshots |
| CABINET_VISUAL_COUNCIL | Optional private council report for leaderboard captures. The test uses a separate temporary player ranking. |
| CABINET_COVERS | Optional private folder of cover overrides |
| CABINET_RELEASE_PROJECT | Local game with a public GitHub repository and an older downloadable ROM release. This test contacts GitHub and imports into temporary storage. |

Build the validator and exercise the game template in isolation.

```sh
swift build --product cabinet-validate
CABINET_VALIDATOR="$PWD/.build/debug/cabinet-validate" python3 Starter/test_starter.py
```

The [leaderboard](LEADERBOARD.md) tests cover migration, ordering, tag retention, hidden games, exact build selection, ties, partial runs, redirected files and atomic rejection of changed evidence. They also test the project boundary, private copy payload, build history, same-version ROM changes, rescoring, reordered votes, skipped partial results and experiment validation. To exercise the optional council scripts with PyBoy 2.7.0 and Pillow, run `python3 -B Tests/CouncilTests/test_replay.py`. These fixtures do not need personal game data.

## Package acceptance

1. Run `scripts/package`. Check the app with `codesign --verify --deep --strict`. The archive must include only the application, icon, metadata, emulator notice and executables. Verify the printed SHA-256. Run `shasum -a 256 -c The-Cabinet-macOS-arm64.zip.sha256` from the Apple Silicon package directory to verify the ZIP.
2. For local-only review launch an idle copy with `open "/path/to/The Cabinet.app" --args --no-usb`. The sidebar should say USB disabled. This option lasts one launch.
3. Review standard and compact sizes with ⌥⌘1 and ⌥⌘2. Check search, grid and list, hidden items, release notes, creation and persistence of collections, selection, pinned versions, gallery, help labels and an unplugged library. Confirm that a missing project leaves the cached ROM playable.
4. Play a trusted test build in temporary storage, pause, take a capture and restart. Assess crisp integer scaling, sound, keyboard and available gamepad input. Keep personal saves out of reports.
5. Use simulated devices for every write test. A separate, explicitly authorized physical qualification would need the selected device, exact digest and consent acknowledging erasure and potential save loss. Never infer physical results from these tests.
