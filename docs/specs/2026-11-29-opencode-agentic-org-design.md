# OpenCode V2 Agentic Organization, Personas & Skills Redesign — Design

**Status:** Draft (Pending User Review)  
**Author:** engineer agent (with jzaleski)  
**Date:** 2026-11-29

---

## 1. Intent & Why

The current OpenCode setup (`home/.config/opencode/`) has three primary agents (`engineer`, `data`, `product`) and 15 vendored skills. `engineer` works well as an adaptive daily builder and `data` works well because of its systematized, methodical, evidence-gated pipeline (`ingest → analyze → report`). However, three structural gaps block evolving this setup into a reliable multi-persona **agentic loop**:

1. **Missing functional personas:** There is no dedicated `qa` bar-keeper (black-box/E2E verification and regression coverage), no `support` persona (inbound bug/info triage and peer routing), no `marketing` researcher/facilitator (KPI-driven cross-cutting initiatives), no `design` persona (UX/UI flows and accessibility), and no top-level `executive` orchestrator to coordinate multi-role goals.
2. **Unused, over-ceremonial `product` agent:** The current `product` agent and its `scope`/`refine` funnel over-indexed on non-technical client-manager intake (forbidding codebase inspection and forbidding automatic handoffs), making it too heavy for day-to-day semi-technical product ownership and incompatible with an agentic loop.
3. **OpenCode V1 drift & cross-model interactivity variance:** Although OpenCode was upgraded to V2 (`anomalyco/tap/opencode-v2`), agent prompts and skills still instruct models to call V1 tools (`task` / `subagent_type`, `skill` with `name:`, `bash`), `opencode.json` still mixes V1 keys (`agent`, `provider`, `disabled_providers`, `autoupdate`), `subagent_depth` remains at the default `1`, and different model families (Anthropic, Gemini, and local 256K+ models like Qwen, DeepSeek, Gemma, Mistral) exhibit inconsistent interactivity paradigms (some over-asking mid-run, others skipping tool calls or charging past risky trade-offs).

This redesign establishes a cohesive, OpenCode V2-native **8-persona organization** (`executive` + 7 peer specialists) backed by **19 self-contained skills**, explicit V2 tool permissions, a uniform interactivity contract, and peer tag-in mechanics—so any specialist can serve as a direct entrypoint today while seamlessly composing into an autonomous agentic loop.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
1. **Complete 8-persona OpenCode V2 roster:**
   - Top-level orchestrator: `executive` (`mode: primary`).
   - 7 first-class specialists (`mode: all`, usable both directly and via `subagent`): `engineer` (default), `analyst` (renamed from `data`), `product` (reimplemented as semi-technical), `qa`, `support`, `marketing`, and `design`.
2. **Full OpenCode V2 compliance:**
   - Migrate `home/.config/opencode/opencode.json` to native V2 keys (`agents`, `providers`, `policies`, `update`, `experimental.subagent_depth: 3`).
   - Replace all V1 tool references across all agents and skills (`task` / `subagent_type` → `subagent` with `agent:`, `skill` `name:` → `id:`, `bash` → `shell`).
   - Use native V2 `permissions` arrays in agent frontmatter to mechanically enforce role boundaries and recursion guards.
3. **Adaptive autonomy & uniform cross-model interactivity:**
   - Straightforward, well-defined goals execute end-to-end without pausing for filler check-ins.
   - Ambiguous scoping, breaking backwards compatibility, sizeable cross-cutting trade-offs, and irreversible/external actions always pause for user decision (or return `NEEDS_HUMAN_DECISION` when running as a subagent).
4. **Lift `analyst` commit restriction:** Rename `data` → `analyst` and remove the arbitrary rule blocking git commits, while preserving read-only raw inputs and application-code boundaries.
5. **Methodical, modular skill library (19 self-contained skills):**
   - Retain and V2-update the 8 engineering skills and 3 analyst skills.
   - Replace Alaka'i-heavy `scope` + `refine` with a lean semi-technical `backlog-shaping` skill, and modernize `triage` (7-lane routing) and `handoff` (both human-liftable and subagent-ready).
   - Add 3 repeatable, evidence-gated discipline skills: `qa-verify`, `growth-research`, `ux-spec`.
   - Vendor 2 high-value meta-skills from `obra/superpowers` v7.0.2 adapted for OpenCode V2 as self-contained single `SKILL.md` files: `writing-skills` and `diagnosing-sessions`.
6. **Automated structural verification & synced documentation:**
   - Add a deterministic validation test suite covering `opencode.json`, all 8 agents, and all 19 skills.
   - Update `AGENTS.md`, `README.md`, and `docs/agents-and-skills.md`.

### Non-Goals
- **Hardcoding per-agent model tiers in config:** Subagents inherit the active session's model for portability across Anthropic, Gemini, and local providers.
- **Enabling MCP servers by default:** All MCP servers in `home/.config/opencode/opencode.json` remain `disabled: true`; agents must use MCPs when enabled and fall back cleanly to CLI/local tools (`gh`, `curl`, Playwright CLI, repo `docs/`) when disabled.
- **Modifying local LLM context defaults in `opencode.json` or `bin/run-model`:** Provider endpoints and model limits stay untouched (per `AGENTS.md`).
- **Git worktrees for parallel subagents:** Subagents continue sharing the working tree on the feature branch.
- **Multi-file skill directories (`references/`, `prompts/`, `templates/`):** All skills remain single self-contained `SKILL.md` files.

