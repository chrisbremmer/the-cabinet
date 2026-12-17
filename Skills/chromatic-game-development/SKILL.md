---
name: chromatic-game-development
description: Create or iterate an original ModRetro Chromatic game that belongs in The Cabinet. Use for independent GB or GBC game projects, development builds, artwork and releases. Skip unrelated games, library maintenance and hardware writes.
---

# Chromatic game development

1. Locate the local The Cabinet checkout, normally ~/Projects/the-cabinet, and read Starter/README.md. For a new game, choose a stable lowercase slug and run its scripts/new-game with the slug and quoted title. This creates a separate repo in Projects, visible as in development immediately. Keep the ID through renames. For existing games read their AGENTS.md and current notes first. Preserve local work and adapt the manifest additively.
2. Use the installed ModRetro authoring and setup skills when working with GB Studio. Check toolchain status before preparing anything. Author in a fresh game subdirectory for a new native project. Follow existing GBDK toolchains where present. Never replace an active project or preview. Give new projects a reproducible build command and game-specific tests.
3. Record genre, controls, instructions and supported hardware in cabinet.json. Use cabinet/README.md for export sizes. Keep any promotional work separate from actual title and gameplay frames taken on the exact ROM. Honor original artwork constraints.
4. Have the game’s successful build and test target invoke python3 tools/publish.py with the tested candidate path, --version, --tests and the actual --sha256. See its help for channel, save format and source commit. Keep candidates outside dist. Verify with python3 tools/check.py --strict. Preserve the previous build on failure. Watchers need no registration call. For other project layouts use MANIFEST.md in The Cabinet.
5. Commit reviewed source, metadata and approved artifacts at working milestones. Review the diff and remote each time. Push regularly within the user's authorization. Keep credentials, local paths, sessions, debug builds, device identifiers and saves private. Give each game its own remote with visibility appropriate to the request.
6. Test progression, input, audio, save migration and a fresh boot. Update the verification record and changelog. Publish the approved stable bytes, use a matching version tag, verify the draft artifact digest and release within scope. No build, tag or library task grants permission to write hardware. For a separate device request use the official deployment skill.
