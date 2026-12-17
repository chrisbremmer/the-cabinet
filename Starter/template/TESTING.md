# GAME_TITLE verification

Before publishing, record the source revision, exact toolchain versions and repeatable build and test commands. Run a clean build, record the SHA-256 of the tested native cartridge and verify the same artifact was published. A successful validator run checks the format and integrity only.

- Boot to the title and enter play with controller input alone.
- Exercise movement, actions, pause, failure, restart and the current milestone objective.
- For persistent progress test saving, cold boot, invalid data and migration from supported older schema versions on disposable emulator copies.
- Inspect rendering at 160 × 144, audio, sprite limits and frame pacing. Capture native screenshots without personal overlays.
- Keep emulator results separate from physical checks. Record untouched hardware as untested. Never trigger USB operations from automated builds or CI.

For each candidate add a dated section with the digest, input steps, expected and observed results, open issues and paths to evidence.
