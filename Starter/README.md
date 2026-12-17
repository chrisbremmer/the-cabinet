# Start an independent Chromatic game

Run from a committed [The Cabinet checkout](https://github.com/chrisbremmer/the-cabinet). Use Python 3.9 or newer, Git and the macOS Swift toolchain. No global Codex configuration changes are required.

```sh
scripts/new-game moon-post "Moon Post"
```

The command creates a fresh Git repository on main under `~/Projects/moon-post`. An optional third argument gives the exact new folder in another watched directory. Existing paths are refused. No remote, commit, network request, hardware operation or Codex reorganization occurs. Open the new repository as an independent project. The Cabinet picks up its metadata through the filesystem watcher.

Each repository carries its own [game instructions](template/AGENTS.md), [testing plan](template/TESTING.md), [art guides](template/cabinet/README.md), [starting manifest](template/cabinet.json.in) and [release workflow](template/.github/workflows/cabinet.yml). Use the [manifest reference](../MANIFEST.md) to extend the metadata without changing the game ID.

## From a prototype to a release

1. Edit the design, controls, status and tests. Choose a native compiler or GB Studio. Keep toolchains, build caches and personal saves out of Git.
2. Use a trusted adjacent Cabinet checkout or set `CABINET_VALIDATOR` to the absolute path of a built `cabinet-validate`. Run `python3 tools/check.py` from the game project.
3. Build to an unwatched candidate folder under `build/`. Chain the publisher after the game-specific verification command in your build recipe. Record only tests actually run. Example shell recipe with variables supplied by the test runner

   ```sh
   make verify && python3 tools/publish.py build/candidate.gbc \
     --version 0.1.0 --tests "$TEST_SUMMARY" --sha256 "$TESTED_SHA256"
   ```

   Use the actual project's verification command. The starter supplies no gameplay and makes no assumptions about its compiler. The publisher checks the old and candidate metadata, serializes writers, validates a staged copy, then atomically replaces each of the finished artifact and manifest. In an interruption between renames, a validated binary can appear as development until publication resumes. Preserve the tested candidate and rerun publication after inspecting both files. Stable and prerelease paths refuse changed bytes. Development replaces a rolling file and the library retains previous validated copies.

4. Run `python3 tools/check.py --strict`, inspect the exact ROM in the emulator, add real screenshots and update the test record. Stage only intended sources, public media, metadata and authorized ROMs. Commit small verified increments. Confirm the owner and visibility before adding a remote. Push the independent game repository when authorized. For a public repository add its HTTPS GitHub URL to `cabinet.json`.
5. For a tested stable build add `--channel stable --commit REVISION` with the tested source revision. Commit the resulting changes and release notes. A matching v-prefixed numeric tag triggers [strict validation and a draft release](template/.github/workflows/cabinet.yml) on GitHub. The workflow pins the Cabinet revision at scaffold time. Ensure it is pushed and public before enabling CI. Review the draft before publishing. The workflow uses the [GitHub CLI release command](https://cli.github.com/manual/gh_release_create) and [scoped job permissions](https://docs.github.com/en/actions/reference/security/secure-use).

All publishing commands operate on local artifacts. To program a real cartridge open the selected version in The Cabinet, confirm the target and review the save warning. This is separate from automated testing and release creation.

## Test the kit

After building the validator, run `CABINET_VALIDATOR="$PWD/.build/debug/cabinet-validate" python3 Starter/test_starter.py`. The suite uses an isolated temporary repository and a synthetic header fixture. It never contacts GitHub or a device.
