---
name: triage
description: "Use when a raw, unsorted inbound request, bug report, or goal arrives and needs fast classification and routing before deeper work begins."
---

# Triage Skill

Classify a raw, unsorted inbound request, bug report, or goal and produce a **fast triage decision** that identifies what kind of work it is, which specialist lane owns it, and whether to tag in that specialist directly or return a pointer to the user.

**Always announce at start:** "I'm using the triage skill to classify and route this request."

**Audience:** `executive`, `product`, `support`, or any specialist fielding an unsorted inbound request.

## What Triage Is (and Is Not)

- **Is:** a fast, single-pass, inline-only classification that routes each distinct ask to its rightful owner.
- **Is not:** a shaping session, deep debugging pass, or implementation plan. Triage does **not** gather detailed requirements, reproduce bugs deeply, inspect entire codebases, or estimate effort — that belongs to the destination specialist and its skills (such as `skills/backlog-shaping` or `skills/debugging`). Keep it quick.

## Behavior — Fast, Single-Pass

Read the request and emit the triage decision immediately. Do **not** run an iterative refinement loop.

The only time to ask a question during triage is when a single answer would clearly flip the classification. Otherwise, when critical context is missing, classify the item as **`needs-info`** and list the specific questions needed to classify it.

## Routing Destinations & Explicit Criteria

Classify each distinct ask into **exactly one** of these **10 buckets** (8 specialist lanes + 2 terminal outcomes):

### 1. `product` (`skills/backlog-shaping`)
- **Explicit Criteria:**
  - New user-facing capabilities, ambiguous feature ideas, or product workflow changes where requirements, boundaries, or edge cases are not yet settled.
  - Backlog reviews, ticket prioritization, roadmap trade-offs, or turning rough requests/bugs into ticket-ready specifications.
- **Recommended Next Step:** Run `skill(id: "backlog-shaping")` (if already in `product`) or tag in `subagent(agent: "product")` (with `Delegation chain`) / route to `product`.

### 2. `engineer`
- **Explicit Criteria:**
  - Well-specified technical tasks with clear scope, boundaries, and interfaces requiring zero product discovery.
  - Verified, reproducible bug fixes with concrete observed vs. expected behavior.
  - Trivial fixes, dependency updates, typo corrections, or scoped code refactors.
- **Recommended Next Step:** Tag in `subagent(agent: "engineer")` (with `Delegation chain`) or route to `engineer` (Path A trivial change, Path B parallel tasks, or Path C full lifecycle).

### 3. `quality`
- **Explicit Criteria:**
  - End-to-end, browser (Playwright), HTTP (`curl`), API contract, or CLI black-box verification of a feature or release.
  - Test coverage audits and incremental regression test suite expansion.
- **Recommended Next Step:** Tag in `subagent(agent: "quality")` (with `Delegation chain`) or route to `quality` (`skills/qa-verify`).

### 4. `support`
- **Explicit Criteria:**
  - Information or "how does X work?" questions answerable from codebase, docs, configs, or logs.
  - Unverified inbound bug reports or operational incidents needing reproduction, log inspection, and boundary evidence before ticketing or fixing.
- **Recommended Next Step:** Tag in `subagent(agent: "support")` (with `Delegation chain`) or route to `support` (read-only investigation / `skills/debugging` repro).

### 5. `analyst`
- **Explicit Criteria:**
  - Extracting, cleaning, and normalizing raw datasets from files (PDF, XLSX, CSV/TSV, JSON, HTML, Markdown, text).
  - Quantitative analysis, KPI/metric reconciliation, cohort comparisons, trend analysis, outlier checks, or structured reporting.
- **Recommended Next Step:** Tag in `subagent(agent: "analyst")` (with `Delegation chain`) or route to `analyst` (`skills/ingest` → `skills/analyze` → `skills/report`).

### 6. `marketing`
- **Explicit Criteria:**
  - Real-world KPI, growth, adoption, positioning, or go-to-market goals requiring domain/market research and cross-functional facilitation across `product`, `design`, and `analyst`.
  - Competitive analysis, messaging strategy, or launch planning.
- **Recommended Next Step:** Tag in `subagent(agent: "marketing")` (with `Delegation chain`) or route to `marketing` (`skills/growth-research`).

### 7. `design`
- **Explicit Criteria:**
  - User experience flows, UI layout and interaction specifications, information architecture, or design-system patterns.
  - Visual/UX reviews, complete UI state design (empty/loading/error/responsive), or WCAG accessibility audits.
- **Recommended Next Step:** Tag in `subagent(agent: "design")` (with `Delegation chain`) or route to `design` (`skills/ux-spec`).

