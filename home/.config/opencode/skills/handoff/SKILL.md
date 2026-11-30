---
name: handoff
description: "Use when shaped work or a backlog ticket is ready to be packaged into a self-contained brief for engineering or another specialist to execute."
---

# Handoff Skill

Package a codebase-grounded shaped brief or verified backlog ticket into a **self-contained execution brief** — deliverable both as a human-liftable artifact (`docs/handoffs/`) and as a verbatim payload ready for `subagent` peer dispatch (`engineer`, `design`, `quality`, etc.).

**Always announce at start:** "I'm using the handoff skill to package this work for execution."

**Audience:** `product`, `executive`, or any lead packaging shaped work for `engineer` (or another specialist such as `design` or `quality`) to execute cleanly in a fresh session.

## Input

A shaped, codebase-grounded brief or verified ticket:
- In-repo: a shaped brief at `docs/scopes/YYYY-MM-DD-<topic>.md` (output of `skills/backlog-shaping`).
- Inline or external: an inline shaped brief or verified Jira/GitHub ticket containing authoritative scope, observed constraints, edge cases, backwards compatibility ruling, and observable acceptance criteria.

If the input has **not** been shaped yet (missing observed system constraints, authoritative scope, edge cases, backwards compatibility check, or resolved open questions), stop and invoke or recommend `skill(id: "backlog-shaping")` first. Never fabricate missing product decisions during packaging — a hand-off repackages shaped material, it does not invent scope.

## Pre-Handoff Verification Checklist (Hard Gate)

<HARD-GATE>
Do NOT generate the hand-off package or dispatch it to a peer specialist until every item below is verified. A defective hand-off forces downstream specialists to stall, guess, or build the wrong thing.
</HARD-GATE>

Audit the input against all **7 criteria**:

1. **No TBDs or Placeholders:**
   - Scan for `"TBD"`, `"TODO"`, `"to be determined"`, `"pending"`, or placeholder markers.
   - Every requirement, boundary, and constraint must be resolved or explicitly isolated under **Open Risks / Spikes**.
2. **Confirmed Interfaces & Boundaries:**
   - External dependencies, observed system boundaries, and integration points are explicitly identified and grounded in verified code/docs.
   - Authoritative In Scope vs. Out of Scope boundaries are unambiguous.
3. **Explicit Observable Acceptance Criteria:**
   - Every deliverable has concrete, testable pass/fail criteria defining observable behavior (HTTP status/responses, CLI exit codes/output, UI states, state transitions, persisted artifacts) — never vague statements like "works well".
4. **Zero Reliance on Conversational Memory:**
   - The package is 100% self-contained.
   - A specialist starting in a fresh session with zero prior chat history can understand the full context, constraints, and acceptance criteria without asking "what did you mean by this?"
