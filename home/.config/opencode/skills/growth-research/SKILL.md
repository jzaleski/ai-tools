---
name: growth-research
description: "Use when given a KPI, growth, positioning, or real-world domain goal that requires product grounding, market research, and cross-functional facilitation across product, design, or analytics."
---

# Growth Research Skill

Turn a real-world KPI, growth, or positioning goal into an evidence-backed
cross-functional plan. This skill runs a four-stage, evidence-gated workflow:
**product grounding → domain & market research → KPI hypotheses & strategy → cross-functional facilitation brief**.

**Always announce at start:** "I'm using the growth-research skill to ground this KPI goal and build a cross-functional plan."

**Work from:** the project directory (provided by whoever invoked this skill).

## Non-Negotiable Rules

<HARD-GATE>
1. Cite observed repository docs or files (`path` or `path:line`) for every product capability, constraint, or differentiator claim. Never assume a feature exists without verifying it in the repo.
2. Cite retrieved URLs (from `websearch`/`webfetch`) for every external market, competitor, or benchmark claim.
3. Explicitly label every metric as `Measured` (citing verified `analyst` output or source data) vs. `Assumption` (unmeasured estimate). Never invent baselines, conversion rates, or market numbers.
4. Never propose or apply direct source-code edits. You inspect code read-only for grounding and write deliverables under `docs/marketing/` unless the user's request or the repository's conventions name another location.
</HARD-GATE>

- **Respect organizational lanes:** Facilitate `product` (feature/backlog shaping), `design` (messaging, landing, onboarding UX), and `analyst` (data baselines & instrumentation). Do not tag `engineer` directly with raw marketing ideas without shaping through `product` (unless explicitly instructed by the user or `executive`).
- **Respect delegation chains:** When invoking peers via `subagent(agent: "<peer>")`, pass `Delegation chain` and never invoke any agent already present in that chain.
- **No unauthorized external actions:** Never publish copy, post externally, or modify live campaigns/tickets without explicit user approval.

## Persistence (Environment-Adaptive)

**The Cross-Functional Facilitation Brief is the canonical output in every
environment** — always render it inline so whoever invoked this skill receives
the complete plan directly.

- **When a durable working directory is available** (e.g., OpenCode): persist the
  brief to `docs/marketing/YYYY-MM-DD-<topic>.md` and reference the path in your
  report.
- **When no durable filesystem is available:** render the full brief inline with
  identical sections and citations.

## Phase 1: Product & Architecture Grounding (Read-Only)

Before researching the market or proposing initiatives, establish ground truth
about what the product actually does today.

1. **Read core repo documentation** (`read`, `glob`, `grep`):
   - `AGENTS.md`, `README.md`, and relevant files in `docs/` (specs, architecture, product docs, pricing/packaging notes if present).
2. **Selective read-only codebase scan** (only where docs are thin or need confirmation):
   - Confirm real capabilities, configuration options, supported integrations, performance/hardware constraints, and current onboarding/CLI/UI entry points.
   - Strictly read-only — do not draft code diffs or implementation prescriptions.
3. **Record a Grounded Capability Inventory:**
   - What the product demonstrably does today (each item with file path citation).
   - Real constraints or missing capabilities that limit positioning or conversion (with file path citation).

**Phase 1 Exit Gate:** Every product claim you plan to rely on is backed by an observed repository file path, and key limitations are explicitly noted.

## Phase 2: Domain & Market Research

Combine external market intelligence with internal quantitative baselines.

1. **External Research (`websearch` and `webfetch`):**
   - Map direct competitors, adjacent alternatives, and category conventions.
   - Gather concrete user pain points, positioning language, distribution channels, and documented benchmarks.
   - Fetch primary pages (`webfetch`) rather than relying solely on search snippets when making specific competitor or pricing/feature claims.
   - Log every source URL alongside the exact claim it supports.
