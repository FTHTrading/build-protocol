# build-protocol

The UnyKorn build rail: six protocols, one living ledger per repo, and one-click scripts. With these, any new system or build goes from goal to proven-done without relying on chat history.

- **[PROTOCOL.md](PROTOCOL.md)**: the rules (P1–P6, Gates A and B, FULL vs LIGHT rail).
- **[docs/state-machine.html](docs/state-machine.html)**: an interactive walkthrough of the six stages. Open it in a browser.
- **`/goal-to-done`**: the Claude Code skill that runs the rail.

## One-click install

```powershell
gh repo clone FTHTrading/build-protocol $HOME\dev\core\build-protocol
```

Then double-click **`install.cmd`**, or run `pwsh -File install.ps1`.

It installs:
- `~/.claude/skills/goal-to-done/`: the skill, the ledger template, `new-build.ps1` and the `.protocol` scaffold.
- `~/.claude/rules/13-build-protocol.md`: an always-on rule, so every session follows the rail. Use `-SkipRule` to leave it out.

Anything it replaces is backed up first to `~/.claude/backups/build-protocol/<timestamp>/`. Re-running is safe. To uninstall, delete those two paths.

## Start any build

You can start a build three ways:

1. **In Claude Code:**
   ```
   /goal-to-done C:\path\to\repo "what done looks like"
   ```
2. **Double-click `new-build.cmd`:** it asks for a repo folder and a goal, then scaffolds the repo.
3. **From a shell:**
   ```powershell
   pwsh -File ~/.claude/skills/goal-to-done/new-build.ps1 -Repo C:\path\to\repo -Goal "what done looks like"
   ```

The scaffold adds:
- `GOAL-LEDGER.md`
- `.protocol/protocol.json`, `contract.schema.json`, `verify.ps1` and `launch.ps1`
- a pointer line in `CLAUDE.md`
- `.protocol/run/` in `.gitignore`

It never overwrites an existing file. To pull newer scripts into a repo, re-run with `-UpdateScripts`. That never touches the ledger or `protocol.json`.

## In every scaffolded repo

```powershell
pwsh .protocol/verify.ps1 -AppendToLedger   # P5: run tests + live contract check, log raw proof
pwsh .protocol/launch.ps1                   # P6: pre-flight → boot → /health → contract check → READY
pwsh .protocol/launch.ps1 -Stop             # stop a service the launcher started
```

## Adapter contract (P3)

A service exposes three endpoints, defined in `contract.schema.json`:
- `GET /health`
- `GET /capabilities`
- `POST /execute`, which carries a `req_id` that traces back to the ledger

`examples/hello-adapter/server.mjs` is a working reference with no dependencies.

## Tests

```powershell
pwsh -NoProfile -File tests/run-tests.ps1
```

The 16 tests cover:
- the scaffold
- idempotency
- exit codes
- schema validation
- boot, idempotent re-run and stop of the example adapter
- port collisions
- missing env vars
- the installer's backups

CI runs them on every push. They have no dependencies beyond PowerShell 7 and Node.

## Layout

```text
install.ps1 / install.cmd        one-click install into ~/.claude
new-build.cmd                    one-click scaffold of any repo
rules/13-build-protocol.md       always-on rule
skill/goal-to-done/              the skill (installed as-is)
  SKILL.md  ledger-template.md  new-build.ps1
  scaffold/.protocol/            protocol.json  contract.schema.json  verify.ps1  launch.ps1
examples/hello-adapter/          reference /health /capabilities /execute service
docs/                            state machine, ADRs
tests/run-tests.ps1              test suite
```

UnyKorn LLC internal tooling.
