# Verification

Run `swift test` at the project root. No physical device is required. The default tests use ephemeral folders, synthetic ROMs and an in-process simulated plugin. The player, file watcher, persistence and selection logic are production code.

- CabinetCoreTests cover metadata-only projects, version and extension checks, malformed files and media, unsafe paths, duplicates, moves, missing repositories, index migrations, interrupted updates and live file notifications.
- PlayerTests cover framebuffer and audio timing, exact ROM identity, restart, remapping, screenshots, battery integrity and save conflicts.
- HardwareTests cover selection, expiry, duplicate players, disconnects, consent, concurrent attempts, refusal, lost replies, uncertain outcomes, original-request recovery and archive integrity. The end-to-end test creates a project under a live watcher, observes its empty development build list, publishes a valid ROM and opens the resulting vault digest in the real player. A simulated device inspects and writes the same digest and reports a matching result while physical play remains unverified.
- IntegrationTests cover browsing, local preferences, missing pins, selection changes during review, startup with USB disabled, GitHub asset eligibility and optional real UI rendering and release import.

The plugin launch test runs only `/usr/bin/which` with the app's restricted child environment. It verifies that macOS system utilities resolve ahead of Homebrew without executing them or reading a machine identifier. A synthetic identity error checks that relaunch, refresh and acknowledgment preserve the original failure and never repeat a write.

## Optional coverage

Set these environment variables only for trusted inputs. Absent values skip the corresponding tests. Use a private, existing output directory for screenshots.

| Variable | Input |
| --- | --- |
| CABINET_TEST_ROMS | Colon-separated paths to homebrew ROMs for live emulator smoke tests |
| CABINET_VISUAL_ROOT | Local game parent folder |
| CABINET_CAPTURE_DIR | Private output folder for native library, detail, compact and list screenshots |
| CABINET_COVERS | Optional private folder of cover overrides |
| CABINET_RELEASE_PROJECT | Local game with a public GitHub repository and an older downloadable ROM release. This test contacts GitHub and imports into temporary storage. |

Build the validator and exercise the game template in isolation.

```sh
swift build --product cabinet-validate
CABINET_VALIDATOR="$PWD/.build/debug/cabinet-validate" python3 Starter/test_starter.py
```

## Package acceptance

1. Run `scripts/package`. Check the app with `codesign --verify --deep --strict`. The archive must include only the application, icon, metadata, emulator notice and executables. Verify the printed SHA-256.
2. For local-only review launch an idle copy with `open "/path/to/The Cabinet.app" --args --no-usb`. The sidebar should say USB disabled. This option lasts one launch.
3. Review standard and compact sizes with ⌥⌘1 and ⌥⌘2. Check search, grid and list, hidden items, release notes, creation and persistence of collections, selection, pinned versions, gallery, help labels and an unplugged library. Confirm that a missing project leaves the cached ROM playable.
4. Play a trusted test build in temporary storage, pause, take a capture and restart. Assess crisp integer scaling, sound, keyboard and available gamepad input. Keep personal saves out of reports.
5. Use simulated devices for every write test. A separate, explicitly authorized physical qualification would need the selected device, exact digest and consent acknowledging erasure and potential save loss. Never infer physical results from these tests.
