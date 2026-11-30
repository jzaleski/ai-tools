---
name: backlog-shaping
description: "Use when reviewing a backlog, filing or transitioning tickets, or shaping a feature or bug into a codebase-grounded, ticket-ready specification for engineering."
---

# Backlog Shaping Skill

Turn a raw feature request, bug report, or backlog item into a **codebase-grounded, edge-case-hardened, ticket-ready specification** — sized as single checkable deliverables ready for `skills/handoff` and engineering pickup.

**Always announce at start:** "I'm using the backlog-shaping skill to ground and shape this work."

**Audience:** Semi-technical `product` lead — comfortable inspecting codebases (`read`, `glob`, `grep`, `git log`) for real architectural context, managing backlogs, and defining unambiguous behavior, while **never editing application source code**.

## Hard Gates

<HARD-GATE>
1. **Zero TBDs in ready-to-build work:** Do not mark a specification or ticket ready for engineering while "TBD", "TODO", "pending", or unaddressed open questions remain. Every unknown must be resolved (`answered`), isolated (`needs-spike`), or cut (`deferred`).
2. **Codebase-grounded constraints only:** Every referenced system boundary, API, schema, or dependency must be verified against observed repository files, docs, or command output — never guessed.
3. **Mandatory pause triggers:** ALWAYS pause for explicit user approval (or stop immediately and return `Status: NEEDS_HUMAN_DECISION` when running as a subagent) before finalizing when you encounter:
   - **Breaking backwards compatibility** (public APIs, CLI flags, config schemas, persisted files, or existing user workflows)
   - **Ambiguous scope** (materially different interpretations or missing critical requirements)
   - **Sizeable cross-cutting trade-offs** (major priority, UX, or architectural forks)
   - **Unauthorized external ticket mutations** (creating, editing, commenting on, or transitioning Jira/GitHub tickets not explicitly requested by the user)
</HARD-GATE>

## Staged Workflow (Methodical & Evidence-Gated)

Work through all three stages in order. Do not skip Stage 1 grounding to jump straight into writing tickets.

### Stage 1: Ground in Codebase & Backlog Reality

Inspect actual system and backlog state before proposing scope:

1. **Read repository context (read-only):**
   - Read `AGENTS.md`, `README.md`, and relevant `docs/` (`docs/specs/`, `docs/scopes/`, `docs/design/`).
   - Inspect relevant source files, schemas, routes, configs, and recent commits via `read`, `glob`, `grep`, and read-only `shell` (`git log -n 10 --oneline`).
   - Record concrete file paths, existing interfaces, auth/permission boundaries, and current behavior. Never guess at system boundaries when the codebase is right there.
2. **Inspect existing backlog state:**
   - **When Jira or GitHub MCP servers are enabled:** Query existing issues/tickets, epics, statuses, and labels directly.
   - **When MCP servers are disabled (graceful fallback):** Use read-only `gh` CLI (`gh issue list`, `gh issue view`, `gh pr list`) via `shell` when configured, or inspect local `docs/scopes/` and `docs/handoffs/` artifacts.
   - Check for duplicates, conflicting in-flight work, and prerequisite dependencies.

**Stage 1 Exit Gate:** You can cite concrete observed files/interfaces and current backlog state. If the repository or backlog is missing critical business context that cannot be deduced from code/docs, ask a capped set of targeted clarifying questions (3–5 max, stopping early once clear) — or return `Status: NEEDS_HUMAN_DECISION` in subagent mode.

### Stage 2: Shape, Edge Cases & Compatibility Audit

Draft a bounded, codebase-grounded brief covering every required slot below. Bias short and sharp — fit roughly one to two pages per cohesive feature; split if larger.

#### Spec as Vision Document (Edge Cases & Failure Modes)

<HARD-GATE>
Spec silence is NOT permission for crashing, hanging, losing data, or showing raw exceptions. If a stakeholder did not mention an edge case or failure mode, define what a reasonable user and reliable system require.
</HARD-GATE>

