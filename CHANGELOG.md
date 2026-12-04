# Changelog

## 1.0.0 (2026-12-04)

- The six protocols (P1–P6) with Gates A and B and the FULL/LIGHT rails (`PROTOCOL.md`, ADR-0001).
- The `goal-to-done` skill v2: REQ-IDs, gates, the `.protocol` scaffold and the proof runner.
- `new-build.ps1`: idempotent repo scaffold; `-UpdateScripts` refreshes the scripts.
- `.protocol/verify.ps1`: real exit codes, schema-validated live contract checks, hashed proof logs, ledger append.
- `.protocol/launch.ps1`: pre-flight, detached boot, health polling, live verify, `-Stop` and `-Restart`.
- `install.ps1` / `install.cmd`: one-click install into `~/.claude` with backups.
- `new-build.cmd`: one-click scaffold of any repo.
- `examples/hello-adapter`: reference implementation of the contract.
- 16 tests, run in CI on windows-latest.
