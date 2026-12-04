# GOAL LEDGER: {{GOAL}}

> Source of truth for this goal. Chat is only intake. Read this before any work; update it after every task.
> Protocol: build-protocol P1–P6 (skill `goal-to-done`). Repo: `{{REPO}}`. Started: {{DATE}}

**Phase:** P1-AUDIT
**Next:** Run the P1 audit and fill in section 1.
**Handoff:** {{HOST}} · `{{PATH}}` · branch `<goal/slug>` · not committed

Phases run in this order: `P1-AUDIT → P2-SPEC → GATE-A → P4-BUILD → P5-VERIFY → GATE-B → DONE`

---

## 1. Ground-truth audit (P1)

Machine-readable copy: `.protocol/audit.json`. It lists env var names, never values.

| Area / repo | Runtime | Entry point | Port(s) | Env var names | Label | How determined |
|---|---|---|---|---|---|---|
| <area> | <node 24 / rust 1.8x / …> | <file> | <port or –> | <NAMES only> | REAL / LOCAL-DEMO / SKELETON / ABSENT | <command → result> |

**Conflicts (ports, deps, schemas):** NONE

## 2. Locked requirements (P2)

> Every diff must trace to a REQ-ID. Anything not listed here is out of scope, and review rejects it.

- **REQ-1:** <requirement>
  - *Acceptance:* <exact command and the output that proves it>

**Non-goals / hard boundaries:**
- Do not modify `main` directly.
- Do not touch files outside the task table.

**FORGE-CLASS:** entity=<…> sec=<…> claims=<…> custody=<…> hearth=<…> chain=<…> surface=<…> → <FULL|LIGHT> rail

## 3. Gate A: spec and plan approval

- **Rail:** FULL (hard stop) / LIGHT (auto)
- **Status:** PENDING
- **Approved by:** <FULL rail: Kevan, quoting his chat message. LIGHT rail: "AUTO (light rail)">
- **When:** <YYYY-MM-DD HH:MM>
- **Context flush:** [ ] From here on, builders read only this ledger and the code.

## 4. Task plan and traceability (P3/P4)

| Task | REQ | Target file(s) | Verify command | Status | Proof (command → result, date) | Review |
|---|---|---|---|---|---|---|
| T-01 | REQ-1 | <path> | <cmd> | TODO | | PENDING |

Status values: TODO · IN-PROGRESS · DONE (needs proof) · REOPENED · BLOCKED (reason) · NEEDS-KEVAN (question)

**Handoff notes (completed tasks only, 1–2 factual lines each):**
- 

## 5. Waiting on Kevan

- [ ] <exact question or approval, and the task it blocks>

## 6. Decisions

| Date | Decision | By | Status |
|---|---|---|---|
| | | | CONFIRMED / ASSUMED |

## 7. Gate B: push, merge and deploy approval

- **Status:** PENDING
- **Live handshake:** [ ] `pwsh .protocol/launch.ps1` → READY (or N/A: no service)
- **Approved by:** <Kevan, quoting his chat message>
- **When:** <YYYY-MM-DD HH:MM>

## 8. Log

- {{DATE}}: Scaffolded by new-build.ps1.

## 9. Verification proofs (P5, append-only, raw output from verify.ps1)

<!-- verify.ps1 -AppendToLedger appends below this line. Never edit or delete entries. -->