5. **Zero Implementation / Code Prescriptions:**
   - The package defines *what* is required, *which existing constraints/interfaces to respect*, and *how completion is verified* — NOT internal code patches, step-by-step coding plans, or prescribed refactors. (Those belong to `engineer`'s `researcher`, `planner`, and `coder` skills.)
6. **Strict Scope Traceability:**
   - Every item traces directly back to the shaped brief or verified ticket. Zero new requirements or speculative scope invented during packaging.
7. **Backwards Compatibility Gate Confirmed:**
   - Compatibility impact is explicitly recorded (`none — backwards-compatible` OR `breaking — approved by user`).
   - If a breaking change has **not** been explicitly approved by the user, **STOP** — pause for user approval (or return `Status: NEEDS_HUMAN_DECISION` when running as a subagent). Never hand off an unapproved breaking change.

## The Hand-Off Artifact

A bounded, execution-ready brief. Bias short — it should read as a clean, self-contained statement of work that `engineer` (or `design`/`quality`) can pick up immediately.

| Section | Purpose |
|---|---|
| **Summary** | 2–4 sentences — what this work is, in clear execution terms |
| **Target Specialist** | Primary receiving agent (`engineer`, `design`, `quality`, etc.) and any downstream collaborators |
| **Goal / Outcome** | The concrete outcome the receiving specialist is asked to achieve |
| **Authoritative Scope** | In scope / out of scope, carried verbatim from the shaped brief or ticket |
| **Key Constraints & Observed System Boundaries** | Grounded system boundaries, existing interfaces, auth/SLA rules, and dependencies to respect |
| **Backwards Compatibility** | Explicit ruling (`none — backwards-compatible` OR `breaking — user-approved` with migration/compatibility requirements) |
| **Edge Cases & Expected Behaviors** | Expected behavior for empty states, invalid inputs, error handling, retries/idempotency, timeouts/degradation, and permissions |
| **Acceptance Criteria** | Concrete, observable verification checks judging completion |
| **Open Risks / Spikes** | Anything explicitly flagged `needs-spike` or deferred, surfaced up front |
| **Deliverable / Ticket Breakdown** | Single checkable deliverables matching the shaped brief (preserve the breakdown; do not re-slice) |

If the shaped brief was decomposed into multiple tickets, produce either one hand-off package per ticket or one package listing the ordered ticket set — matching the shaped breakdown without inventing a new decomposition.

## Dual Delivery Mode

Every hand-off supports **both** human pickup and autonomous agent-loop dispatch:

### 1. Human-Liftable Artifact (Always)
- **Inline rendering is canonical:** Always render the complete Hand-Off Artifact inline in the conversation.
- **Repository persistence (when a repo working directory is available):** Write a **new, separate** file at `docs/handoffs/YYYY-MM-DD-<topic>.md` (distinct from `docs/scopes/YYYY-MM-DD-<topic>.md` so it stays cleanly liftable without carrying raw shaping history; keep as a local working artifact if `docs/` is gitignored).

### 2. Subagent-Ready Payload (Peer Tag-In Mode)
When `product` or `executive` is ready to tag in the target specialist directly in an active loop (all 7 Pre-Handoff Verification Checklist gates passed, target is **not** already in `Delegation chain`, and no unresolved human pause gate applies), pass the Hand-Off Artifact verbatim inside the OpenCode V2 `subagent` prompt envelope:

```text
Delegation chain: <caller-chain> (do NOT delegate back to any agent in this chain)
Execution context: subagent (non-interactive — if a mandatory human gate triggers, return Status: NEEDS_HUMAN_DECISION instead of asking the user directly)

Working directory: <absolute path>
Reference artifact: docs/handoffs/YYYY-MM-DD-<topic>.md

[Verbatim Hand-Off Artifact]

Report back using the standardized peer return contract:
Status | Summary | Deliverables / Artifacts | Verification Evidence | Open Decisions / Risks | Suggested Next Peer
```

Invoke `subagent(agent: "engineer")` (or `subagent(agent: "design")` / `subagent(agent: "quality")`) directly with this payload. Do **not** auto-dispatch when the user asked only for a drafted artifact, when external approval is still pending, or when the target agent is already in the `Delegation chain`.

## Self-Calibration Pass

After drafting, review against these anti-patterns and fix before delivering or dispatching:

1. **Scope invention:** The package contains scope, constraints, or criteria not present in the shaped brief/ticket. Strip it.
2. **Implementation leakage:** The package dictates code changes, patch steps, or internal task plans. Remove implementation prescriptions while keeping grounded interface/boundary constraints.
3. **Ballooning:** The package has grown past a crisp, digestible statement of work. Trim prose without dropping acceptance criteria or edge cases.
4. **Unapproved breaking change:** A breaking backwards-compatibility impact is missing or lacks explicit user approval. Pause and resolve before delivering.
5. **Memory dependence:** References "as we discussed" or assumes prior chat context. Rewrite so a fresh session needs nothing outside this package.
6. **Implicit risks:** Known unknowns or spikes buried or omitted. Surface every one under **Open Risks / Spikes**.

## Red Flags & Common Rationalizations

**Never:**
- Hand off a brief containing `"TBD"`, `"TODO"`, or unresolved product questions.
- Assume the receiving agent remembers prior conversation turns.
- Dictate internal code implementations, diffs, or coding sub-task steps.
- Package unshaped stakeholder notes without running `skills/backlog-shaping` first.
- Add "nice-to-have" requirements during packaging that were never shaped.
- Hand off or dispatch an unapproved breaking backwards-compatibility change.
- Dispatch a peer via `subagent` if that agent is already in the `Delegation chain`.

### Common Rationalizations

| Rationalization / Thought | Reality |
|---|---|
| "I can leave a few TBDs for engineering to figure out" | Placeholders force downstream specialists to guess or stall. Resolve every unknown or explicitly scope it as a research spike. |
| "The specialist was discussed earlier in this thread, so they have the context" | Fresh sessions and `subagent` calls start with zero conversational memory. Every required detail must live inside the hand-off package. |
| "I'll spell out the code edits and task steps to save engineering time" | Implementation plans and code belong to `engineer`'s `planner` and `coder` skills. Hand-offs specify requirements, constraints, edge cases, and observable acceptance criteria. |
| "We can skip acceptance criteria because the goal is obvious" | Without explicit observable criteria, neither `engineer`, `reviewer`, nor `quality` can verify completion objectively. |
| "I'll add a couple of good extra ideas while packaging" | Handoff repackages shaped material; it never invents scope. New ideas go through `skills/backlog-shaping`. |
| "Backwards compatibility probably doesn't matter here, I'll skip that section" | Skipping the Backwards Compatibility Gate risks silent breaking changes. Always record `none` or confirmed user approval explicitly. |

## Next Step

- **In an active authorized loop:** Dispatch the packaged payload directly via `subagent(agent: "<target>")` with `Delegation chain` attached (when `<target>` is not already in the chain and no human pause trigger remains).
- **For human pickup / review:** End the inline artifact with:
  > *Ready for `<target>` — pass this brief to the `<target>` agent or reference `docs/handoffs/YYYY-MM-DD-<topic>.md`.*

## Key Principles

- Repackage, never expand — every item traces back to the shaped brief or verified ticket
- Dual delivery — human-liftable (`docs/handoffs/` + inline) AND verbatim-ready for `subagent` peer dispatch
- 100% self-contained — zero dependence on conversational memory or raw shaping history
- Hard-gated — zero TBDs, confirmed observable acceptance criteria, confirmed Backwards Compatibility Gate
- No implementation leakage — define requirements, constraints, and verification criteria, not code patches
