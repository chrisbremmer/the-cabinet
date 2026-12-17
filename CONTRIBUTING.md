# Contributing

Start with [the handoff](STATUS.md) and [agent rules](AGENTS.md). For a game change, work in its independent repository. For an app change, keep the commit focused on the affected module and accompany behavior changes with tests.

- CabinetCore defines the manifest contract, import policy, private index and watcher. Keep the schema and validator consistent.
- Cabinet owns presentation, local preferences and opt-in public releases. Avoid implicit network activity and never run repository-supplied commands.
- Player and CBinjGB share the same verified bytes as the installation review. Retain upstream licensing, record any patch and test invalid inputs.
- Hardware owns the transport, target selection, consent, recovery and separate manual save archive. Use only the test plugin for device changes.

Run the [test guide](TESTING.md). Include synthetic reproduction steps and specify what was actually verified. Review a staged diff for personal data and game bytes. No saves, raw journals, credentials, machine-specific paths or private screenshots belong in a pull request. Keep release notes clear about simulated hardware.