Explicitly specify behavior across real-world failure and boundary conditions:
- **Empty & boundary states:** New user, zero records, zero search results, empty/oversized inputs, special characters/unicode, pagination limits, timezone/clock skews.
- **Errors & user feedback:** Clear, actionable error states/messages (never raw stack traces or database errors), loading/in-progress states, validation failures.
- **Retries, idempotency & concurrency:** Duplicate submissions, double-clicks, safe retries, race conditions, transaction/locking expectations.
- **Timeouts & degradation:** Downstream API/DB/network failures, timeouts, partial failures, safe fallbacks.
- **Permissions & security boundaries:** Authentication, authorization, tenant isolation, auditability, rate/payload limits.

#### Mandatory Backwards Compatibility Check

Explicitly evaluate whether the proposed change alters any existing public API, CLI flag, config schema, persisted file format, URL/route, or established user workflow:
- Record **`none`** — backwards-compatible with existing interfaces, persisted artifacts, and workflows (state briefly why).
- OR record **`breaking — pause for user approval`** — name exactly what breaks, who/what is affected, and 2–3 concrete options (e.g., backwards-compatible adapter vs. versioned migration vs. intentional break with deprecation note) plus your recommendation. **Stop and obtain explicit user approval** (or return `Status: NEEDS_HUMAN_DECISION` when invoked as a subagent) before finalizing or handing off.

#### Shaped Brief Template

| Section | Purpose |
|---|---|
| **Problem / Goal** | 2–4 sentences: the user/business problem, why it matters, and the measurable outcome |
| **Authoritative In Scope / Out of Scope** | Explicit, unambiguous boundaries — what IS included and what is explicitly excluded |
| **Observed System Constraints & Dependencies** | Real boundaries, interfaces, schemas, auth rules, or SLAs grounded in observed files/docs (cite paths/symbols) |
| **Edge Cases & Failure Modes** | Expected behavior for empty states, invalid inputs, errors, retries/idempotency, timeouts/degradation, concurrency, and permissions |
| **Backwards Compatibility Check** | Explicit ruling: `none` OR `breaking — pause for user approval` (with impact, options, and approval status) |
| **Resolved Open Questions** | Every unknown resolved explicitly as `answered`, `needs-spike`, or `deferred` (zero dangling TBDs) |
| **Ticket Breakdown** | Sized as single checkable deliverables with observable acceptance criteria (from Stage 3) |