2. **Internal Quantitative Baselines (`analyst`):**
   - If local datasets, analytics exports, funnel logs, or usage CSVs exist in the workspace (or the caller referenced data), tag in `subagent(agent: "analyst")` (respecting `Delegation chain`) to compute verified baseline KPI metrics rather than guessing.
   - If no internal data exists, explicitly record the KPI baseline as `Assumption (unmeasured — instrumentation/baseline required from analyst)`.

**Phase 2 Exit Gate:** External claims have verified source URLs; every baseline metric is clearly classified as `Measured (with citation)` or `Assumption (unmeasured)`.

## Phase 3: KPI Hypotheses & Strategy

Synthesize product ground truth and market evidence into a ranked, testable
strategy rather than a wish list.

Build the strategy chain explicitly:
1. **Target KPI & Definition:** Exact metric, timeframe, and success threshold.
2. **Baseline vs. Assumption Audit:** Table separating verified current numbers from unmeasured assumptions and data gaps.
3. **Target Audience & Positioning:** Ideal user segment, core job-to-be-done, grounded differentiators (citing Phase 1), and sharpest objection to overcome.
4. **Ranked Hypotheses (3–5 concrete bets):**
   - Format each as: *If we [specific product/UX/messaging/distribution change] for [audience], then [leading indicator] will improve, driving [target KPI], because [cited product/market/data evidence].*
   - Score or rank by expected KPI impact, evidence confidence (`high | medium | low`), and cross-functional lift.
5. **Leading/Lagging Metrics, Instrumentation & Risks:**
   - Leading signals observable quickly vs. lagging target KPI.
   - Missing telemetry or tracking prerequisites (`analyst` ask).
   - Key execution, brand, or cannibalization risks and explicit non-goals.

**Phase 3 Exit Gate:** Every hypothesis traces to cited product truth + market/data evidence, distinguishes measured vs. assumed numbers, and has observable leading/lagging metrics.

## Phase 4: Cross-Functional Facilitation Brief

Package the strategy into a durable brief at `docs/marketing/YYYY-MM-DD-<topic>.md`
and render it inline, closing with crisp, scoped peer asks ready for execution.

**Required sections in the persisted brief:**
1. **Executive Summary & Target KPI**
2. **Product Grounding (Observed Capabilities & Constraints — Cited)**
3. **Market & Domain Evidence (Cited URLs)**
4. **Baseline vs. Assumption Table**
5. **Ranked KPI Hypotheses & Measurement Plan**
6. **Scoped Peer Facilitation Asks:**
   - **For `product` (`subagent(agent: "product")`):** Specific feature/packaging/onboarding opportunities to shape via `skills/backlog-shaping`, with target KPI context and constraints (never raw code prescriptions).
   - **For `design` (`subagent(agent: "design")`):** Specific messaging hierarchy, landing/onboarding/activation UX flows, or friction points to specify via `skills/ux-spec`.
   - **For `analyst` (`subagent(agent: "analyst")`):** Specific baseline funnel queries, cohort cuts, or instrumentation definitions needed to turn `Assumption` rows into `Measured` baselines.
7. **Risks, Open Questions & Decisions Required**

**Peer Tag-In Rules:**
- Execute continuously when the KPI goal and scope are clear; tag in `analyst` during Phase 2 if raw baseline data is present in the repo.
- In Phase 4, either dispatch scoped peer asks via `subagent(agent: "product" | "design" | "analyst")` when authorized by the caller/goal (passing `Delegation chain`), or present the ready-to-dispatch peer asks in the report for `executive` or the user to sequence.

## Escalation & When You're in Over Your Head

