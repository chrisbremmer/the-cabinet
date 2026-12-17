# Publishing a game to The Cabinet

Put `cabinet.json` at the root of an independent repository inside a watched folder. Commit it before the first playable build. The smallest entry is

```json
{
  "schemaVersion": 1,
  "id": "moon-post",
  "title": "Moon Post",
  "platform": "gbc"
}
```

Keep the ID when renaming or moving the project. Give a fork its own ID. The default status is `development`. No ROM, screenshot, hosting account or approval is needed for discovery.

## Publishing a build

```json
{
  "schemaVersion": 1,
  "id": "moon-post",
  "title": "Moon Post",
  "platform": "gbc",
  "status": "released",
  "version": "1.0.0",
  "genre": ["Puzzle"],
  "tags": ["Single player"],
  "description": "Sort a lunar mailbag before sunrise.",
  "supportedHardware": ["Game Boy Color", "ModRetro Chromatic"],
  "controls": ["D-pad moves the sorting arm", "A grabs or drops a letter"],
  "instructions": "Match each envelope to its stamp.",
  "cover": "cabinet/cover.png",
  "hero": "cabinet/hero.png",
  "screenshots": ["cabinet/screenshots/01.png", "cabinet/screenshots/02.png"],
  "changelog": "CHANGELOG.md",
  "documents": ["README.md", "TESTING.md"],
  "repository": "https://github.com/example/moon-post",
  "saveCompatibility": "moon-post-v1",
  "builds": [
    { "rom": "dist/moon-post.gbc", "version": "1.0.0", "channel": "stable" },
    { "rom": "dist/nightly.gbc", "version": "Nightly", "channel": "development" }
  ],
  "extensions": { "org.example": { "players": 1 } }
}
```

The [JSON Schema](schema/cabinet.schema.json) lists every field and limit. Use `gb` or `gbc` as platform. Use `development`, `released` or `archived` for the project status. A build has an independent channel of `development`, `prerelease` or `stable`. The order in `builds` expresses preference. The first present, valid file comes first. For a single build, use `"rom": "dist/moon-post.gbc"` instead of `builds`. This shorthand inherits the project version and uses the stable channel only for released games.

For each tagged build, record the exact `sha256` (64 hexadecimal characters), `commit` (7–40 hexadecimal characters for the source revision), and a concise `tests` summary when available. Declared test results, platform and hardware labels are publisher metadata. They cannot authorize a device operation. An optional build-level `saveCompatibility` overrides the project default. Change this opaque label whenever a previous profile would be unsafe. It grants no permission to share or overwrite saves.

Use relative paths under the project, forward slashes, no hidden components, symbolic links, parent traversals or URI schemes. Supply local PNG, JPEG, GIF or WebP artwork up to 16 MiB, 8192 pixels per side and 32 megapixels. Use UTF-8 Markdown or text documents up to 2 MiB. Reserve `screenshots` for actual gameplay. Keep promotional art in `hero` and `cover`. The manifest size limit is 256 KiB. Custom extensions are inert. Bump the schema version for incompatible changes. A newer unsupported version leaves the previous library record available offline.

## Checking a project

From The Cabinet checkout run

```sh
swift run cabinet-validate ../moon-post
swift run cabinet-validate --strict ../moon-post/cabinet.json
```

The CLI also accepts multiple project paths. Normal mode checks the schema, field types, safe paths, nonempty text and present ROMs. Strict mode additionally requires every referenced asset and build to exist. Missing, undeclared builds are allowed for new projects in both modes. Exit status is nonzero for errors. For release automation, run the game's tests independently before publishing and validate with `--strict`.

Build outside the watched `dist` directory or write a temporary file with a non-ROM extension. Verify the finished binary, then rename it into place on the same filesystem. Publish manifest updates by atomic rename as well. Both the runtime and validator check the standard [Game Boy header](https://gbdev.io/pandocs/The_Cartridge_Header.html), exact ROM size, logo digest, header and global checksums, supported mapper and RAM codes. Header validation does not prove gameplay correctness. Files with an omitted global checksum are rejected.

New starter projects alternate between two files under `dist/development/`. Only the active path is declared. The scanner reads the manifest and checks loose files at the top level of `dist`, so a staged development file becomes visible only after the manifest changes. The publisher requires the SHA-256 of the tested candidate. Other project layouts remain supported.

## How discovery works

The app inspects configured project folders and their direct children. Dependency, cache and hidden folders are excluded. Linked worktrees with file-based `.git` pointers are skipped. When metadata is absent, `dist/*.gb` and `dist/*.gbc` work as a legacy fallback. Projects with `game/project.gbsproj` can also expose numbered `-m*` and `-v*` milestones under `game/build`. The scanner considers at most 128 extra ROMs in each folder. A manifest can designate exact paths elsewhere in the repository. No build scripts, extensions, Git commands or project plugins execute during discovery.

The library links versions by game ID and SHA-256. A valid new `dist` binary differing from a pinned SHA appears as a separate development build with a warning. Release provenance does not carry over. The CLI rejects digest mismatches. Previously indexed builds remain in a private, content-addressed local vault. A missing or unreadable repository leaves its library record and available cached media intact. The app rechecks cached ROMs before offering them offline. The index is versioned JSON published atomically. Never commit the vault, library index, device records or saves.
