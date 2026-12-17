# Play in The Cabinet

Choose a build and click **Play in Emulator**. The hash below the title identifies the selected ROM. Hover over it for the full SHA-256. The player runs locally inside the app with no Codex session, browser, server or USB connection.

## Input

| Action | Keyboard | Extended gamepad |
| --- | --- | --- |
| Move | Arrow keys | D-pad or left stick |
| A | Z | A |
| B | X | B |
| Select | Space | Options or left shoulder |
| Start | Return | Menu or right shoulder |
| Pause and resume emulator | Esc | Use the toolbar |

**Controls** pauses playback. Choose an action and press a letter, digit, arrow, Return or Space. Reusing another action’s key swaps the assignments. Esc cancels capture. Keys use physical US keyboard positions. Shift and P also trigger Select with the default mapping, matching development previews. Assigning P to another action takes precedence. Remapping Select disables both aliases. Controller support uses the current compatible [GameController](https://developer.apple.com/documentation/gamecontroller/gccontroller) device and falls back to the first extended gamepad.

The toolbar provides audio volume, pause, restart, screenshot, display settings and macOS full screen. Switching apps pauses playback. **Device frame** adds a narrow bezel. **Scanlines** adds a subtle horizontal pattern at larger scales. The framebuffer always uses integer scaling with no smoothing. The camera saves the original 160 × 144 frame in the game's private Screenshots folder. It excludes visual filters and interface elements.

## Save behavior

Use the game's own save command when available. The player persists changes to battery-backed RAM roughly every 600 frames and on pause, restart and exit. A sudden interruption can lose recent changes. Games without persistent cartridge RAM begin anew. Real-time clock state, in-memory checkpoints, controller rumble, link cables and Super Game Boy enhancements are outside the current player.

The app keeps raw emulator RAM under its private application support folder in `Player/<game-id>/<rom-sha256>/`. Every changed save gets a new sequence number and SHA-256 in its filename. A completed temporary file is published by a same-directory hard link, so use a local filesystem supporting hard links. A short exclusive lock and a check of the previous version keep simultaneous sessions from replacing one another's progress. No automatic pruning occurs.

**Show saves** reveals the folder in Finder. To recover a prior version, close playback, make a separate backup of the folder and move the newer files out of it, retaining their original names. The next launch loads the highest remaining sequence only if size and digest match. A failed integrity check stops loading. Emulator data is never transferred to a cartridge. Distinct ROM hashes get separate histories, even when a manifest declares save compatibility.

When a loose import later matches a project, the player looks for the same digest in its original import folder. It uses that history in place if the project has no saves for the build. Existing project histories take precedence even when damaged. The gallery includes matching imported captures. No save is moved or overwritten during discovery.

## Implementation and trust

SwiftPM compiles the native C core from [binjgb at 666cb0c](https://github.com/binji/binjgb/tree/666cb0c8cd52b9a34fcea8f4b3ff00f26dcba447) with a narrow [C interface](Sources/CBinjGB/include/CabinetCore.h). The upstream [MIT license](Sources/CBinjGB/LICENSE.txt) must accompany source and app distributions. No boot ROM, game assets or plugin runtime are bundled with the core. The alternative [SameBoy core](https://github.com/LIJI32/SameBoy) has a more involved boot ROM build. [PyBoy](https://github.com/Baekalfen/PyBoy) works well for authoring and headless review but adds Python deployment and LGPL distribution requirements.

The vendored subset consists of the emulator, common utilities, memory header and palette table. Local changes restrict the core to one cartridge and handheld modes, avoid printing ROM data, account for the MBC5 rumble bank mask and direct RAM mapping, check allocation failure, and clarify integer widths for Apple Clang. Review these changes when updating the pin. Only the bridge header is exported to Swift.

The library checks complete headers and file integrity. Playback independently opens a bounded regular file without following links, verifies the entire snapshot against the chosen digest and passes a copy into the core. The bridge checks size, header checksum and supported mapper family again. The program executes in the emulated machine. External save states, custom loaders and scripts are never accepted. The native emulator runs in process, so only open homebrew you trust. Checksums identify bytes but cannot establish authorship or safety.

The run loop targets 70,224 clock ticks per frame at 4,194,304 Hz. An emulated frame can advance even when software turns off the screen. A bounded audio queue feeds 48 kHz stereo through [AVAudioEngine](https://developer.apple.com/documentation/avfaudio/avaudioengine). Sound can be muted independently. An audio failure leaves visual playback available.

## Verification

Run `swift test --filter PlayerTests` with the macOS SDK. The suite uses an original miniature program to verify frame dimensions, audio timing, ROM identity, save isolation, corruption handling, conflicting saves, keyboard remapping, restart and screenshot output. For local smoke tests, set `CABINET_TEST_ROMS` to colon-separated absolute paths for trusted games before running the suite. This opt-in check samples frame changes over 300 frames with Start input and uses temporary save folders. Keep game files, captures and saves out of source control.

For manual QA inspect both the default and minimum window sizes, large-pixel edges, keyboard and controller responsiveness, background pauses, changing audio routes and screenshot fidelity. Verify a known game save survives reopening the same build. Emulation provides no evidence about cartridge installation, physical boot or on-device performance.