### 8. `security` (`skills/security-audit`)
- **Explicit Criteria:**
  - Secrets or credential leak checks (`gitleaks`), dependency/CVE vulnerability audits (`osv-scanner`), or black-box security posture reviews.
  - Auth/permission boundary probing, exposure/hardening checks (headers, CORS, cookies, bind address), or suspected security vulnerabilities/incidents.
- **Recommended Next Step:** Tag in `subagent(agent: "security")` (with `Delegation chain`) or route to `security` (`skills/security-audit`).

### 9. `needs-info`
- **Explicit Criteria:**
  - The request is too vague, fragmented, or empty to evaluate actionability or pick a lane without guessing.
  - Missing essential context (e.g., affected component, environment, goal, or reproduction context) without which routing is speculation.
- **Recommended Next Step:** Return to the requester (or return `Status: NEEDS_HUMAN_DECISION` when running as a subagent) with the targeted questions listed.

### 10. `not-actionable`
- **Explicit Criteria:**
  - Out of scope for the product or organization.
  - Exact duplicate of an already active or recently completed work item.
  - Obsolete, contradictory, or fundamentally infeasible request.
- **Recommended Next Step:** Reject or defer with a concise one-line technical or policy rationale.

### Routing Summary Table

| Bucket | Destination | Explicit Trigger Criteria | Recommended Next Step |
|---|---|---|---|
| **`product`** | `product` (`skills/backlog-shaping`) | Ambiguous feature/workflow ask, backlog review, prioritization, or unsettled requirements | Run `skills/backlog-shaping` or tag in `subagent(agent: "product")` |
| **`engineer`** | `engineer` | Well-specified technical task, verified reproducible bug fix, or clear refactor | Tag in `subagent(agent: "engineer")` or route to `engineer` |
| **`quality`** | `quality` | E2E/Playwright/`curl` verification, contract checks, or regression coverage expansion | Tag in `subagent(agent: "quality")` or route to `quality` |
| **`support`** | `support` | Info question ("how does X work?") or unverified bug report needing repro/investigation | Tag in `subagent(agent: "support")` or route to `support` |
| **`analyst`** | `analyst` | Raw file ingestion, quantitative analysis, reconciliation, or structured reporting | Tag in `subagent(agent: "analyst")` or route to `analyst` |
| **`marketing`** | `marketing` | KPI/growth/positioning goal requiring market research & cross-functional facilitation | Tag in `subagent(agent: "marketing")` or route to `marketing` |
| **`design`** | `design` | UX/UI flows, visual/interaction specification, or WCAG accessibility audit | Tag in `subagent(agent: "design")` or route to `design` |
| **`security`** | `security` (`skills/security-audit`) | Secrets/credential leak checks, dependency CVE audits, auth/permission boundary probing, or exposure/hardening reviews | Tag in `subagent(agent: "security")` or route to `security` |
| **`needs-info`** | Requester / User | Missing critical context needed to classify without guessing | Return targeted questions (or `Status: NEEDS_HUMAN_DECISION`) |
| **`not-actionable`** | Reject / Defer | Out of scope, duplicate, obsolete, or fundamentally infeasible | Reject/defer with one-line rationale |

## Loop-Aware Action Mode (Tag-In vs. Human Pointer)

Triage itself is stand-alone and does **not** invoke another agent or skill during classification — it emits the routing decision and tells the calling agent how to proceed:

- **Run locally:** The calling agent *is* the destination specialist (for example, `product` classifying an ask into `product` proceeds to `skill(id: "backlog-shaping")`; `support` classifying an ask into `support` proceeds to investigation / `skill(id: "debugging")`).
- **Tag in peer via `subagent(agent: "<target>")`:** Appropriate when the calling agent is coordinating an active loop (`executive` or a peer specialist), the request is bounded and unambiguous, `<target>` is **not** already in the `Delegation chain` (DAG anti-loop rule), and no mandatory human pause trigger applies (ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-off, or unauthorized external side effect). Always pass `Delegation chain: <current-chain>` in the `subagent` prompt.
- **Surface pointer to user:** Required when the bucket is `needs-info` or `not-actionable`, when `<target>` is already present in the `Delegation chain` (cannot delegate back), when the calling agent was only asked to classify without executing, or when a mandatory human pause trigger requires a user decision first (in subagent mode, return `Status: NEEDS_HUMAN_DECISION`).

## The Triage Artifact

Bounded and short — a fast routing decision, not a document. Render it inline.

