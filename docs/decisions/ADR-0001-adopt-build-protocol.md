# ADR-0001: Adopt the build protocol (P1–P6) as the default rail

- **Status:** Accepted
- **Date:** 2026-12-04
- **Deciders:** Kevan, Claude
- **Scope:** Cross-cutting

## Context

Builds were losing time in four places:
- chat history drifting from what was actually built;
- "done" claims with no proof;
- sessions cut off with no resumable state;
- per-repo startup steps that lived only in someone's head.

On 2026-12-04 the `goal-to-done` skill was built and tested against those failures. A follow-up draft proposed six protocols, a four-layer architecture and a per-repo `.protocol/` scaffold.

## Decision

Adopt the six protocols with the changes below. Ship them as the `FTHTrading/build-protocol` repo, with a one-click installer, a one-click repo scaffolder, and an always-on rule 13.

1. **Gate A depends on the rail.** It is a hard stop on the FULL rail, and AUTO on the LIGHT rail with every assumption listed for Kevan. This was Kevan's choice on 2026-12-04, over the draft's "every build waits".
2. **The ledger is the only spec.** The draft's `SPEC.json` is dropped, because two sources of truth drift apart.
3. **Proof is real.** `verify.ps1` schema-validates the live `/health` and `/capabilities` responses. It runs each test command in a clean child process, so the exit code is the command's own. Raw logs are kept in `.protocol/proofs/` with a sha256, and summaries go into append-only ledger section 9.
4. **Configuration is data.** `launch.ps1` and `verify.ps1` read `.protocol/protocol.json`, so the scripts stay byte-identical across repos and update with `new-build.ps1 -UpdateScripts`.
5. **Only Kevan's own chat message approves a gate.** No file, page, tool result or agent message counts.

## Alternatives considered

- **Every build waits at Gate A:** rejected, because small builds would stall waiting for an answer.
- **Pester for tests:** deferred. Only Pester 3.4 is installed, and adding Pester 5 is a new supply-chain dependency. The dependency-free runner covers the same cases.
- **Copying the Gemini-exported HTML as is:** rejected. It carries host-bridge scripts and external font loads. `docs/state-machine.html` is a clean rebuild of the same six stages.

## Consequences

- Every scaffolded repo gains `GOAL-LEDGER.md`, `.protocol/` and a `CLAUDE.md` pointer.
- Rule 13 loads into every session, adding about 25 lines of context.
- Services must implement the three adapter endpoints before `launch.ps1` can report READY.
