# GAME_TITLE

A Game Boy Color project in development. Its cabinet.json file makes this project discoverable before the first build.

## Development

Keep native source in src/ or a GB Studio project under game/. Document the chosen toolchain, build command, actual controls and gameplay here as they become available. Run the project's checks on a candidate under build/. Chain the local publisher only after successful tests.

```sh
python3 tools/check.py
python3 tools/publish.py build/candidate.gbc --version 0.1.0 --tests "$TEST_SUMMARY" --sha256 "$TESTED_SHA256"
python3 tools/check.py --strict
```

Set TEST_SUMMARY to a factual test record and TESTED_SHA256 to the digest checked by the test harness. If the validator is outside the sibling the-cabinet checkout or PATH, set CABINET_VALIDATOR to its trusted absolute path. Review [testing](TESTING.md), [status](STATUS.md), [artwork](cabinet/README.md) and [release notes](CHANGELOG.md).

Development builds alternate between two reserved files in `dist/development/`. Commit the artifact selected by `cabinet.json` alongside that manifest. After an interruption, verify the last published manifest and repeat the same command with the tested candidate. Keep other files out of the reserved slots.

## Shipping a release

After successful tests, pass --channel stable and the tested --commit revision to the publisher. Use a fresh numeric version without a leading v. Commit cabinet.json, the exact release artifact under dist/, release notes, evidence and any updated artwork. Push an authorized v-prefixed tag matching the version. GitHub Actions checks the pinned Cabinet validator and creates a draft with one verified ROM. Review and publish manually. Update the validation revision in the workflow after reviewing upstream changes.