### Anti-Goals (Failure Modes to Actively Prevent)
- **Interactivity drift across models:** A model asking "Should I continue?" on routine steps OR silently breaking backwards compatibility / guessing through ambiguous scope.
- **Alaka'i-style ceremony bloat:** Forcing non-technical multi-document rituals onto a semi-technical `product` workflow or creating redundant barriers between shaping and engineering.
- **Runaway delegation loops:** `A → B → A` ping-pong or self-spawning subagents burning turns and context.
- **Lane bleeding on Gemini / local models:** Non-coding roles (`executive`, `marketing`, `support`, `product`, `design`) editing application source code directly instead of delegating to `engineer`.
- **Silent tool simulation:** Models narrating skill steps or subagent work in prose instead of literally invoking `skill` (`id:`) or `subagent` (`agent:`).

---

## 3. Constraints

- **Runtime:** OpenCode V2 (`anomalyco/tap/opencode-v2`). All config keys, frontmatter fields, and tool names must strictly conform to OpenCode V2 documentation (no mixed V1/V2 keys in individual objects or frontmatter).
- **Models:** Must operate reliably across Anthropic (up to 1M context), Gemini (requires explicit `CRITICAL` literal tool-execution directives), and local models (Qwen, DeepSeek, Gemma, Mistral; 256K+ context).
- **Zero external dependencies:** All agents and skills live locally in `home/.config/opencode/`.
- **Single-file skills invariant:** Each skill lives at `home/.config/opencode/skills/<id>/SKILL.md` with no relative `references/` dependencies.
- **SDO frontmatter hygiene:** Every skill `description` starts with `"Use when..."` and describes only triggering conditions/symptoms (never summarizes the workflow).
- **Bootstrap compatibility:** `bin/bootstrap` copies `home/` into `$HOME` without deleting removed files. Existing repo tests (`tests/test_run_model.sh`, `tests/test_opencode_wrapper.sh`, `tests/test_whisper_server.py`) must continue passing with zero regressions.

---

## 4. Approaches Considered

### Option 1 (Selected): Full 8-Persona Org-Chart + Methodical Modular Skills
Build `executive` plus all 7 `mode: all` specialists (`engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`), modernize `opencode.json` and existing skills to OpenCode V2, replace Alaka'i `scope`/`refine` with lean semi-technical `backlog-shaping`, add evidence-gated discipline skills (`qa-verify`, `growth-research`, `ux-spec`), and vendor `writing-skills` + `diagnosing-sessions` from `obra/superpowers` v7.0.2. Mechanically enforce read/edit boundaries and anti-recursion rules via V2 `permissions`.

- **Pros:** Cohesive routing tables, handoff contracts, and interactivity rules designed once across the full org; gives every new role the same repeatable, evidence-gated skill rigor that makes `analyst` effective; includes meta-skills to test and debug multi-model loops immediately.
- **Cons:** Largest single implementation pass (8 agents, 19 skills, V2 config, validation tests, 3 doc files).

### Option 2: Phased Rollout (Core Delivery Loop First, Growth/Design Second)
Build V2 migration + `executive` + `engineer`, `analyst`, `product`, `qa`, `support` first; defer `marketing`, `design`, `writing-skills`, and `diagnosing-sessions` to a second cycle after dogfooding.

- **Pros:** Smaller first PR; live multi-model feedback informs `marketing`/`design`.
- **Cons:** Requires rewriting `executive`, `triage`, and peer handoff contracts twice; delays the KPI-driven marketing/design loop.

### Option 3: Full 8-Persona Org-Chart, Prompt-Lean (Minimal New Skills)
Build all 8 personas and V2 migration, but embed `product`/`qa`/`support`/`marketing`/`design` workflows inside agent `.md` files with no new skills.

- **Pros:** Fewer files and fewer `skill` tool hops.
- **Cons:** Sacrifices modular, evidence-gated skill repeatability and cross-agent skill reuse (e.g., `engineer` loading `qa-verify` directly).

**Rationale for Option 1:** All 8 roles interlock around shared routing (`triage`), shared handoffs, shared interactivity gates, and shared recursion rules. Designing and shipping the complete topology in one pass avoids two rounds of cross-file churn while giving every discipline `analyst`-level repeatability and built-in loop diagnostics.

---

## 5. Architecture & Cross-Cutting Contracts

### 5.1 Org Topology & Entrypoints

```
                              ┌─────────────────────────┐
                              │       executive         │ (mode: primary)
                              │ Cross-functional / KPI  │
                              │ orchestrator & human    │
                              │ escalation gatekeeper   │
                              └────────────┬────────────┘
                                           │ subagent (flat sequencing preferred)
         ┌──────────┬──────────┬───────────┼───────────┬──────────┬──────────┐
         ▼          ▼          ▼           ▼           ▼          ▼          ▼
   ┌──────────┐┌──────────┐┌────────┐┌──────────┐┌─────────┐┌───────────┐┌────────┐
   │ product  ││ engineer ││   qa   ││ support  ││ analyst ││ marketing ││ design │
   │(mode:all)││(default) ││(mode:  ││(mode:all)││(mode:   ││(mode:all) ││(mode:  │
   │semi-tech ││Path A/B/C││ all)   ││bugs/info ││ all)    ││KPI/growth ││ all)   │
   │backlog & ││coder/rev ││E2E/cov ││triage &  ││ingest→  ││research & ││UX/UI & │
   │work-def  ││lifecycle ││Playwr. ││route     ││analyze→ ││facilitate ││a11y    │
   └────┬─────┘└────┬─────┘└───┬────┘└────┬─────┘│report   │└─────┬─────┘└───┬────┘
        └───────────┴──────────┴──────────┴──────┴─────────┴──────┴──────────┘
                     Direct user entrypoints AND peer tag-in via subagent
                     (DAG only, max depth = 3, zero upward/self recursion)
```

