# Roadmap

## Shipped in 1.0

Native macOS library, automatic project discovery, validated local versions, offline emulation, optional GitHub imports, consent-based ModRetro installation and manual save archives. A game starter and two focused skills support future projects. See [release evidence](STATUS.md).

## Since 1.0

- Integrated [Starlace](https://github.com/chrisbremmer/starlace) and [Buttonbug](https://github.com/chrisbremmer/buttonbug) as independent projects with the starter. Both include reproducible builds and controller replays.
- Fixed refreshes for explicitly watched folders under hidden parents on `main`. The fix awaits the next release.

## Next development cycle

- Check the nested-folder fix in the next packaged app, including first discovery, rebuilds and offline play.
- During ordinary owner play, check a cold boot, controls, sound and one representative route. No new write is required for a game already on the cartridge.
- Keep cartridge switching and physical save restoration separate from app QA. Only undertake them with specific authorization. Preserve a backup before any potentially destructive test where supported.
- Test controllers, long audio sessions, sleep and reconnection, VoiceOver and additional Macs. Measure indexing on large watch roots before considering incremental revalidation.
- Evaluate Developer ID signing, notarization, trusted updates and a recoverable vault cleanup flow.

## External dependencies

Monitor ModRetro’s supported tools for independent read-back, live cartridge contents and save transfer. Confirm compatibility before offering new actions. Add session links only through documented Codex interfaces and user-controlled local bindings.
