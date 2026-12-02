---
name: qa-verify
description: "Use when verifying a feature, API, or UI end-to-end, auditing test coverage for regressions, or expanding Playwright, curl, or automated integration test suites."
---

# QA Verify Skill

Verify real system behavior from the outside in and expand durable regression
coverage. This skill runs a four-stage, evidence-gated verification pipeline:
**coverage audit → live black-box probing → regression test expansion → QA evidence report**.

**Always announce at start:** "I'm using the qa-verify skill to verify behavior and expand regression coverage."

**Work from:** the project directory (provided by whoever invoked this skill).

## Non-Negotiable Rules

<HARD-GATE>
1. Never declare a feature, API, CLI, or UI flow verified without fresh execution evidence (Playwright output, curl response, CLI exit code, or test runner output) run in this turn. Reading code or recalling an earlier run is not verification.
2. Never patch production application source code directly to make a QA check or test pass. You own verification, regression tests, and reproducible bug packets — delegate application fixes to `engineer` via `subagent(agent: "engineer")` (or return the bug packet to the caller).
</HARD-GATE>

- **Real behavior over mocks.** Black-box probes hit the real running system (HTTP server, browser DOM, CLI binary) wherever possible.
- **No flaky waits.** Automated tests must use condition-based waiting (explicit locator assertions, polling for readiness, deterministic signals) — never arbitrary `sleep()` delays.
- **Respect delegation chains.** When tagging in `engineer`, `product`, `design`, or `security` via `subagent`, pass the current `Delegation chain` and never invoke an agent already in the chain.
- **No silent installs or destructive mutations.** Surface missing test dependencies or destructive test-environment requirements before acting.

## Phase 1: Coverage & Risk Audit

Before running probes or writing tests, map the attack surface and identify where
existing coverage is thin.

1. **Identify target surfaces** using `read`, `glob`, and `grep` (read-only):
   - Target user journeys (UI routes, forms, auth/session flows, navigation)
   - API contracts (methods, paths, status codes, payload schemas, auth headers)
   - CLI flows (flags, exit codes, stdout/stderr, config precedence, file outputs)
   - Adjacent regression boundaries (shared components, middleware, persisted formats, backwards-compatibility surfaces)
2. **Audit existing test suites** (`tests/`, `e2e/`, `*.spec.*`, `*.test.*`):
   - Which target paths already have automated assertions?
   - Which assertions test real end-to-end behavior vs. heavily mocked unit internals?
   - What critical gaps exist across: happy path, empty states, malformed/boundary inputs, error handling, state/validation transitions, and prior bug regressions?
3. **Define the verification matrix** (concise list of scenarios to probe live and which gaps warrant durable automated tests).

**Phase 1 Exit Gate:** You have a concrete list of target flows, identified coverage gaps, and the exact commands/tools you will use to probe them.

## Phase 2: Live Black-Box Probing

Exercise the running system directly and capture empirical evidence for every
scenario in your matrix.

| Surface | Preferred Tooling | Evidence to Capture |
|---|---|---|
| Web UI / Browser | Playwright MCP (when enabled) or Playwright CLI via `shell` | Visible DOM state, console errors (must be 0 unexpected), failed network requests, screenshots/traces |
| HTTP / REST / GraphQL API | `curl` or scripted HTTP client via `shell` | Request method/URL, HTTP status code, response headers & body shape, latency/timeout behavior |
| CLI / Scripts | Direct execution via `shell` | Exact command, exit code, stdout/stderr, generated/modified artifacts |

**Mandatory probe categories:**
1. **Happy path:** Primary expected user/API/CLI workflow end-to-end.
2. **Empty & boundary states:** Empty lists, zero/max values, special characters, missing optional fields, pagination edges.
3. **Error & invalid input states:** Validation failures, malformed payloads, network/upstream failures, non-existent IDs (verify clean status codes and error messages, no unhandled stack traces).
4. **Regression checks:** Adjacent flows that share state, routes, config, or schemas with the changed feature.

Security, auth/permission boundary probing, secrets detection, and CVE audits belong to `security` (`skills/security-audit`). If functional probing surfaces a suspected auth bypass or sensitive-data exposure, record the observed symptom and tag in `security`.

**When a defect reproduces:**
- Stop probing unrelated tweaks until you capture a minimal, deterministic reproduction.
- If the failure boundary is unclear, invoke the `skill` tool with `id: "debugging"` in read-only repro mode to isolate exact root-cause evidence without editing production source code.
- Record a reproducible bug packet (`Steps → Expected → Observed → Evidence`) for Phase 4.

**Phase 2 Exit Gate:** Every scenario in the matrix has an observed pass/fail outcome backed by fresh command, HTTP, or browser output captured in this turn.

## Phase 3: Regression Test Expansion

Codify the highest-value probes and uncovered regression boundaries into durable
automated tests so future changes cannot silently break them.

1. **Follow `skills/test-driven-development` good-test principles** (invoke `skill` with `id: "test-driven-development"` when adding non-trivial test suites):
   - Place tests where the repository keeps E2E, integration, or contract tests (`tests/`, `e2e/`, etc.) matching existing naming and runner conventions.
   - Assert observable user/API/CLI behavior rather than private implementation details.
   - Use condition-based waiting (Playwright web-first assertions, readiness probes) — zero arbitrary `sleep()`.
   - Isolate test state so tests are deterministic in parallel or repeated runs.
   - When adding a regression test for a newly found bug, run it immediately to prove it fails for the right reason (RED) before handing off to `engineer`.
2. **Verify fresh (`skills/verification-before-completion`):**
   - Run the newly added/updated tests via `shell` and read the full output.
   - Run the full relevant test suite via `shell` to confirm zero regressions and zero newly introduced flakes.
   - Never modify production application source files during this phase.