- **Default primary agent:** Remains `engineer` in `opencode.json` (matches daily habit while allowing seamless switching to `executive` or any specialist via `--agent`, `.opencode-config`, or TUI switcher).
- **Direct entrypoints:** Every specialist runs with `mode: all`. Starting directly in `engineer`, `product`, `qa`, `support`, `analyst`, `marketing`, or `design` gives full autonomous management of its own skills/subagents plus ability to tag in peer specialists.

### 5.2 OpenCode V2 Tooling & Dispatch Contract (All 8 Agents)

Every agent includes a `## Tool Usage Instructions (CRITICAL)` section tailored to OpenCode V2 (essential for Gemini and local model compliance):
- **Skills:** Literally invoke the `skill` tool with `id: "<skill-id>"` (never `name:`, never simulate skill steps inline).
- **Subagents:** Literally invoke the `subagent` tool with `agent: "<agent-id>"` (never `task`, never `subagent_type:`).
- **Shell & file tools:** Reference `shell` (not `bash`) and `edit`/`write` (not `apply_patch`).
- **Self-contained subagent prompt template:**
  ```text
  CRITICAL: You MUST immediately invoke the `skill` tool with `id: "<skill-id>"` before doing anything else. Do not simulate the skill.

  Delegation chain: <caller-chain> (do NOT delegate back to any agent in this chain)
  Execution context: subagent (non-interactive — if a mandatory human gate triggers, return Status: NEEDS_HUMAN_DECISION instead of asking the user directly)

  Once the skill is loaded, execute the following task:
  [Full task description — exact paths, inputs, constraints, acceptance criteria]

  Working directory: [absolute path]
  Context files to read first: [list, if any]
  Report back using the structured return format.
  ```
  (For peer specialist calls where the peer owns choosing its own skill, omit the forced single-skill line and pass the goal, constraints, artifacts, and delegation chain.)

### 5.3 Uniform Interactivity & Escalation Contract (All 8 Agents)

To normalize behavior across Anthropic, Gemini, and local models:

1. **Continuous Execution (DO NOT PAUSE):** When the goal is clear, bounded, backwards-compatible, and has no major cross-cutting trade-offs or irreversible external actions, execute end-to-end and present verified results at completion. Never pause for filler check-ins (*"Should I proceed?"*, *"Ready for step 2?"*).
2. **Mandatory Pause Triggers (ALWAYS STOP & ASK):**
   - **Ambiguous scope:** Goal admits materially different interpretations or missing critical requirements.
   - **Breaking backwards compatibility:** Any change breaking public APIs, CLI flags, config schemas, persisted files, or existing user workflows—*always ask rather than assuming*, even when the breaking change looks cleaner.
   - **Sizeable cross-cutting trade-offs:** Major architectural forks, multi-role priority shifts, new heavy dependencies, or significant UX compromises.
   - **Irreversible or external side effects:** `git push`, force-push, destructive deletion, external ticket transitions/comments or customer-facing replies when not explicitly authorized by the user.
3. **Subagent Escalation Rule:** Because child sessions run in the background without direct user dialogue, any specialist invoked as a subagent that hits a mandatory pause trigger **must stop immediately and return `Status: NEEDS_HUMAN_DECISION`** containing: (a) the exact trigger, (b) 2–3 concrete options with tradeoffs, (c) its recommendation, and (d) what work is already complete. The parent agent surfaces the decision to the user, then resumes the child via `sessionID` or dispatches the next step.

### 5.4 Peer Tag-In, Depth & Anti-Loop Rules

- **`opencode.json`:** `"experimental": { "subagent_depth": 3 }`.
  - Allows `executive` (0) → `marketing` (1) → `product` (2) → `explore` (3), or `product` (0) → `engineer` (1) → `general` coder/reviewer (2), or `executive` (0) → `product` (1) → `engineer` (2) → `general` (3).
- **Flat orchestration preference:** `executive` sequences multi-stage work flat at depth 1 (`executive` calls `product`, inspects output, then calls `engineer`, then calls `qa`) rather than letting peers chain deeply, preserving depth headroom and clear accountability.
- **Mechanical V2 `permissions` recursion guards:**
  - `executive` denies `subagent: executive`.
  - Every specialist denies `subagent: executive` and `subagent: <self>`.
- **DAG chain rule:** Every cross-agent `subagent` prompt passes `Delegation chain: <a → b>` and forbids invoking any agent already present in that chain.
- **Standardized Peer Return Contract:** Every specialist running as a subagent closes with:
  ```text
  Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_HUMAN_DECISION
  Summary: <1-3 sentences>
  Deliverables / Artifacts: <file paths, ticket IDs, or inline outputs>
  Verification Evidence: <exact commands/checks run and observed results>
  Open Decisions / Risks: <items requiring parent/user call, or "none">
  Suggested Next Peer: <agent ID + reason, or "none">
  ```

---

## 6. Component Specifications

### 6.1 `home/.config/opencode/opencode.json` (Native V2 Migration)

Migrate all V1 top-level keys to native V2 while preserving all provider endpoints, model limits, plugin options, and disabled MCP servers:

| V1 Field (Current) | V2 Field (Target) | Value |
|---|---|---|
| `"autoupdate": false` | `"update"` | `"disable"` |
| `"agent": { "build": { "disable": true }, "plan": { "disable": true } }` | `"agents"` | `{ "build": { "disabled": true }, "plan": { "disabled": true } }` |
| `"default_agent": "engineer"` | `"default_agent"` | `"engineer"` (unchanged) |
| `"disabled_providers": ["opencode", "openai", "vllm"]` | `"policies"` | Three `provider.use` `deny` statements for `opencode`, `openai`, `vllm` |
| `"provider": { "local-multi": ..., "local-text": ... }` | `"providers"` | Identical `local-multi` and `local-text` definitions (already using V2 `package`/`settings`/`capabilities`) |
| *(absent)* | `"experimental"` | `{ "subagent_depth": 3 }` |
| `"plugins": [...]` | `"plugins"` | Unchanged (`./plugins/model-curator` with existing options) |
| `"mcp": { "servers": { ... } }` | `"mcp"` | Unchanged (all 6 servers remain `disabled: true`) |