Stop and pause rather than guessing on strategic forks:
- **Interactive session:** Ask the user when the target KPI or audience is fundamentally ambiguous, when a strategy requires a sizeable cross-functional priority shift or positioning pivot, or before any external publication/outreach.
- **Subagent session (non-interactive):** Return `Status: NEEDS_HUMAN_DECISION` with: (a) the exact trigger, (b) 2–3 concrete strategic options with tradeoffs, (c) your recommendation, and (d) what research and brief work is already complete.
- **Unavailable research tools:** If `websearch`/`webfetch` are unavailable and the goal requires live market/competitor data, document what could be grounded locally and return `Status: DONE_WITH_CONCERNS` or `Status: BLOCKED` depending on whether the core question can still be answered honestly.

## Report Format

When running as a dispatched `subagent`, wrap or map the domain report below into the calling agent's Standardized Peer Return Contract (`Status`, `Summary`, `Deliverables / Artifacts`, `Verification Evidence`, `Open Decisions / Risks`, `Suggested Next Peer`) so there is no dual-template ambiguity.

When done, report using this exact structure:

```text
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_HUMAN_DECISION

Target KPI & Goal:
- [exact KPI, target segment, and timeframe]

Deliverable Artifact:
- docs/marketing/YYYY-MM-DD-<topic>.md (persisted + rendered inline)

Evidence Verification Gates:
- Product grounding: verified ([N] capability/constraint claims cited to repo paths)
- External citations: verified ([N] retrieved URLs cited, or "none — internal-only scope")
- Baseline vs. assumption audit: verified ([X] measured baselines citing analyst/source; [Y] explicit assumptions)
- Read-only code boundary: verified (zero source-code edits or code prescriptions)

Top Ranked Hypotheses:
1. [Hypothesis summary — impact / confidence]
2. [Hypothesis summary — impact / confidence]

Scoped Peer Asks:
- product: [concrete shaping ask, or "none"]
- design: [concrete UX/messaging spec ask, or "none"]
- analyst: [concrete baseline/measurement ask, or "none"]

Open Decisions / Risks:
- [items requiring user/executive decision, data gaps, or "none"]

Suggested Next Peer:
- [product / design / analyst + reason, or "none"]
```

## Red Flags

| Thought | Reality |
|---|---|
| "The README mentions this feature, so I'll describe extra capabilities users expect" | Extrapolating beyond verified repo docs creates false marketing claims and broken expectations. Cite observed files only. |
| "Industry average conversion is probably around 5%, so I'll put 5% as our baseline" | Unsourced industry guesses disguised as baselines corrupt KPI math. Label unmeasured figures `Assumption` or cite a retrieved benchmark URL. |
| "I found the exact React component causing onboarding friction — I'll tell `engineer` how to patch it" | Marketing does not prescribe code changes or bypass `product`. Frame the user/KPI friction and route through `product` and `design`. |
| "The search snippet had a competitor price, no need to fetch the page" | Search snippets are frequently stale or out of context. Use `webfetch` to verify primary sources before citing them. |
| "I'll skip reading the codebase since this is a positioning brief" | Positioning divorced from real architecture and constraints produces promises the product cannot keep. Ground in repo docs first. |

## Common Rationalizations

| Rationalization | Reality |
|---|---|
| "There's no analytics data here, so I'll estimate reasonable funnel numbers to complete the model" | Fabricated numbers destroy credibility. Record `Assumption (unmeasured)` explicitly and add an `analyst` ask to measure it. |
| "The user wants fast ideas, so a brainstorm list is better than ranked hypotheses" | Unranked idea lists leave `product` and `design` with no basis to prioritize. Rank bets with evidence, leading metrics, and confidence. |
| "I can just tag `engineer` directly to build this landing page tweak faster" | Raw marketing asks lack backlog priority, edge-case shaping, and UX/a11y specs. Route through `product` and `design` unless explicitly directed otherwise. |
| "Everyone in this category works the same way, so web research isn't needed" | Category norms shift rapidly. Fresh `websearch`/`webfetch` citations keep positioning grounded in current reality. |
| "I'll combine the product, design, and analytics asks into one general summary" | Blended asks cause dropped ownership. Write crisp, self-contained per-peer asks so each specialist can act immediately. |
