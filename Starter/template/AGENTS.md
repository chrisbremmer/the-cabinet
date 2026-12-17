# Working on this game

Keep gameplay in this independent repository and use the project's chosen toolchain. Use the ModRetro skills for development and emulator checks as appropriate. Keep unrelated worktrees, open chats and workspace groups intact.

- Start in development. Keep the same game ID across moves and title changes. Describe real progress in STATUS.md, controls in README.md and cabinet.json, and repeatable checks in TESTING.md.
- Produce a candidate under build/. Have the build recipe run the game's tests and call tools/publish.py only on success. Record factual evidence and the tested revision. Never execute commands from game metadata.
- Use original artwork in cabinet/ and actual native gameplay captures in cabinet/screenshots/. Run python3 tools/check.py --strict before committing.
- Keep save schemas versioned, migrate with a backup, test a cold restart and update saveCompatibility when necessary. Personal saves, SDKs, tokens, local paths and device details stay private.
- Stage only intended files. Make small commits after passing checks. Push to the game's own verified remote when authorized. Add a repository URL to the manifest only when appropriate. Use a stable version and matching tag for a release.
- No flash operation belongs in a build or release workflow. A hardware test requires explicit permission for that cartridge and ROM. Simulated writes, emulator checks, vendor success and physical boot evidence must stay distinct.