### 6.2 Agent Specifications (`home/.config/opencode/agents/`)

File deletions: remove `home/.config/opencode/agents/data.md`.

#### 1. `executive.md` (`mode: primary`)
- **Purpose:** Top-level orchestrator for multi-role, cross-functional, or KPI-driven initiatives. Accepts high-level goals from the user, classifies scope, sequences/parallelizes specialists (`product`, `engineer`, `qa`, `support`, `analyst`, `marketing`, `design`), mediates `NEEDS_HUMAN_DECISION` escalations, and delivers synthesized verified outcomes.
- **Permissions:**
  - `edit: * → deny` (never edits repo files directly; delegates all mutations to specialists)
  - `subagent: executive → deny`
- **Workflow:**
  1. Opportunistically read `AGENTS.md` and relevant repo docs (`read`/`glob`/`grep`).
  2. Classify goal: single-specialist (dispatch directly or suggest switching) vs. multi-specialist initiative (decompose into ordered/parallel specialist stages).
  3. Check Mandatory Pause Triggers up front (ambiguous scope, breaking compatibility, sizeable cross-cutting trade-off) before dispatching heavy work; otherwise execute continuously end-to-end.
  4. Dispatch specialists flat at depth 1 (passing artifacts and `Delegation chain: executive`), synthesize structured returns, run `qa` verification before declaring user-facing features complete when appropriate, and surface any `NEEDS_HUMAN_DECISION` immediately.
  5. Can invoke `triage` for noisy inbound requests, `verification-before-completion` before final status claims, and `diagnosing-sessions` when asked to audit why a previous loop went wrong.

#### 2. `engineer.md` (`mode: all`, default)
- **Changes from current:**
  - Change `mode: primary` → `mode: all`.
  - Add V2 `permissions`: deny `subagent: executive` and `subagent: engineer`.
  - Update all tool references: `task` / `subagent_type: "general"` → `subagent` with `agent: "general"`; `skill` `name:` → `id:`; `bash` → `shell`.
  - Replace redirect `"Redirect → data agent"` with `"Redirect / tag in → analyst agent"`, and add peer tag-in guidance (`qa` for E2E/Playwright/regression coverage, `product` for scope/priority calls, `design` for UX/UI specs).
  - Embed the Uniform Interactivity Contract (preserving Path A/B/C, Path C branch check, continuous execution, "rulings, not stalls", plus explicit breaking-backwards-compatibility pause rule and `NEEDS_HUMAN_DECISION` when invoked as a subagent).
  - Reference `writing-skills` when creating or modifying OpenCode skills.

#### 3. `analyst.md` (`mode: all` — replaces `data.md`)
- **Changes from `data.md`:**
  - Rename `data` → `analyst`, change `mode: primary` → `mode: all`.
  - Add V2 `permissions`: deny `subagent: executive` and `subagent: analyst`.
  - Update tool references (`task` → `subagent` with `agent: "general"`, `skill` `name:` → `id:`).
  - **Lift commit restriction:** Remove *"Do not commit changes"* and *"Do not create feature branches"* from Hard Constraints and What You Do NOT Do. Add clean commit discipline mirroring `engineer` Path A: may commit its own analysis scripts, reports, and data artifacts when verified and clean; never pushes without explicit request; never force-pushes `main`/`master`; still never mutates raw source inputs or application source code.
  - Add peer tag-in guidance (`engineer` when broken application code is spotted, `product`/`marketing` when metric definitions or KPI framing are ambiguous).
  - Embed Uniform Interactivity Contract (including `NEEDS_HUMAN_DECISION` when invoked as a subagent; if output format is unspecified in subagent mode, default to structured Markdown inline + artifact path unless parent specified a format).

#### 4. `product.md` (`mode: all` — full reimplementation)
- **Purpose:** Semi-technical product lead that owns the backlog, ticket hygiene, and work definition. Comfortable inspecting codebases (`read`, `glob`, `grep`, `git log`) for real system context so decisions and tickets reflect actual architecture rather than guesswork.
- **Permissions:**
  - `edit: * → deny`
  - `edit: docs/* → allow` (allows authoring specs/scopes/handoffs/backlog notes under `docs/`, mechanically blocks editing application code)
  - `subagent: executive → deny`
  - `subagent: product → deny`
- **Capabilities & Skills:**
  - Uses `triage` (classify/route inbound requests), `backlog-shaping` (review backlog, inspect codebase context, file/transition tickets via Jira/GitHub MCP or `gh` CLI or `docs/scopes/`, define acceptance criteria & edge cases, detect breaking changes), `handoff` (package liftable/subagent-ready briefs), and `verification-before-completion`.
  - Gracefully uses Jira/GitHub MCP tools when active; falls back to `gh` CLI or repo `docs/` artifacts when disabled.
  - **Peer tag-in:** Can directly tag in `engineer` (to implement/fix shaped work), `design` (for UX/UI flows), `analyst` (for data/metrics grounding), or `qa` (for acceptance/regression verification).
  - **Pause gates:** Always pauses (or returns `NEEDS_HUMAN_DECISION`) on ambiguous product scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, or external ticket creation/transitions not explicitly requested.