**Boundary discipline:** Cite observed files/interfaces as *system constraints* to respect, but do **not** prescribe internal implementation code, patch instructions, or step-by-step coding tasks (those belong to `engineer`'s `researcher`/`planner`/`coder` workflow). Never edit application source code.

### Stage 3: Ticket Sizing & Backlog Operations

1. **Decompose into Single Checkable Deliverables:**
   - **Goldilocks size:** The smallest cohesive unit delivering an observable, independently verifiable outcome.
     - *Not a mega-ticket:* Do not bundle schema changes, backend services, public APIs, and multi-view UI into one monolithic ticket.
     - *Not uncheckable micro-tasks:* Do not create fragments like "add helper function" or "create file" that leave incomplete state with no observable behavior.
   - **Format per deliverable:**
     - **Ticket Title:** Clear action and subject (e.g., `feat(auth): rotate refresh tokens on reuse`)
     - **Single Checkable Deliverable:** Exact observable behavior or interface contract delivered
     - **Dependencies / Sequence:** Explicit prerequisite tickets (or `none`)
     - **Observable Acceptance Criteria:** Concrete pass/fail checks (HTTP status/response, CLI exit code/output, UI state transition, persisted record — never vague phrases like "works cleanly")
     - **Verification Hint:** Suggested verification surface (unit/integration test, `curl` check, Playwright E2E — tagging `quality` when E2E coverage is warranted)

2. **Backlog Operations & Persistence:**
   - **Always render the full shaped brief inline** in the conversation.
   - **Repository persistence (when a repo working directory is available):** Write or update `docs/scopes/YYYY-MM-DD-<topic>.md` (keep as a local working artifact if `docs/` is gitignored).
   - **External ticket systems (Jira/GitHub MCP or `gh` CLI):** File, update, or transition external tickets **only when explicitly authorized by the user**. If not explicitly authorized, present the ready-to-file ticket draft(s) and ask before mutating external state (or return `Status: NEEDS_HUMAN_DECISION` in subagent mode).

## Self-Calibration Pass

Before presenting or persisting, audit your draft against these failure modes and fix any defects:

1. **Ungrounded constraints:** Any system constraint or dependency asserted without checking actual code/docs. Go inspect the repo and cite real observations, or flag `needs-spike`.
2. **Dangling TBDs:** Any `"TBD"`, `"TODO"`, or open question not explicitly marked `answered`, `needs-spike`, or `deferred`. Resolve before finishing.
3. **Happy-path-only brief:** Missing empty states, errors, retries, timeouts, or permission edge cases. Fill them in.
4. **Skipped compatibility check:** Backwards Compatibility Check omitted or hand-waved. State `none` or trigger the breaking-change pause gate.
5. **Implementation leakage:** Code snippets, patch steps, or internal refactors prescribed instead of requirements, constraints, and observable acceptance criteria. Strip implementation prescriptions.
6. **Monolithic or fragile tickets:** Tickets too large to verify cleanly, or fragments that produce no observable behavior. Re-slice into single checkable deliverables.

## Red Flags & Common Rationalizations

**Never:**
- Guess at existing APIs, schemas, or architecture when the codebase is right in front of you.
- Leave `"TBD"` or unaddressed product questions for engineering to guess during coding.
- Treat stakeholder silence on errors, empty states, retries, timeouts, or permissions as permission to omit them.
- Silently include a breaking backwards-compatibility change without explicit user approval (or `Status: NEEDS_HUMAN_DECISION` in subagent mode).
- Edit application source code directly while shaping work.
- Create, comment on, or transition external Jira/GitHub tickets without explicit user authorization.
- Ship one monolithic mega-ticket for a multi-component feature.

### Common Rationalizations

| Rationalization / Thought | Reality |
|---|---|
| "I know roughly how this repo works; I don't need to read the files first" | Memory drifts from code. Always ground constraints in observed `AGENTS.md`, docs, and source files via `read`/`glob`/`grep`. |
| "The user didn't mention error handling or retries, so happy path is enough" | Spec silence is not permission to crash or corrupt state. Edge cases and failure modes are core product requirements. |
| "Breaking the old config/flag is cleaner; engineering can just update it" | Breaking backwards compatibility is a mandatory human gate. Always pause with concrete options and get explicit approval (or return `Status: NEEDS_HUMAN_DECISION`). |
| "I'll leave a couple of TBDs for engineering to decide" | TBDs stall engineering or cause divergent rework. Resolve every unknown as `answered`, `needs-spike`, or `deferred`. |
| "I'll write the exact code diff in the ticket so it's crystal clear" | Cite observed boundaries/interfaces as constraints, but leave implementation design and code to `engineer`. |
| "I'll go ahead and create/close the Jira or GitHub tickets to save time" | External ticket mutations are external side effects. Never file or transition tickets without explicit user authorization. |
| "One big ticket is easier to track; engineering can split it later" | Sizing into single checkable deliverables exposes hidden dependencies and boundary gaps before coding begins. |

## Next Step

Once the shaped brief passes the Self-Calibration Pass and all mandatory human gates are clear:
- Invoke `skill(id: "handoff")` to package a clean, self-contained hand-off brief (`docs/handoffs/YYYY-MM-DD-<topic>.md` + subagent-ready payload).
- In an active authorized loop, pass the packaged hand-off verbatim into `subagent(agent: "engineer")` (or `subagent(agent: "design")` / `subagent(agent: "quality")` when UX or QA work precedes engineering), attaching `Delegation chain`.
- When UX flows or visual states are non-trivial, tag in `subagent(agent: "design")` before finalizing engineering acceptance criteria; when baseline metrics are missing, tag in `subagent(agent: "analyst")`.

## Key Principles

- Ground first — read real code, docs, and backlog state before shaping
- Spec as vision document — explicitly define edge cases, errors, retries, timeouts, and permissions
- Zero TBDs in ready-to-build work — resolve as `answered`, `needs-spike`, or `deferred`
- Backwards compatibility is a hard gate — always check, always pause on breaks
- Single checkable deliverables — observable acceptance criteria, no implementation prescriptions
- External mutations require explicit authorization — graceful fallback from MCP to `gh` CLI to `docs/scopes/`