| Section | Cap | Purpose |
|---|---|---|
| **Request Summary** | 1–3 sentences | Restate the inbound request in neutral terms |
| **Classification** | 1 line | Exactly one of the 10 buckets (`product` / `engineer` / `quality` / `support` / `analyst` / `marketing` / `design` / `security` / `needs-info` / `not-actionable`) |
| **Rationale** | 1–3 bullets | Concrete signals justifying this bucket |
| **Recommended Next Step** | 1 line | Concrete destination pointer (e.g., `→ tag in subagent(agent: "support")` or `→ run skill(id: "backlog-shaping")`) |
| **Action Mode** | 1 line | `run-locally`, `tag-in via subagent(agent: "<target>")` (with `Delegation chain`), or `surface-to-user` (with reason) |
| **Signals & Unknowns** | bullets | What is known vs. missing; for `needs-info`, the exact targeted questions to ask back |
| **Urgency / Notes** | optional, 1–2 lines | Time-sensitivity, multi-ask split notes, or loop/pause caveats |

## Self-Check (Quick)

Before presenting, scan for these and correct:

1. **Multi-ask splitting:** If the inbound request contains multiple distinct asks belonging in different buckets (e.g., "why did exports fail yesterday, and can we redesign the export modal?"), split them explicitly and emit a separate classification per ask (`support` + `design`/`product`). Never force one bucket or invent a hybrid bucket.
2. **Scope creep inside triage:** If the artifact drifted into deep requirements, solution design, or effort estimates, trim back to classification + pointer.
3. **Hedged classification:** If no single bucket was chosen ("could be `engineer` or `product`"), pick the right bucket based on whether requirements/repro are settled — or use `needs-info` with explicit questions.
4. **Loop safety:** Before recommending `tag-in via subagent(agent: "<target>")`, verify `<target>` is not already in the `Delegation chain` and is not `executive` or the calling agent itself.

## Red Flags & Common Rationalizations

Watch out for these anti-patterns and shortcuts during triage:

**Never:**
- Route to `engineer` when requirements, user experience, or bug reproduction are still unresolved.
- Route an unverified user bug report straight to `engineer` without reproduction when `support` should verify and gather evidence first.
- Route a trivial 1-line verified fix through `product` (`skills/backlog-shaping`).
- Start gathering deep requirements, writing specs, or estimating effort inside triage.
- Emit a hedged classification ("it could be `engineer` or `product`").
- Guess what a vague request meant instead of classifying as `needs-info`.
- Fabricate a hybrid bucket for a multi-ask request instead of splitting it.
- Recommend tagging in an agent already in the `Delegation chain` (creating a delegation loop).

### Common Rationalizations

| Rationalization / Thought | Reality |
|---|---|
| "I can quickly shape requirements while triaging" | Triage is a fast front door, not a shaping session. Unstructured shaping produces premature commitments; route to `product` (`skills/backlog-shaping`). |
| "It sounds technical, so send it straight to `engineer`" | Technical-sounding asks often hide unresolved UX, compatibility, or scope questions. If requirements are unsettled, route to `product`; if it's an unverified bug report, route to `support`. |
| "The request is short, so it must be a quick `engineer` task" | Brevity is not simplicity. "Add OAuth" is two words and major product/architectural work. Route by settled clarity, not word count. |
| "Someone asked to test the checkout flow — send to `engineer`" | Black-box E2E/Playwright verification and regression coverage expansion belong to `quality`, not `engineer`. |
| "Someone asked to check for leaked secrets, CVEs, or auth bypasses — send to `quality` or `engineer`" | Black-box security scanning (secrets, CVEs, auth/permission boundaries, exposure) belongs to `security` (`skills/security-audit`). |
| "They asked to improve conversion — send straight to `engineer` or `design`" | Open-ended KPI/growth goals need domain grounding and hypothesis framing first — route to `marketing`, which facilitates `product`, `design`, and `analyst`. |
| "I'll guess what they meant instead of classifying `needs-info`" | Guessing routes work to the wrong specialist and wastes turns. Use `needs-info` with crisp, targeted questions. |
| "This touches two domains, so I'll invent a combined bucket" | Split multi-ask requests into separate items and classify each into exactly one bucket. |

## Persistence

**Inline-only.** Triage is a fast, lightweight routing decision — render the artifact in the conversation and do **not** write a file. Durable artifacts begin at the destination skill (`docs/scopes/`, `docs/design/`, `docs/marketing/`, etc.).

## Key Principles

- Fast and single-pass — classify and route, do not shape or solve
- Exactly one of the 10 buckets per ask (split multi-ask requests explicitly)
- Loop-aware — state clearly whether to run locally, tag in via `subagent(agent: "<target>")` with `Delegation chain`, or surface to the user
- Inline-only — never write a file during triage
- Stand-alone — triage classifies and recommends; the calling agent executes the next step
