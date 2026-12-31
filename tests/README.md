# Test guidance

Tests live close to the code they protect and run offline with the project's existing runners. This repository has two suites:

| Suite | Runner | What it covers |
|---|---|---|
| `tests/versioning.test.mjs` | Node.js `node:test` | The version-line / branch / PR / tag validator in `scripts/check-naming.mjs`. |
| `tests/test_scripts.py` | Python `unittest` (standard library) | Shell script syntax/content, manifest and device-admin XML, receiver Java contracts, and the `dpc-ctl` CLI contract. |

## Useful test patterns

- **Pure functions:** fixed inputs, expected outputs, boundaries, and invalid input.
- **Determinism:** same seed and same inputs produce the same result.
- **Validate before mutation:** invalid data is rejected and existing state remains unchanged.
- **State transitions:** test both sides of a transition, noisy/boundary inputs, and recovery.
- **Resource bounds:** test the limit and one item beyond it; avoid arbitrary time-based assertions.
- **CLI contracts:** check required flags/subcommands and error messages without invoking real device commands — the tests here are static checks that keep the scripts honest.

## General rules

- Tests should run offline and without credentials by default.
- Use fixed clocks, seeds, and fakes where practical; do not rely on real time or uncontrolled randomness.
- A test should fail for a clear behavior regression, not for an implementation detail that is free to change.
- Keep live device, network, or destructive integration tests opt-in and isolated.
- Tests demonstrate specific behavior; they do not prove general safety, security, or correctness.

## Run the tests

```bash
npm run test:all
```

The project's shell scripts are also syntax-checked in CI (`bash -n`). Tests that require an Android device or Termux environment are intentionally not part of the offline suite.