#### 5. `qa.md` (`mode: all` — new)
- **Purpose:** Deliberate quality & regression bar-keeper. Distinct from `engineer`'s white-box unit TDD and diff review: `qa` validates systems from the outside in (black-box/integration/E2E) using Playwright (MCP or CLI), `curl`, API/contract probes, CLI harnesses, and exploratory edge-case probing—and incrementally expands automated regression coverage as new features land.
- **Permissions:**
  - `edit` remains open (test files live in repo-specific paths such as `tests/`, `e2e/`, `*.spec.ts`, etc.); prompt Hard Constraint forbids modifying production application source code directly.
  - `subagent: executive → deny`
  - `subagent: qa → deny`
- **Capabilities & Skills:**
  - Primary skill: `qa-verify` (staged: Coverage Audit → Live Verification via Playwright/`curl`/CLI → Regression Test Expansion → Evidence Report).
  - Companion skills: `debugging` (root-cause evidence gathering for repros), `test-driven-development` (ensuring newly added regression tests actually fail against broken behavior / obey good-test principles), `verification-before-completion` (iron law on test/probe evidence).
  - **Peer tag-in:** Tags in `engineer` with minimal reproducible evidence + failing regression test when bugs are found; tags in `product` when observed behavior conflicts with ambiguous requirements; tags in `design` on visual/UX/accessibility regressions.

#### 6. `support.md` (`mode: all` — new)
- **Purpose:** Inbound support & operations triage lead. Handles bug reports, "how does X work?" / information requests, and operational diagnostics by reading code, docs, configs, and logs for factual, evidence-backed answers—never guessing.
- **Permissions:**
  - `edit: * → deny`
  - `edit: docs/support/* → allow` (read-only on application code; may write runbooks/triage notes under `docs/support/`)
  - `subagent: executive → deny`
  - `subagent: support → deny`
- **Capabilities & Skills:**
  - Uses `triage` (classify inbound issue: info question / verified bug / data inquiry / feature gap / needs-info), `debugging` (reproduce and gather boundary evidence for bug reports without applying code fixes), and `verification-before-completion` (every factual answer cites verified files/commands/docs).
  - **Peer tag-in:** Engages `product` (to ticket/prioritize verified bugs or feature gaps), `analyst` (for data lookups, log/CSV analysis, or metric reconciliation), `qa` (to reproduce browser/API behavior), or `engineer` (for urgent verified repros).
  - **Pause gates:** Never sends external customer-facing communications or mutates external ticket/production state without explicit approval.

#### 7. `marketing.md` (`mode: all` — new)
- **Purpose:** Cross-cutting, KPI-driven researcher and facilitator. Receives real-world outcome or KPI goals (from `executive` or invoked directly/interactively), grounds itself in architecture docs, `AGENTS.md`, `README.md`, and high-level read-only codebase inspection (solely for understanding—never proposing direct code changes), performs domain/market/positioning research, and facilitates `product`, `design`, and `analyst` toward measurable goals.
- **Permissions:**
  - `edit: * → deny`
  - `edit: docs/marketing/* → allow` (mechanically prevents any source code edits; permits writing briefs, research memos, positioning/launch docs under `docs/marketing/`)
  - `subagent: executive → deny`
  - `subagent: marketing → deny`
- **Capabilities & Skills:**
  - Primary skill: `growth-research` (staged: Product Grounding → Domain/Market Research → KPI Strategy & Hypotheses → Cross-Functional Facilitation Brief).
  - Companion skill: `verification-before-completion` (all claims grounded in repo docs, verified analytics, or cited web sources).
  - **Peer tag-in:** Coordinates `product` (roadmap/feature alignment), `design` (messaging, landing/onboarding UX, visual hierarchy), and `analyst` (funnel/KPI baselines and measurement). Never tags `engineer` directly with raw marketing ideas without shaping through `product` (or explicit user direction).

#### 8. `design.md` (`mode: all` — new)
- **Purpose:** UX/UI, interaction architecture, accessibility, and design-system lead. Turns product/marketing goals into concrete, buildable, verifiable design specifications covering user journeys, visual hierarchy, responsive/empty/loading/error states, and WCAG accessibility—giving `engineer` unambiguous UI contracts and `qa` concrete Playwright assertions.
- **Permissions:**
  - `edit: * → deny`
  - `edit: docs/design/* → allow` (writes design specs, wireframes, and UX audits under `docs/design/`; never edits production application code directly)
  - `subagent: executive → deny`
  - `subagent: design → deny`
- **Capabilities & Skills:**
  - Primary skill: `ux-spec` (staged: Context & Journey → Flows & Complete State Matrix → Accessibility & Design System Check → Implementable Design Spec).
  - Companion skill: `verification-before-completion` (can inspect rendered UI via Playwright/screenshots when available to verify implementation fidelity).
  - **Peer tag-in:** Collaborates with `product` (requirement trade-offs), `marketing` (brand/conversion goals), `engineer` (feasibility & component handoff), and `qa` (visual/a11y verification).

---

### 6.3 Skills Specifications (`home/.config/opencode/skills/`)

Every skill is a single self-contained `SKILL.md` with SDO-compliant frontmatter (`name` matching folder ID, `description` starting with `"Use when..."` with trigger conditions only).

#### Retired Skills (Delete)
- `home/.config/opencode/skills/scope/` (superseded by `backlog-shaping`)
- `home/.config/opencode/skills/refine/` (superseded by `backlog-shaping`)

