---
name: kasa-build-orchestrator
description: >-
  Master step-by-step building workflow for Kasa across Phases 1 to 5. Use when
  implementing any phase, delegating work to subagents, or verifying that a
  phase passes all anti-hallucination, zero-slop, test, and QA gates.
---

# Kasa Agentic Build Orchestrator

Use this workflow whenever building or verifying a phase of **Kasa**. It enforces a strict **Plan -> Build Slice -> Automated Gate -> Independent Review -> Visual/E2E QA** loop so no phase advances with broken code, missing requirements, or UI slop.

## Core Execution Loop (Per Sub-Step)

1. **Ground in Specs (No Guessing):**
   - Read `docs/initial-setup.md`, `docs/AGENTIC_BUILD_WORKFLOW.md`, and (for UI) `docs/FIGMA_MAP.md`.
   - Read existing files in the target module before editing.
2. **Implement One Small Slice:**
   - Keep each slice focused (e.g., "SQLx migrations + DB pool", "Google JWKS + JWT middleware", "Drift schema + UUIDv7").
   - Zero placeholders: no `TODO`, `unimplemented!()`, `UnimplementedError`, or fake hardcoded data in production paths.
3. **Run the Dockerized Automated Gate:**
   - Backend slice: `docker compose run --rm rust cargo check --all-targets && docker compose run --rm rust cargo clippy --all-targets -- -D warnings && docker compose run --rm rust cargo test`
   - Flutter slice: `docker compose run --rm flutter flutter analyze && docker compose run --rm flutter flutter test`
   - Fix **all** errors and warnings before moving on.
4. **Independent Subagent Code Review (Fresh Context):**
   - Invoke a `research` subagent with role `"Code & Spec Reviewer"` to inspect `git diff` against:
     - `AGENTS.md` + `.agents/rules/architecture.md`
     - `docs/initial-setup.md` requirements for the current phase
     - Zero-slop checklist (no floats for money, no missing `user_id` filter, no missing `deleted_at IS NULL`, no blocking loaders, no hardcoded colors).
   - Address every High/Medium finding and re-run the automated gate.
5. **User Testing & Visual QA (Phases 3, 4, 5):**
   - Activate the `kasa-e2e-qa` skill to boot the Dockerized stack (`postgres` + `backend` + `web`) and run the `browser` subagent across Phone (`390x844`), Tablet (`1024x768`), and Desktop (`1440x900`).
   - Compare rendered screenshots against Figma MCP `get_screenshot` outputs and fix discrepancies before closing the phase.

## Subagent Delegation Map

| Role | Subagent Type | Responsibility |
| :--- | :--- | :--- |
| **Spec & Codebase Researcher** | `research` | Inspect existing code, verify contracts, check `docs/initial-setup.md` |
| **Code & Spec Reviewer** | `research` | Fresh-context audit of `git diff` against `AGENTS.md` and zero-slop checklist |
| **Live Browser QA Tester** | `browser` | Execute real user flows in Chrome at Phone/Tablet/Desktop viewports & capture screenshots |
| **Parallel Implementation Worker** | `self` (only for disjoint modules) | Build independent modules in parallel when interfaces are already locked |

## Phase Completion Criteria

Never mark a phase complete until ALL of the following are true:
- [ ] All acceptance criteria in `docs/AGENTIC_BUILD_WORKFLOW.md` for this phase are met.
- [ ] Dockerized build + lint + unit/integration test gates pass with zero errors and zero warnings.
- [ ] Independent `Code & Spec Reviewer` subagent signs off with zero unresolved High/Medium issues.
- [ ] (Phases 3–5) `browser` subagent verified live UI flows and visual parity with Figma.
