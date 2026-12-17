# Roadmap

## Shipped in 1.0

Native macOS library, automatic project discovery, validated local versions, offline emulation, optional GitHub imports, consent-based ModRetro installation and manual save archives. A game starter and two focused skills support future projects. See [release evidence](STATUS.md).

## Next development cycle

- Use the starter for the next original game. Check discovery before its first build and after a tested candidate replaces the current version.
- During ordinary owner play, check a cold boot, controls, sound and one representative route. No new write is required for a game already on the cartridge.
- Keep cartridge switching and physical save restoration separate from app QA. Only undertake them with specific authorization. Preserve a backup before any potentially destructive test where supported.
- Test controllers, long audio sessions, sleep and reconnection, VoiceOver and additional Macs. Measure indexing on large watch roots before considering incremental revalidation.
- Evaluate Developer ID signing, notarization, trusted updates and a recoverable vault cleanup flow.

## External dependencies

Monitor ModRetro’s supported tools for independent read-back, live cartridge contents and save transfer. Confirm compatibility before offering new actions. Add session links only through documented Codex interfaces and user-controlled local bindings.
