# Leaderboard

Open **Leaderboard** in the library sidebar. The same visible collection appears on both sides. Click a cover to open the game, or click a score for the playthrough, build, ROM digest prefix and three ballots. Search with ⌘F. Results keep their original positions, and moving a game changes the full ranking.

![Sample player ranking before any council reviews](docs/screenshots/leaderboard.png)

*The screenshot shows an isolated sample collection with a test ordering. No player records or project-specific reviews ship with the app.*

## My ranking

Start with the game you would most like to play again. **+ Rank** places it at the end of your list. Use the arrows to move a game or open **…** for first, last and remove. You can also add a game from its library context menu.

Under **… → What made it fun?**, choose any number of reasons. For example, you might like the controls of one game and the choices in another. Remove a check to forget a reason. Taking a game off the list keeps its tags for later and excludes it from preference feedback. A hidden game keeps its place privately. Unhide it to bring it back.

The order belongs to the player. Favorites, play time, agent ballots and unranked games never cast a vote. Personal positions follow a stable game ID across builds. The optional fields in local preferences preserve compatibility with earlier libraries.

## Agent council

The optional [Cabinet Council skill](Skills/cabinet-council/SKILL.md) runs separately in Codex. Ordinary browsing, ranking and reading reviews work offline without an agent session. No background model runs inside the app.

1. Open a trusted Cabinet checkout in Codex. For the optional workflow, install the complete `Skills/cabinet-council` directory, including scripts and agents, under your Codex skills folder. Use a local Python environment with PyBoy 2.7.0 and Pillow for the pilots.
2. Refresh the library. Pin a build in game details to make it the council target, or use the default build. A temporary version choice in the window affects which review appears there. The external workflow sees persisted pins and the default build.
3. Send `$cabinet-council` to cover new, changed and unfinished games. Send `$cabinet-council review the entire collection` for a fresh pass. The review guide in the app copies the prompt. A review can use multiple Codex agents and take time.
4. Switch back to Leaderboard or press ⌘R. A newer ROM awaits its own review. Selecting an older reviewed digest brings back its score. Partial attempts may show notes while remaining outside the standings.

Pilots record button sequences in a fresh emulator. Finished means the main ending was reached. A full arcade run covers an active attempt to a terminal state. Optional branches, all collectibles and alternate endings can remain unexplored. Read the individual coverage note. Frame-perfect controller inputs, puzzle solvers and read-only telemetry can reveal reachable paths without measuring human difficulty. These runs do not establish physical cartridge behavior.

| Judge | What the agent tests |
| --- | --- |
| Feel | How quickly and clearly an input affects the action |
| Depth | Which decisions change the result and how the game teaches them |
| Replay | What makes trying another route, challenge or strategy worthwhile |

Each judge reproduces the baseline and tries a changed input. The score is the mean of three integer votes from 1 to 10. Ties use the median and then the title. These are agent opinions. The order cannot predict a particular player's favorite.

## Local evidence and feedback

The skill keeps playthroughs, images and ballots in private working folders. It checks the identity of each independent replay and records a changed-input trace for each judge. The producer must inspect the ending and the observed consequences. A checksum alone cannot establish a win or independent authorship.

The bundled validator's `--council-games` lists eligible local games. The explicit `--publish-council REPORT_JSON` operation reads a version 1 report and its adjacent digest-named traces. It checks membership, build hashes, trace structure, seat names, scores and coverage before atomically merging the batch into `council.json` in local Application Support. A changed build or invalid batch leaves the last report intact. This command has no game, device or network action. Only use evidence you trust.

For a local game-design workflow, keep the player's ordering and optional reasons separate from council scores. Test a preference, a competing explanation and a wildcard. Decide what to measure before building. Keep the tests and previous ratings away from the judges until voting ends. Compare the results with later voluntary rankings. A missing ranking carries no preference signal. Keep personal evidence out of public repositories.