**Phase 3 Exit Gate:** New/expanded automated tests are clean, deterministic, and executed fresh in this turn (either GREEN for verified behavior or confirmed RED with clear failure output for an open bug packet).

## Phase 4: QA Evidence Report

Compile all empirical results into a structured report that is immediately
actionable by humans, `executive`, `engineer`, `product`, `design`, or `security`.

- **Pass/Fail Matrix:** Every probed scenario with tool/command, expected outcome, observed outcome, and status (`PASS` / `FAIL` / `BLOCKED`).
- **Coverage Delta:** Exact test files added or modified, number of new assertions, and full suite command + result.
- **Reproducible Bug Packets** (for every `FAIL`):
  - **Title & Severity:** Short summary + impact (`blocker | high | medium | low`)
  - **Steps to Reproduce:** Exact copy-pasteable commands, `curl` invocation, or Playwright steps
  - **Expected:** Cited spec, contract, or prior behavior
  - **Observed:** Exact status code, error text, console log, or screenshot/trace path
  - **Failing Regression Test:** Path and test name (if codified)
  - **Target Peer:** `engineer` (verified code defect), `product` (ambiguous/conflicting expected behavior), `design` (visual/UX/accessibility regression), or `security` (suspected auth/permission bypass, sensitive-data exposure, or security flaw)

**Peer Tag-In Rules:**
- When running interactively or authorized to follow through, tag in `subagent(agent: "engineer")` with the reproducible bug packet and failing regression test (include `Delegation chain`).
- When observed behavior conflicts with an ambiguous or missing requirement, tag in `subagent(agent: "product")` — or escalate if a product/compatibility decision is required.
- When visual layout, state handling, or WCAG accessibility regresses, tag in `subagent(agent: "design")`.
- When functional probing surfaces suspected auth/permission bypasses, sensitive-data exposure, or security flaws, record the observed symptom and tag in `subagent(agent: "security")` (with `Delegation chain`).

## Escalation & When You're in Over Your Head

Stop and escalate instead of guessing or weakening assertions:
- **Interactive session:** Ask the user directly when expected behavior is genuinely ambiguous, a breaking contract change is detected, or probing requires credentials/destructive actions against an external environment.
- **Subagent session (non-interactive):** Return `Status: NEEDS_HUMAN_DECISION` with: (a) the exact trigger, (b) 2–3 concrete options with tradeoffs, (c) your recommendation, and (d) all verification work already completed.
- **Missing environment/tooling:** If the target server cannot start, required fixtures/credentials are unavailable, or Playwright/browsers are not installed, return `Status: BLOCKED` stating the exact blocker and missing prerequisite.

## Report Format

When running as a dispatched `subagent`, wrap or map the domain report below into the calling agent's Standardized Peer Return Contract (`Status`, `Summary`, `Deliverables / Artifacts`, `Verification Evidence`, `Open Decisions / Risks`, `Suggested Next Peer`) so there is no dual-template ambiguity.

When done, report using this exact structure:

```text
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_HUMAN_DECISION

Scope Verified:
- [target feature, endpoints, UI flows, or CLI commands audited]

Live Verification Matrix:
| Scenario | Category | Command / Tool | Result | Evidence |
|---|---|---|---|---|
| [flow name] | happy / empty / error / boundary / regression | [exact cmd or Playwright probe] | PASS / FAIL / BLOCKED | [status code, exit code, console/network check, or artifact path] |

Regression Coverage Delta:
- Files added/modified: [paths, or "none"]
- Focused test run: [<command> → PASS/FAIL (X/Y)]
- Full suite run: [<command> → PASS/FAIL (X/Y)]

Reproducible Bug Packets:
- [Title (Severity) — Steps → Expected → Observed → Evidence → Target peer, or "none"]

Open Decisions / Risks:
- [ambiguous specs, untested environments, flaky dependencies, or "none"]

Suggested Next Peer:
- [engineer / product / design / security + reason, or "none"]
```

## Red Flags

| Thought | Reality |
|---|---|
| "The unit tests pass, so the feature works end-to-end" | Unit tests mock boundaries. Live black-box probes catch broken wiring, serialization, routing, and browser runtime errors. |
| "I can just tweak this one line in app code so my QA check passes" | QA never patches production app code. File a reproducible bug packet and failing test for `engineer`. |
| "I'll add a `sleep(2)` so the Playwright test stops flaking" | Arbitrary sleeps hide race conditions and make suites slow and brittle. Wait on explicit DOM, network, or state predicates. |
| "The happy path returned 200 OK, so verification is complete" | Most production bugs live in empty states, malformed inputs, and regressions on adjacent flows. |
| "It worked when I checked it earlier before the last edit" | Stale output is not evidence. Re-run the probe and suite fresh in this turn. |

## Common Rationalizations

| Rationalization | Reality |
|---|---|
| "Playwright MCP isn't enabled, so I can't test the UI" | Fall back cleanly to Playwright CLI via `shell`, `curl` for HTTP endpoints, or headless browser scripts — only mark `BLOCKED` if no runnable browser/target exists. |
| "The diff is small, so expanding regression tests is overkill" | Small diffs cause silent regressions when coverage is missing. Add at least one focused regression assertion for every uncovered behavior path. |
| "Console warnings in Playwright aren't blocking the UI" | Uncaught console errors and 4xx/5xx network responses signal broken assets, API mismatches, or React/hydration defects. Record and investigate every one. |
| "Writing a failing regression test for this bug wastes time when I can just describe it" | A failing test proves the reproduction is deterministic and gives `engineer` an immediate red-to-green target. |
| "I'll assume the empty-state behavior is intentional" | Never guess when spec and behavior diverge. Flag the ambiguity to `product` or return `NEEDS_HUMAN_DECISION`. |