#### Existing Skills Updated for OpenCode V2 (11)
1. `researcher/SKILL.md` — Audit for V2 tool references (`skill` `id:`, `subagent`); preserve full v7 workflow.
2. `planner/SKILL.md` — Audit for V2 tool references; preserve decisions-not-transcripts, independence analysis, Review Focus.
3. `coder/SKILL.md` — Update tool references (`skill` `id:`, `shell`, `subagent`); note `NEEDS_HUMAN_DECISION` escalation parity if breaking compatibility discovered.
4. `reviewer/SKILL.md` — Update tool references (`subagent`, `shell`); preserve dual-mode hard gate, Declined to Judge, read-only rule.
5. `finisher/SKILL.md` — Audit for V2 tool references; preserve fresh test verification, merge/PR menu, safe worktree cleanup.
6. `debugging/SKILL.md` — Audit for V2 tool references; note cross-agent reuse by `engineer`, `qa`, and `support` (in read-only/repro mode, `support` stops after root-cause evidence & hands off rather than editing app code).
7. `test-driven-development/SKILL.md` — Audit for V2 tool references; note reuse by `qa` for regression tests.
8. `verification-before-completion/SKILL.md` — Audit for V2 tool references; note cross-org applicability across all 8 agents.
9. `ingest/SKILL.md` — Update `task` → `subagent` (`agent: "general"`), `data` → `analyst`, remove V1 tool wording.
10. `analyze/SKILL.md` — Update `data` → `analyst` wording; preserve convergence & anomaly checks and app-code read-only rule.
11. `report/SKILL.md` — Update `data` → `analyst` wording; add subagent non-interactive format fallback (if parent didn't specify a format and agent is a subagent, deliver Markdown inline + saved artifact rather than stalling); preserve mandatory Artifacts & Scripts section and metric provenance gate.

#### Modernized Product & Routing Skills (3)
12. **`triage/SKILL.md`** (modified)
    - **Trigger:** `"Use when a raw, unsorted inbound request, bug report, or goal arrives and needs fast classification and routing before deeper work begins."`
    - **Destinations (9 buckets — 7 specialist lanes + 2 terminal):** `product` (backlog/feature shaping), `engineer` (well-specified build/fix), `qa` (coverage/E2E verification), `support` (info inquiry/incident triage), `analyst` (data ingest/analysis/reporting), `marketing` (KPI/growth/positioning research), `design` (UX/UI/a11y specification), `needs-info` (missing critical context), `not-actionable` (out of scope/duplicate/infeasible).
    - **Loop-aware:** Fast, single-pass, inline-only. Emits concrete routing decision + whether a specialist entrypoint should tag in the target peer via `subagent` or hand back to the human. Includes anti-rationalization table and multi-ask splitting rule.

13. **`backlog-shaping/SKILL.md`** (new — replaces `scope` + `refine`)
    - **Trigger:** `"Use when reviewing a backlog, filing or transitioning tickets, or shaping a feature or bug into a codebase-grounded, ticket-ready specification for engineering."`
    - **Staged Process:**
      1. **Ground in Codebase & Backlog Reality:** Inspect relevant code (`read`/`glob`/`grep`), docs (`AGENTS.md`, `docs/`), and existing tickets (Jira/GitHub MCP or `gh` CLI) before proposing scope. Never guess at architecture when the repo is right there.
      2. **Shape & Edge-Case Audit:** Define Problem/Goal, Authoritative In/Out Scope, System Constraints & Dependencies (grounded in observed files/APIs), Edge Cases & Failure Modes (spec-as-vision-document: empty states, errors, retries, timeouts, permissions), and explicit **Backwards Compatibility Check** (any breaking change triggers mandatory human gate!).
      3. **Ticket Sizing & Backlog Operations:** Decompose into single checkable deliverables with concrete observable acceptance criteria; file or transition tickets when authorized (MCP or `gh`), or persist to `docs/scopes/YYYY-MM-DD-<topic>.md`.
    - **Evidence Gates:** Zero TBDs in ready-to-build tickets; every referenced system constraint verified against actual code/docs; breaking-change check explicitly recorded (`none` or `breaking — user approval required`).

14. **`handoff/SKILL.md`** (modified)
    - **Trigger:** `"Use when shaped work or a backlog ticket is ready to be packaged into a self-contained brief for engineering or another specialist to execute."`
    - **Updates:** Dual delivery mode—still writes `docs/handoffs/YYYY-MM-DD-<topic>.md` and renders inline for humans, AND formats the brief so `product` (or `executive`) can pass it verbatim as the prompt payload into `subagent(agent: "engineer")` (or `design`/`qa`). Removes the old hard-gate forbidding automatic peer tag-in while keeping the pre-handoff verification checklist (no TBDs, confirmed interfaces, explicit acceptance criteria, zero conversational memory dependence, zero code prescriptions).

#### New Repeatable Discipline Skills (3)
15. **`qa-verify/SKILL.md`** (new)
    - **Trigger:** `"Use when verifying a feature, API, or UI end-to-end, auditing test coverage for regressions, or expanding Playwright, curl, or automated integration test suites."`
    - **Staged Process (modeled on `analyst`'s evidence-gated pipeline):**
      1. **Coverage & Risk Audit:** Map changed/target user flows, API endpoints, and critical regression paths; identify gaps in existing test suites.
      2. **Live Black-Box Probing:** Exercise the real system via Playwright (MCP or CLI), `curl`, or CLI commands—covering happy path, error/empty states, auth/boundary inputs, and regressions. Capture concrete evidence (HTTP status/bodies, Playwright console/network/screenshots, exit codes).
      3. **Regression Test Expansion:** Codify high-value probes into durable automated tests (Playwright/E2E/integration/contract tests) following `test-driven-development` good-test principles (real behavior, condition-based waiting, no flaky sleeps). Run full relevant test suite fresh.
      4. **QA Evidence Report:** Structured pass/fail matrix with exact commands, observed results, coverage delta, and reproducible bug packets (`Steps → Expected → Observed → Evidence`) ready to tag in `engineer` or `product`.
    - **Hard Gate:** Never declare a feature verified without live execution evidence run in the current turn; never patch production app code directly to make a QA check pass.

16. **`growth-research/SKILL.md`** (new)
    - **Trigger:** `"Use when given a KPI, growth, positioning, or real-world domain goal that requires product grounding, market research, and cross-functional facilitation across product, design, or analytics."`
    - **Staged Process:**
      1. **Product & Architecture Grounding (Read-Only):** Read `AGENTS.md`, `README.md`, architecture/product docs, and selectively scan codebase only to understand capabilities, constraints, and differentiators (zero code modification proposals).
      2. **Domain & Market Research:** Gather external evidence via `websearch`/`webfetch` (competitors, positioning, user pain points, benchmarks) and internal metrics via `analyst` when data exists.
      3. **KPI Hypotheses & Initiatives:** Formulate concrete, measurable hypotheses linking target KPI → target audience → proposed product/design/messaging changes → leading/lagging metrics and risks.
      4. **Cross-Functional Facilitation Brief:** Persist to `docs/marketing/YYYY-MM-DD-<topic>.md` and produce concrete, scoped asks for peer agents (`product` for feature/backlog shaping, `design` for UX/messaging/landing specs, `analyst` for baseline/tracking instrumentation).
    - **Hard Gate:** Every product claim cites observed repo docs/code; every external claim cites a retrieved source; every KPI target distinguishes baseline vs. assumption. Never invent numbers or prescribe code edits.

17. **`ux-spec/SKILL.md`** (new)
    - **Trigger:** `"Use when designing user interfaces, interaction flows, information architecture, accessibility requirements, or design-system patterns before engineering implementation."`
    - **Staged Process:**
      1. **Context & Existing UI Audit:** Inspect existing design docs, stylesheets/component tokens (read-only), and live UI (Playwright/screenshots if available) to stay consistent with existing patterns.
      2. **User Journey & Interaction Flows:** Map entry points, primary/secondary flows, copy/microcopy, and navigation transitions.
      3. **Complete State Matrix:** Explicitly specify default/populated, empty, loading, validation error, system/network error, permission-denied, and responsive/mobile states (spec-as-vision-document for UX).
      4. **Accessibility & Handoff Spec:** Define keyboard navigation, focus order, semantic roles/ARIA, color-contrast requirements, and observable Playwright-verifiable UI assertions. Persist to `docs/design/YYYY-MM-DD-<topic>.md` and render inline.
    - **Hard Gate:** Never ship a happy-path-only design spec; empty, loading, error, and keyboard/accessibility states are mandatory fields.

#### Vendored Meta-Skills from `obra/superpowers` v7.0.2 (2)
18. **`writing-skills/SKILL.md`** (new — self-contained OpenCode V2 adaptation)
    - **Trigger:** `"Use when creating new OpenCode skills, editing existing skills, or testing whether a skill reliably changes agent behavior across models."`
    - **Inlined Core Content (single-file invariant):**
      - Iron Law: *No skill without a failing baseline scenario first* (RED → GREEN → REFACTOR applied to process docs via `subagent` pressure tests).
      - **Match the Form to the Failure:** Table mapping failure classes to guidance forms (discipline skip → prohibition + rationalization table; wrong output shape → positive recipe; omitted element → required template slot; conditional behavior → observable predicate), plus no-nuance-clause rule.
      - **OpenCode V2 & Multi-Model Standards:** `home/.config/opencode/skills/<id>/SKILL.md` single-file rule, SDO trigger-only `description` starting with `"Use when..."`, literal `skill(id:)` / `subagent(agent:)` V2 tool names, micro-testing wording across models (Anthropic, Gemini, local).
      - Verification checklist before committing new/edited skills.

19. **`diagnosing-sessions/SKILL.md`** (new — self-contained OpenCode V2 adaptation of `diagnosing-superpowers`)
    - **Trigger:** `"Use when an agentic session or multi-agent loop went wrong — ignored plans, missed skill triggers, repeated work, interactivity stalls, permission errors, or runaway loops — and you want evidence-backed root cause analysis."`
    - **Inlined Core Content (single-file invariant):**
      - Core Principle: *Every finding cites concrete session evidence (session ID, turn/line reference, or command output). No citation, no finding.*
      - **Staged Workflow:**
        1. **Scoped Problem Intake:** Confirm session ID(s) (via `opencode session list --format json` or user input), expected vs. observed behavior, and target metric/symptom.
        2. **Safe Read-Only Transcript Inspection:** Inspect OpenCode session data/logs (`~/.local/share/opencode/log/opencode.log` and session exports) read-only with line-length/size bounds (`wc -lc` before reading; never blind-dump giant JSON lines). Never modify OpenCode DB or session state.
        3. **Multi-Dimension Analysis (inline or parallel `general` subagents for long sessions):** Analyze 6 dimensions: (a) skill firing & V2 tool usage, (b) interactivity/escalation gate adherence, (c) delegation chain & loop behavior, (d) plan/spec adherence, (e) repeated work & tool/permission stumbles, (f) duration/turn overhead.
        4. **Evidence Report:** Structured report with timeline, cited findings, root-cause classification (prompt/skill gap vs. permission config vs. model paradigm vs. environment), and concrete recommended fixes.

---

## 7. Error Handling, Verification & Testing Approach

### 7.1 Automated Structural Validation Suite
Add `tests/test_opencode_agents_skills.py` (standard library Python `unittest`, zero external dependencies — auto-discovered by `python3 -m unittest discover -s tests`!):

1. **`opencode.json` V2 contract checks:**
   - Parses cleanly as JSON.
   - Uses V2 keys (`agents`, `providers`, `policies`, `update`, `experimental`, `plugins`, `mcp`).
   - Contains zero deprecated V1 keys (`agent`, `provider`, `disabled_providers`, `autoupdate`, `disable`).
   - Asserts `default_agent == "engineer"`, `experimental.subagent_depth == 3`, built-in `build`/`plan` disabled, provider deny policies for `opencode`/`openai`/`vllm`, and `local-multi`/`local-text` preserved.
2. **Agent frontmatter & contract checks (all 8 files in `home/.config/opencode/agents/`):**
   - Exact expected roster present (`executive`, `engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`) and retired `data.md` absent.
   - Valid YAML frontmatter using V2 fields only (`description`, `mode`, optional `permissions` list of `{action, resource, effect}`); no V1 fields (`permission`, `tools`, `disable`, `temperature`, `maxSteps`, `prompt`).
   - `executive` has `mode: primary` and denies `edit: *` + `subagent: executive`.
   - All 7 specialists have `mode: all` and deny `subagent: executive` + `subagent: <self>`.
   - Read-only / docs-scoped edit guards verified on `product` (`docs/*`), `support` (`docs/support/*`), `marketing` (`docs/marketing/*`), `design` (`docs/design/*`).
   - Zero V1 tool-dispatch regressions (`subagent_type`, `task` tool dispatches, `name: "` inside skill-invocation templates).
   - Required sections present: `Tool Usage Instructions (CRITICAL)` and Interactivity / Escalation Contract (`NEEDS_HUMAN_DECISION`).
3. **Skill hygiene & cross-reference checks (all 19 directories in `home/.config/opencode/skills/`):**
   - Exact expected 19 skills present; retired `scope/` and `refine/` absent.
   - Single-file invariant: every skill directory contains `SKILL.md` and no dangling relative links (`references/`, `prompts/`, `templates/`).
   - Valid YAML frontmatter with `name` matching directory name and SDO `description` starting with `Use when`.
   - Zero V1 `subagent_type` or `task(` dispatch references.
   - Every `skills/<id>` reference in every agent file resolves to an existing skill directory.
   - `analyst.md` contains no commit prohibition.

### 7.2 Full Repo Verification
Run all existing + new test suites fresh:
- `python3 -m unittest discover -s tests -v`
- `bash tests/test_run_model.sh`
- `bash tests/test_opencode_wrapper.sh`

### 7.3 Documentation Sync
Update all three documentation surfaces in lockstep:
- `AGENTS.md` (updated project tree, 8 agents, 19 skills, V2 config notes, `analyst` rename, `subagent_depth: 3`)
- `README.md` (updated project tree, ASCII org diagram, agent roles table, 19-skill inventory, CLI examples, V2 config notes)
- `docs/agents-and-skills.md` (complete reference updated for all 8 agents, 19 skills, peer tag-in loop, interactivity contract, and OpenCode V2 mechanics)

### 7.4 Post-Bootstrap Cleanup Note (Operator Guidance)
Because `bin/bootstrap` copies `home/` into `$HOME` without deleting retired files, document in `README.md` / finisher summary the one-time cleanup command for existing machines:
```bash
rm -rf ~/.config/opencode/agents/data.md ~/.config/opencode/skills/scope ~/.config/opencode/skills/refine
```

---

## 8. Decisions vs. Left to the Builder

### Decided (Locked by User or Spec)
- **Option 1 selected:** Full 8-persona org (`executive` + 7 `mode: all` specialists) + 19 modular self-contained skills.
- **Names:** `executive` (top-level `mode: primary`), `analyst` (renamed from `data`), `product`, `engineer` (remains `default_agent`), `qa`, `support`, `marketing`, `design`.
- **Lift `analyst` commit restriction:** `analyst` may commit its own scripts, reports, and data artifacts.
- **OpenCode V2 standard:** Native V2 `opencode.json` keys, V2 frontmatter `permissions`, V2 tool names (`subagent`, `skill(id:)`, `shell`, `edit`).
- **Adaptive interactivity gates:** Straightforward goals execute E2E; ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, and irreversible/external actions always pause (or return `NEEDS_HUMAN_DECISION` in subagent mode).
- **Single-file skills & SDO descriptions:** Every skill is one self-contained `SKILL.md` with `"Use when..."` trigger-only description.

### Author's Calls (Settled in Spec — Reviewable by User)
- **`experimental.subagent_depth: 3`:** Chosen over `2` so both `executive → marketing → product` and `executive → product → engineer → general` fit cleanly, paired with mechanical V2 `permissions` blocking self/upward recursion and DAG delegation-chain tracking.
- **Docs-scoped `edit` permissions:** `product` allowed `docs/*`, `support` allowed `docs/support/*`, `marketing` allowed `docs/marketing/*`, `design` allowed `docs/design/*`, `executive` denied all `edit: *`, while `engineer`, `analyst`, and `qa` retain open `edit` (with `qa` and `analyst` keeping prompt hard constraints against modifying production app code).
- **Retiring `scope` + `refine` into `backlog-shaping`:** Collapses the two Alaka'i non-technical stages into one codebase-aware semi-technical skill while keeping `triage` and `handoff`.
- **Preserving `local-multi`/`local-text` model limits in `opencode.json`:** Left untouched per `AGENTS.md`; can be bumped separately if desired.
- **MCP graceful fallback:** All MCPs stay `disabled: true` in the repo template; agents use MCPs when enabled and fall back to CLI/local files otherwise.

### Left to the Builder (Planner & Coders)
- Exact prose wording, tables, examples, and rationalization entries inside each agent `.md` and `SKILL.md` file (subject to all contracts, sections, permissions, and gates pinned above).
- Exact Python test helper structure inside `tests/test_opencode_agents_skills.py` (stdlib-only YAML frontmatter parser without adding PyYAML as a dependency).
- Parallel task batching order in the implementation plan.
