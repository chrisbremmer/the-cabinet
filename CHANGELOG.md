# Changes

## Unreleased

- Add a local leaderboard with independent player ordering, optional fun tags and build-specific council reviews. View all three opinions and see which playthroughs reached an ending.
- Add an optional Codex skill for fresh emulator playthroughs, independent replay checks and alternate controller trials. Keep the leaderboard usable offline.
- Show private review history and changes in Feel, Depth and Replay across scored ROMs. Give each game a focused design experiment through Copy feedback or the project-scoped validator.
- Refresh a nested game folder when it is watched explicitly, even if a parent watch normally skips its hidden ancestors. Neighboring private folders remain excluded.

## 1.0.0 · 2026-12-17

- Shipped the native macOS library, embedded player, USB review and game starter as one local-first release.
- Separated a new vendor success screen from historical write records. New receipts keep the exact digest and private operation reference. Conflicting results remain blocked for original-request recovery.
- Protected library data against simultaneous app copies. Kept emulator saves and screenshots available when an imported ROM gains a matching game project.
- Made development publishing recoverable after interruption and required the tested digest. Verified a new game from scaffolding through offline playback.
- Added package content checks and a companion SHA-256 file. The Apple Silicon build is ad hoc signed and has no notarization.
- A user-operated preview write subsequently received a matching vendor success result. Release tests used simulated writes. Physical boot, play and save transfer remain unverified.

## 0.1.1 preview · 2026-12-17

- Restored the macOS system utility directories in the ModRetro plugin's restricted search path.
- Added guidance for local identity failures, including existing journal entries. Acknowledgment dismisses a closed failure without retrying it.
- Tested executable lookup and simulated failure recovery. These tests did not exercise physical cartridge writes.

## 0.1.0 preview · 2026-12-17

- Added the native macOS shelf, compact list, search, filters, favorites, collections, pins, version history and game detail pages.
- Added local project watching, drag and drop, a versioned manifest, validator and content-addressed offline copies.
- Embedded binjgb with keyboard mapping, controller input, integer scaling, audio, screenshots and separate emulator battery histories.
- Integrated the installed ModRetro plugin for USB discovery, review, explicit consent and original-operation recovery. Write testing used simulated devices exclusively. Added private archiving of manually obtained Cart Clinic backups.
- Added opt-in public GitHub release imports, an independent game starter, two focused Codex skills and a Mac packaging script.
