# OpenCode V2 Agentic Organization, Personas & Skills Redesign — Implementation Plan

> **For agentic workers:** Use `skills/coder` to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Upgrade `home/.config/opencode/` to an OpenCode V2-native 8-persona organization (`executive` + 7 `mode: all` specialists) backed by 19 self-contained skills, V2 permissions and config, an automated structural validation suite, and synchronized documentation.

**Architecture:** Migrate `opencode.json` to native V2 keys (`agents`, `providers`, `policies`, `update`, `experimental.subagent_depth: 3`), standardize all agents and skills on OpenCode V2 tool names (`subagent`, `skill(id:)`, `shell`, `edit`) and a uniform interactivity/escalation contract (`NEEDS_HUMAN_DECISION`), replace Alaka'i-heavy `scope`/`refine` with semi-technical `backlog-shaping`, rename `data` → `analyst` (lifting its commit restriction), add `executive`, `qa`, `support`, `marketing`, and `design` with repeatable discipline skills (`qa-verify`, `growth-research`, `ux-spec`) plus vendored OpenCode V2 meta-skills (`writing-skills`, `diagnosing-sessions`).

**Tech Stack:** OpenCode V2 Markdown agents & skills (`YAML` frontmatter + Markdown), JSON (`opencode.json`), Python 3 stdlib `unittest` (zero external dependencies), Bash test harnesses.

**Spec:** `docs/specs/2026-11-29-opencode-agentic-org-design.md`

## Global Constraints

- **Runtime:** OpenCode V2 (`anomalyco/tap/opencode-v2`). Zero V1 tool names (`task` dispatch, `subagent_type`, `skill` `name:`, `bash` tool) and zero V1 config/frontmatter keys (`agent`, `provider`, `disabled_providers`, `autoupdate`, `disable`, `permission`, `tools`, `temperature`, `maxSteps`, `prompt`).
- **Zero external dependencies:** All agents, skills, and validation tests use only local files and Python 3 stdlib.
- **Single-file skills invariant:** Every skill lives at `home/.config/opencode/skills/<id>/SKILL.md` with no relative `references/`, `prompts/`, or `templates/` dependencies.
- **SDO frontmatter hygiene:** Every skill `SKILL.md` frontmatter has `name` matching its folder ID and `description` starting with `"Use when "` describing trigger conditions only (no workflow summaries).
- **No hardcoded agent `model:` fields:** Subagents inherit the active session model for portability across Anthropic, Gemini, and local providers.
- **MCP & local model defaults preserved:** All MCP servers in `opencode.json` remain `disabled: true`; `local-multi` and `local-text` endpoints and limits remain untouched; `default_agent` remains `"engineer"`.
- **Uniform Interactivity Contract (all 8 agents):** Straightforward bounded goals run E2E without filler check-ins; always pause (or return `Status: NEEDS_HUMAN_DECISION` in subagent mode) on: (1) ambiguous scope, (2) breaking backwards compatibility, (3) sizeable cross-cutting trade-offs, (4) irreversible/external side effects.
- **Exact 8 agents:** `executive` (`mode: primary`), `engineer` (`mode: all`, default), `analyst` (`mode: all`, replaces `data`), `product` (`mode: all`), `qa` (`mode: all`), `support` (`mode: all`), `marketing` (`mode: all`), `design` (`mode: all`).
- **Exact 19 skills:** `researcher`, `planner`, `coder`, `reviewer`, `finisher`, `debugging`, `test-driven-development`, `verification-before-completion`, `ingest`, `analyze`, `report`, `triage`, `backlog-shaping`, `handoff`, `qa-verify`, `growth-research`, `ux-spec`, `writing-skills`, `diagnosing-sessions`. Retired: `agents/data.md`, `skills/scope/`, `skills/refine/`.

## Review Focus

1. **V2 permission rule ordering (last match wins):** Putting `edit: docs/* allow` before `edit: * deny` silently denies docs edits on `product`, `support`, `marketing`, and `design` — pinned by ordering assertions in Task 9 (`test_agent_permissions_order_and_guardrails`).
2. **Mixed V1/V2 frontmatter fields:** Mixing any V1 key (`permission`, `tools`, `disable`, `temperature`, `maxSteps`, `prompt`, `name`) into a V2 agent frontmatter causes OpenCode V2 to silently ignore keys — pinned by Task 9 (`test_agent_frontmatter_v2_only`).
3. **Subagent self/upward recursion loops:** Missing `{action: subagent, resource: executive, effect: deny}` or `{action: subagent, resource: <self>, effect: deny}` on any specialist allows infinite loops — pinned by Task 9 (`test_agent_permissions_order_and_guardrails`).
4. **Dangling skill or relative file references:** Any `skills/<id>` reference pointing to retired `scope`/`refine` or missing `references/`/`prompts/`/`templates/` files breaks runtime loading — pinned by Task 9 (`test_skill_single_file_and_cross_references`).
5. **Analyst commit-rule regression & existing wrapper/CLI suites:** Leftover "Do not commit" prose in `analyst.md` or unintended changes to `opencode.json` providers/wrapper breaks existing workflows — pinned by Task 9 (`test_analyst_allows_commits`, `test_opencode_json_v2_contract`) and running `tests/test_opencode_wrapper.sh`, `tests/test_run_model.sh`, and `tests/test_whisper_server.py`.

---

## Tasks

### Task 1: Migrate `home/.config/opencode/opencode.json` to Native OpenCode V2

**Files:**
- Modify: `home/.config/opencode/opencode.json`

**Interfaces:**
- Consumes: Existing `home/.config/opencode/opencode.json` provider endpoints, model limits, `model-curator` plugin options, and disabled MCP server blocks.
- Produces: Native V2 `home/.config/opencode/opencode.json` with keys `$schema`, `update`, `agents`, `default_agent`, `policies`, `providers`, `experimental`, `plugins`, `mcp`.

- [ ] **Step 1: Verify current `opencode.json` parses cleanly and inspect its V1 keys**

Run: `python3 -c "import json; d=json.load(open('home/.config/opencode/opencode.json')); print(sorted(d.keys()))"`
Expected: `['$schema', 'agent', 'autoupdate', 'default_agent', 'disabled_providers', 'mcp', 'plugins', 'provider']`

- [ ] **Step 2: Rewrite `home/.config/opencode/opencode.json` with native V2 keys**

Exact key mappings to apply while keeping `local-multi`, `local-text`, `plugins`, and `mcp.servers` contents verbatim:
- `"autoupdate": false` → `"update": "disable"`
- `"agent": { "build": { "disable": true }, "plan": { "disable": true } }` → `"agents": { "build": { "disabled": true }, "plan": { "disabled": true } }`
- `"default_agent": "engineer"` (unchanged)
- `"disabled_providers": ["opencode", "openai", "vllm"]` → `"policies"`:
  ```json
  [
    { "action": "provider.use", "resource": "opencode", "effect": "deny" },
    { "action": "provider.use", "resource": "openai", "effect": "deny" },
    { "action": "provider.use", "resource": "vllm", "effect": "deny" }
  ]
  ```
- `"provider"` → `"providers"` (preserve both `local-multi` and `local-text` objects verbatim)
- Add `"experimental": { "subagent_depth": 3 }`

- [ ] **Step 3: Validate JSON syntax and V2 schema keys**

Run:
```bash
python3 -c "
import json
d = json.load(open('home/.config/opencode/opencode.json'))
assert d['update'] == 'disable'
assert d['default_agent'] == 'engineer'
assert d['agents'] == {'build': {'disabled': True}, 'plan': {'disabled': True}}
assert d['experimental'] == {'subagent_depth': 3}
assert [p['resource'] for p in d['policies']] == ['opencode', 'openai', 'vllm']
assert set(d['providers'].keys()) == {'local-multi', 'local-text'}
for v1 in ('agent', 'provider', 'disabled_providers', 'autoupdate'):
    assert v1 not in d, f'stale V1 key: {v1}'
print('OK')
"
```
Expected: `OK`

- [ ] **Step 4: Run existing repo test suites**

Run: `bash tests/test_run_model.sh && bash tests/test_opencode_wrapper.sh && python3 -m unittest discover -s tests`
Expected: All existing tests pass (0 failures).

- [ ] **Step 5: Commit**

```bash
git add home/.config/opencode/opencode.json
git commit -m "feat(opencode): migrate opencode.json to native V2 schema and set subagent_depth 3"
```

---

### Task 2: Upgrade Existing 11 Engineering & Analyst Skills to OpenCode V2

**Files:**
- Modify: `home/.config/opencode/skills/researcher/SKILL.md`
- Modify: `home/.config/opencode/skills/planner/SKILL.md`
- Modify: `home/.config/opencode/skills/coder/SKILL.md`
- Modify: `home/.config/opencode/skills/reviewer/SKILL.md`
- Modify: `home/.config/opencode/skills/finisher/SKILL.md`
- Modify: `home/.config/opencode/skills/debugging/SKILL.md`
- Modify: `home/.config/opencode/skills/test-driven-development/SKILL.md`
- Modify: `home/.config/opencode/skills/verification-before-completion/SKILL.md`
- Modify: `home/.config/opencode/skills/ingest/SKILL.md`
- Modify: `home/.config/opencode/skills/analyze/SKILL.md`
- Modify: `home/.config/opencode/skills/report/SKILL.md`

**Interfaces:**
- Consumes: Existing 11 `SKILL.md` files.
- Produces: 11 V2-compliant, SDO-clean `SKILL.md` files aligned with `analyst` naming, V2 tool names (`subagent`, `skill(id:)`, `shell`), cross-agent reuse, and `NEEDS_HUMAN_DECISION` escalation parity.

- [ ] **Step 1: Apply exact SDO frontmatter & V2 upgrades across all 11 skills**

Exact required edits per file (preserve all existing workflows, iron laws, gates, and rationalization tables):
1. `researcher/SKILL.md`:
   - Change `description:` to `"Use when requirements need clarifying, approaches need exploring, or a design needs approval before writing any implementation plan or code."`
   - Update any V1 `skill` invocation examples to `id: "planner"` (V2).
2. `planner/SKILL.md`:
   - Confirm `description:` starts with `"Use when "`.
   - Ensure parallel dispatch mentions `subagent` (`agent: "general"`) rather than `task` tool.
3. `coder/SKILL.md`:
   - Add `NEEDS_HUMAN_DECISION` alongside `BLOCKED` / `NEEDS_CONTEXT` for breaking backwards compatibility or major cross-cutting trade-offs discovered mid-task.
   - Reference `skill` tool with `id:` and `subagent` (not `task`).
4. `reviewer/SKILL.md`:
   - Change `description:` to `"Use when a coder task completes, or for a final cross-batch check, to verify spec compliance and code quality."`
   - Ensure review loop / subagent references use `subagent` (not `task`).
5. `finisher/SKILL.md`:
   - Remove stale `mode: required` line from YAML frontmatter (keep `name` and `description` only).
6. `debugging/SKILL.md`:
   - Under `## Related`, note reuse by `engineer`, `qa` (live bug repros), and `support` (read-only root-cause investigation & evidence packets without modifying production app code).
7. `test-driven-development/SKILL.md`:
   - Note applicability to `qa` when adding regression/E2E tests (prove test catches broken behavior / obeys good-test principles).
8. `verification-before-completion/SKILL.md`:
   - Note applicability across all agents (`executive`, `engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`).
9. `ingest/SKILL.md`:
   - Update any `task` tool reference to `subagent` (`agent: "general"`), and any `data` agent reference to `analyst` agent.
10. `analyze/SKILL.md`:
    - Change `description:` to `"Use when data has been ingested and normalized and you need aggregations, groupings, comparisons, trends, outliers, distributions, or joins — insight rather than just extraction."`
    - Update any `data` agent reference to `analyst` agent.
11. `report/SKILL.md`:
    - Update any `data` agent reference to `analyst` agent.
    - Under Step 1 (`Confirm the Output Format`), add explicit subagent fallback: when invoked non-interactively via `subagent` without a specified format, deliver structured Markdown inline + saved `.md` artifact rather than stalling for interactive input.

- [ ] **Step 2: Verify SDO descriptions, zero V1 tool strings, and zero stale `data agent` references**

Run:
```bash
python3 -c "
import pathlib, re
skills = ['researcher','planner','coder','reviewer','finisher','debugging','test-driven-development','verification-before-completion','ingest','analyze','report']
for s in skills:
    p = pathlib.Path(f'home/.config/opencode/skills/{s}/SKILL.md')
    t = p.read_text()
    m = re.search(r'^description:\s*\"?(Use when [^\n\"]+)', t, re.M)
    assert m, f'{s}: description must start with Use when'
    assert 'subagent_type' not in t, f'{s}: stale subagent_type'
    assert 'mode: required' not in t, f'{s}: stale mode: required'
    assert 'data agent' not in t.lower(), f'{s}: stale data agent'
print('OK', len(skills))
"
```
Expected: `OK 11`

- [ ] **Step 3: Run existing repo test suites**

Run: `bash tests/test_run_model.sh && bash tests/test_opencode_wrapper.sh && python3 -m unittest discover -s tests`
Expected: All existing tests pass (0 failures).

- [ ] **Step 4: Commit**

```bash
git add home/.config/opencode/skills/{researcher,planner,coder,reviewer,finisher,debugging,test-driven-development,verification-before-completion,ingest,analyze,report}/SKILL.md
git commit -m "refactor(skills): update existing engineering and analyst skills for OpenCode V2"
```

---

### Task 3: Modernize Product & Routing Skills (`triage`, `backlog-shaping`, `handoff`) and Retire `scope`/`refine`

**Files:**
- Modify: `home/.config/opencode/skills/triage/SKILL.md`
- Create: `home/.config/opencode/skills/backlog-shaping/SKILL.md`
- Modify: `home/.config/opencode/skills/handoff/SKILL.md`
- Delete: `home/.config/opencode/skills/scope/SKILL.md` (and remove empty `scope/` dir)
- Delete: `home/.config/opencode/skills/refine/SKILL.md` (and remove empty `refine/` dir)

**Interfaces:**
- Consumes: Spec Section 6.3 (`triage`, `backlog-shaping`, `handoff`).
- Produces: Three self-contained V2 skills (`triage`, `backlog-shaping`, `handoff`) replacing the Alaka'i 4-skill funnel (`scope` and `refine` deleted).

- [ ] **Step 1: Update `home/.config/opencode/skills/triage/SKILL.md`**

Exact contract:
- Frontmatter: `name: triage`, `description: "Use when a raw, unsorted inbound request, bug report, or goal arrives and needs fast classification and routing before deeper work begins."`
- Fast, single-pass, inline-only routing across **9 explicit buckets**:
  1. `product` (`backlog-shaping`) — ambiguous feature/backlog/prioritization work
  2. `engineer` — well-specified technical task, verified bug fix, or refactor
  3. `qa` — E2E/Playwright/curl verification, regression coverage expansion
  4. `support` — info question ("how does X work?"), inbound bug report needing repro/investigation
  5. `analyst` — raw file ingestion, quantitative analysis, reconciliation, reporting
  6. `marketing` — KPI/growth/positioning goal requiring market research & cross-functional facilitation
  7. `design` — UX/UI flows, visual/interaction spec, accessibility audit
  8. `needs-info` — missing critical context needed to classify (list targeted questions)
  9. `not-actionable` — out of scope, duplicate, or infeasible (one-line rationale)
- Loop-aware: clearly state whether the calling agent should tag in the target specialist via `subagent(agent: "<target>")` (with `Delegation chain`) or surface the pointer to the user.
- Preserve multi-ask splitting rule, Self-Check, Red Flags, and Common Rationalizations table.

- [ ] **Step 2: Create `home/.config/opencode/skills/backlog-shaping/SKILL.md` and remove `scope/` and `refine/`**

Exact contract for `backlog-shaping`:
- Frontmatter: `name: backlog-shaping`, `description: "Use when reviewing a backlog, filing or transitioning tickets, or shaping a feature or bug into a codebase-grounded, ticket-ready specification for engineering."`
- Announce: `"I'm using the backlog-shaping skill to ground and shape this work."`
- Three methodical, evidence-gated stages:
  1. **Ground in Codebase & Backlog Reality:** Read `AGENTS.md`, relevant source files (`read`/`glob`/`grep`), and existing tickets (Jira/GitHub MCP when enabled, or `gh` CLI / `docs/scopes/` fallback) before shaping. Never guess at system boundaries.
  2. **Shape, Edge Cases & Compatibility Audit:** Produce bounded brief covering Problem/Goal, Authoritative In/Out Scope, Observed System Constraints (citing real files/APIs), Edge Cases & Failure Modes (spec-as-vision-document), and mandatory **Backwards Compatibility Check** (`none` or `breaking — pause for user approval` / `NEEDS_HUMAN_DECISION`).
  3. **Ticket Sizing & Backlog Operations:** Size into single checkable deliverables with observable acceptance criteria; file or transition external tickets only when authorized (otherwise persist to `docs/scopes/YYYY-MM-DD-<topic>.md` and render inline).
- Hard gates: zero TBDs in ready-to-build work, every system constraint grounded in observed code/docs, mandatory pause on breaking backwards compatibility or ambiguous scope.
- Include Self-Calibration Pass, Red Flags, and Common Rationalizations table.
- Delete `home/.config/opencode/skills/scope/SKILL.md` and `home/.config/opencode/skills/refine/SKILL.md` (and their empty directories).

- [ ] **Step 3: Update `home/.config/opencode/skills/handoff/SKILL.md`**

Exact contract:
- Frontmatter: `name: handoff`, `description: "Use when shaped work or a backlog ticket is ready to be packaged into a self-contained brief for engineering or another specialist to execute."`
- Inputs: Shaped brief from `backlog-shaping` (`docs/scopes/...` or inline) or verified ticket.
- Dual delivery mode:
  1. **Human-liftable artifact:** Render inline + persist to `docs/handoffs/YYYY-MM-DD-<topic>.md`.
  2. **Subagent-ready payload:** Formatted so `product` or `executive` can pass the brief verbatim into `subagent(agent: "engineer")` (or `design`/`qa`) with `Delegation chain` attached.
- Remove old hard-gate forbidding automatic peer tag-in while keeping the full 6-item Pre-Handoff Verification Checklist (no TBDs, confirmed interfaces, explicit acceptance criteria, zero reliance on conversational memory, zero code/implementation prescriptions, strict scope traceability) and Backwards Compatibility Gate confirmation.

- [ ] **Step 4: Verify skill structure, SDO hygiene, and clean deletions**

Run:
```bash
python3 -c "
import pathlib, re
assert not pathlib.Path('home/.config/opencode/skills/scope').exists()
assert not pathlib.Path('home/.config/opencode/skills/refine').exists()
for s in ('triage', 'backlog-shaping', 'handoff'):
    p = pathlib.Path(f'home/.config/opencode/skills/{s}/SKILL.md')
    t = p.read_text()
    assert f'name: {s}' in t
    assert re.search(r'^description:\s*\"Use when ', t, re.M), s
    assert 'skills/scope' not in t and 'skills/refine' not in t, s
    assert 'subagent_type' not in t, s
print('OK')
"
```
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add -A home/.config/opencode/skills/triage home/.config/opencode/skills/backlog-shaping home/.config/opencode/skills/handoff home/.config/opencode/skills/scope home/.config/opencode/skills/refine
git commit -m "feat(skills): modernize triage and handoff, replace scope/refine with backlog-shaping"
```

---

### Task 4: Create New Repeatable Discipline Skills (`qa-verify`, `growth-research`, `ux-spec`)

**Files:**
- Create: `home/.config/opencode/skills/qa-verify/SKILL.md`
- Create: `home/.config/opencode/skills/growth-research/SKILL.md`
- Create: `home/.config/opencode/skills/ux-spec/SKILL.md`

**Interfaces:**
- Consumes: Spec Section 6.3 (`qa-verify`, `growth-research`, `ux-spec`).
- Produces: Three self-contained single-file skills with `analyst`-grade staged evidence gates, SDO frontmatter, report formats, and anti-rationalization tables.

- [ ] **Step 1: Create `home/.config/opencode/skills/qa-verify/SKILL.md`**

Exact contract:
- Frontmatter: `name: qa-verify`, `description: "Use when verifying a feature, API, or UI end-to-end, auditing test coverage for regressions, or expanding Playwright, curl, or automated integration test suites."`
- Announce: `"I'm using the qa-verify skill to verify behavior and expand regression coverage."`
- Four staged, evidence-gated phases:
  1. **Coverage & Risk Audit:** Map target user journeys, API contracts, CLI flows, and regression boundaries; inspect existing test suites for gaps.
  2. **Live Black-Box Probing:** Exercise the running system via Playwright (MCP when enabled or Playwright CLI), `curl`, or CLI commands across happy path, empty/error states, boundary inputs, and regressions; record concrete evidence (status codes, response shapes, console/network errors, screenshots/traces, exit codes).
  3. **Regression Test Expansion:** Codify high-value probes into durable automated E2E/integration/contract tests following `skills/test-driven-development` good-test principles (real behavior, condition-based waiting, no arbitrary `sleep()`). Run relevant + full suite fresh (`skills/verification-before-completion`).
  4. **QA Evidence Report:** Structured pass/fail matrix with exact commands, observed outputs, coverage delta, and reproducible bug packets (`Steps → Expected → Observed → Evidence`) ready for `subagent(agent: "engineer")` or `subagent(agent: "product")`.
- Hard gates: never declare verified without fresh execution evidence; never patch production application code directly to pass a QA check. Include Red Flags & Common Rationalizations table.

- [ ] **Step 2: Create `home/.config/opencode/skills/growth-research/SKILL.md`**

Exact contract:
- Frontmatter: `name: growth-research`, `description: "Use when given a KPI, growth, positioning, or real-world domain goal that requires product grounding, market research, and cross-functional facilitation across product, design, or analytics."`
- Announce: `"I'm using the growth-research skill to ground this KPI goal and build a cross-functional plan."`
- Four staged, evidence-gated phases:
  1. **Product & Architecture Grounding (Read-Only):** Read `AGENTS.md`, `README.md`, `docs/`, and selectively read codebase solely to understand real capabilities and limits (never propose direct code edits).
  2. **Domain & Market Research:** Gather external context via `websearch`/`webfetch` (competitors, category norms, positioning, user pain points) and engage `analyst` for baseline funnel/KPI metrics when data exists.
  3. **KPI Hypotheses & Strategy:** Map Target KPI → Baseline vs. Assumption → Audience & Positioning → Ranked Hypotheses → Leading/Lagging Metrics & Risks.
  4. **Cross-Functional Facilitation Brief:** Persist to `docs/marketing/YYYY-MM-DD-<topic>.md` and render inline, with crisp, scoped peer asks for `product` (feature/backlog shaping), `design` (messaging/landing/onboarding UX), and `analyst` (instrumentation/measurement).
- Hard gates: cite repo docs for every product capability claim, cite retrieved URLs for external claims, separate measured baselines from assumptions, never invent numbers or prescribe code edits. Include Red Flags & Common Rationalizations table.

- [ ] **Step 3: Create `home/.config/opencode/skills/ux-spec/SKILL.md`**

Exact contract:
- Frontmatter: `name: ux-spec`, `description: "Use when designing user interfaces, interaction flows, information architecture, accessibility requirements, or design-system patterns before engineering implementation."`
- Announce: `"I'm using the ux-spec skill to design the user flows, states, and accessibility spec."`
- Four staged, evidence-gated phases:
  1. **Context & Existing UI Audit:** Inspect existing design docs, stylesheets/tokens/components (read-only), and live rendered UI (Playwright/screenshots if available) to stay consistent with established patterns.
  2. **User Journeys & Interaction Flows:** Entry points, primary/secondary flows, hierarchy, copy/microcopy, and navigation transitions.
  3. **Complete State Matrix (Mandatory):** Explicit behavior for populated/default, empty, loading, validation error, system/network error, permission-denied, and responsive breakpoints.
  4. **Accessibility & Verifiable Handoff Spec:** Keyboard navigation, focus order, semantic roles/ARIA, contrast, and observable Playwright-verifiable UI assertions. Persist to `docs/design/YYYY-MM-DD-<topic>.md` and render inline.
- Hard gates: never ship a happy-path-only UX spec; empty, loading, error, and accessibility states are required slots; never directly edit production UI source code. Include Red Flags & Common Rationalizations table.

- [ ] **Step 4: Verify all 3 new skills**

Run:
```bash
python3 -c "
import pathlib, re
for s in ('qa-verify', 'growth-research', 'ux-spec'):
    p = pathlib.Path(f'home/.config/opencode/skills/{s}/SKILL.md')
    t = p.read_text()
    assert f'name: {s}' in t
    assert re.search(r'^description:\s*\"Use when ', t, re.M), s
    assert '<HARD-GATE>' in t, s
    assert 'subagent_type' not in t, s
    assert 'references/' not in t, s
print('OK')
"
```
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add home/.config/opencode/skills/qa-verify/SKILL.md home/.config/opencode/skills/growth-research/SKILL.md home/.config/opencode/skills/ux-spec/SKILL.md
git commit -m "feat(skills): add qa-verify, growth-research, and ux-spec discipline skills"
```

---

### Task 5: Create Vendored OpenCode V2 Meta-Skills (`writing-skills`, `diagnosing-sessions`)

**Files:**
- Create: `home/.config/opencode/skills/writing-skills/SKILL.md`
- Create: `home/.config/opencode/skills/diagnosing-sessions/SKILL.md`

**Interfaces:**
- Consumes: Spec Section 6.3 (`writing-skills`, `diagnosing-sessions`).
- Produces: Two self-contained single-file meta-skills adapted from `obra/superpowers` v7.0.2 for OpenCode V2 (zero external `references/`, `prompts/`, or `templates/` links).

- [ ] **Step 1: Create `home/.config/opencode/skills/writing-skills/SKILL.md`**

Exact contract:
- Frontmatter: `name: writing-skills`, `description: "Use when creating new OpenCode skills, editing existing skills, or testing whether a skill reliably changes agent behavior across models."`
- Announce: `"I'm using the writing-skills skill to design and verify this skill."`
- Self-contained single file covering:
  - Iron Law: *No skill without a failing baseline scenario first* (RED baseline via `subagent(agent: "general")` without skill → GREEN minimal skill → REFACTOR loopholes).
  - **Match the Form to the Failure** table (discipline skip → prohibition + rationalization table + red flags; wrong output shape → positive recipe; omitted element → required template slot; conditional behavior → observable predicate) + no-nuance-clause and no-exemption-clause rules.
  - **Micro-Testing Wording Across Models** (fresh-context samples, no-guidance control, variance check across Anthropic, Gemini, and local models).
  - **OpenCode V2 & Repo Standards:** single-file `home/.config/opencode/skills/<id>/SKILL.md`, SDO `description` starting with `"Use when "`, V2 tool names (`skill(id:)`, `subagent(agent:)`, `shell`, `edit`), zero relative `references/` files.
  - Mandatory Skill Creation Checklist, Red Flags, and Common Rationalizations table.

- [ ] **Step 2: Create `home/.config/opencode/skills/diagnosing-sessions/SKILL.md`**

Exact contract:
- Frontmatter: `name: diagnosing-sessions`, `description: "Use when an agentic session or multi-agent loop went wrong — ignored plans, missed skill triggers, repeated work, interactivity stalls, permission errors, or runaway loops — and you want evidence-backed root cause analysis."`
- Announce: `"I'm using the diagnosing-sessions skill to investigate this session with evidence."`
- Self-contained single file covering:
  - Core Principle: *Every finding cites concrete session evidence (session ID, log/transcript `path:line`, or command output). No citation, no finding.*
  - Four-step read-only workflow:
    1. **Scoped Problem Intake:** Pin down target session ID(s) (`opencode session list --format json`), expected vs. observed behavior, and observable symptom.
    2. **Safe Read-Only Discovery & Inspection:** Inspect `~/.local/share/opencode/log/opencode.log` and session exports/transcripts strictly read-only (never edit OpenCode's DB or session state); enforce context safety (`wc -lc` before reading, bounded slices, never `cat` unbounded single-line JSON dumps).
    3. **6-Dimension Analysis (inline or parallel `subagent(agent: "general")` for large sessions):** (a) Skill firing & V2 tool usage, (b) Interactivity & human-gate adherence, (c) Delegation chain & loop/depth behavior, (d) Plan/spec adherence, (e) Repeated work & tool/permission stumbles, (f) Turn/duration overhead.
    4. **Evidence Report:** Structured report (Executive Summary, Timeline, Cited Findings by Dimension, Root-Cause Classification: prompt/skill vs. permission config vs. model paradigm vs. environment, Concrete Recommended Fixes).
  - Hard Rules (read-only, context safety, no invented metrics, no unverified claims), Red Flags, and Common Rationalizations table.

- [ ] **Step 3: Verify both meta-skills**

Run:
```bash
python3 -c "
import pathlib, re
for s in ('writing-skills', 'diagnosing-sessions'):
    p = pathlib.Path(f'home/.config/opencode/skills/{s}/SKILL.md')
    t = p.read_text()
    assert f'name: {s}' in t
    assert re.search(r'^description:\s*\"Use when ', t, re.M), s
    assert 'subagent_type' not in t, s
    for bad in ('references/', 'prompts/', 'templates/'):
        assert bad not in t, f'{s} contains relative path {bad}'
print('OK')
"
```
Expected: `OK`

- [ ] **Step 4: Commit**

```bash
git add home/.config/opencode/skills/writing-skills/SKILL.md home/.config/opencode/skills/diagnosing-sessions/SKILL.md
git commit -m "feat(skills): add self-contained writing-skills and diagnosing-sessions meta-skills"
```

---

### Task 6: Create `executive.md`, Upgrade `engineer.md` & `analyst.md` (Retire `data.md`)

**Files:**
- Create: `home/.config/opencode/agents/executive.md`
- Modify: `home/.config/opencode/agents/engineer.md`
- Create: `home/.config/opencode/agents/analyst.md`
- Delete: `home/.config/opencode/agents/data.md`

**Interfaces:**
- Consumes: Spec Sections 5 & 6.2 (`executive`, `engineer`, `analyst`), existing `engineer.md` & `data.md`.
- Produces: Three V2-native agent files (`executive.md`, `engineer.md`, `analyst.md`) and removes retired `data.md`.

- [ ] **Step 1: Create `home/.config/opencode/agents/executive.md`**

Exact frontmatter:
```yaml
---
description: Top-level cross-functional orchestrator — decomposes multi-role and KPI goals across product, engineer, qa, support, analyst, marketing, and design while enforcing human escalation gates. No external dependencies.
mode: primary
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: subagent
    resource: executive
    effect: deny
---
```
Required body sections:
- `## Tool Usage Instructions (CRITICAL)` (V2: `skill` with `id:`, `subagent` with `agent:`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E on straightforward goals; mandatory pause triggers: ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, irreversible/external actions; handles child `Status: NEEDS_HUMAN_DECISION`).
- `## Specialist Roster & Delegation` (table of all 7 specialists + `explore`, flat depth-1 sequencing preference, `Delegation chain: executive` header, standardized return contract).
- `## Orchestration Workflow` (opportunistically read `AGENTS.md` → classify single-specialist vs multi-specialist → check pause triggers → dispatch flat stages → verify via `qa` when user-facing → synthesize verified outcome using `skills/verification-before-completion`; invoke `skills/triage` for noisy asks and `skills/diagnosing-sessions` when asked to audit failed runs).
- `## What You Do NOT Do` (never edit repo files directly, never recurse into `executive`, never claim completion without verified specialist evidence).

- [ ] **Step 2: Upgrade `home/.config/opencode/agents/engineer.md` to OpenCode V2**

Exact frontmatter:
```yaml
---
description: Adaptive software engineer — triages scope, then handles trivial changes directly, dispatches parallel coders for multi-file work, or runs the full researcher → planner → coder → reviewer → finisher lifecycle for larger features. No external dependencies.
mode: all
permissions:
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: engineer
    effect: deny
---
```
Exact body updates (preserve Pre-Work Checklist, Core Principles, Path A/B/C, Commit Discipline, AGENTS.md Bootstrap):
- Replace ALL V1 tool references: `task` / `subagent_type: "general"` → `subagent` with `agent: "general"`; `skill` `name:` → `id:`; `bash` → `shell`.
- Update Scope Triage redirect: `Data analysis / report generation` → `Redirect or tag in → analyst agent`.
- Add `## Interactivity & Escalation Contract` (explicit breaking-backwards-compatibility pause rule + `Status: NEEDS_HUMAN_DECISION` when invoked as a subagent, alongside continuous execution & "rulings, not stalls" for routine Path C work).
- Add `## Peer Tag-In & Delegation Chain` (tag in `qa` for black-box/Playwright/regression coverage, `product` for scope/priority calls, `design` for UX/UI specs, `analyst` for data pipelines; pass `Delegation chain` and never tag back into an agent already in the chain; standardized return contract when called as subagent).
- Reference `skills/writing-skills` when creating or editing OpenCode skills.

- [ ] **Step 3: Create `home/.config/opencode/agents/analyst.md` and delete `home/.config/opencode/agents/data.md`**

Exact frontmatter:
```yaml
---
description: Data pipeline analyst — runs raw data through ingest → analyze → report, dispatching parallel ingest workers when input volume justifies it, enforcing normalization evidence gates and distribution anomaly checks. No external dependencies.
mode: all
permissions:
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: analyst
    effect: deny
---
```
Exact body updates from `data.md`:
- Rename `Data Agent` → `Analyst Agent`.
- Update ALL V1 tool references (`task` / `subagent_type` → `subagent` with `agent: "general"`, `skill` `name:` → `id:`).
- **Lift commit restriction:** Remove *"Do not commit changes"* and *"Do not create feature branches"* completely. Add `## Commit Discipline`: may commit its own verified analysis scripts, reports, and data artifacts when clean and requested/appropriate; never pushes without explicit request; never force-pushes `main`/`master`; still never mutates raw inputs or application source code.
- Add `## Interactivity & Escalation Contract` (continuous E2E when inputs/format are clear; mandatory pause triggers; `Status: NEEDS_HUMAN_DECISION` and Markdown-inline default format when running as a subagent).
- Add `## Peer Tag-In & Delegation Chain` (can tag in `engineer` if broken app code is discovered, `product`/`marketing` for KPI/metric definitions; standardized return contract).
- Delete `home/.config/opencode/agents/data.md`.

- [ ] **Step 4: Verify frontmatter, permissions, V2 tool usage, and `data.md` deletion**

Run:
```bash
python3 -c "
import pathlib
assert not pathlib.Path('home/.config/opencode/agents/data.md').exists()
for name, mode in [('executive','primary'), ('engineer','all'), ('analyst','all')]:
    t = pathlib.Path(f'home/.config/opencode/agents/{name}.md').read_text()
    assert f'mode: {mode}' in t, name
    assert 'Tool Usage Instructions (CRITICAL)' in t, name
    assert 'NEEDS_HUMAN_DECISION' in t, name
    assert 'subagent_type' not in t, name
    assert 'name: \"<' not in t and 'name: \"ingest\"' not in t, name
analyst = pathlib.Path('home/.config/opencode/agents/analyst.md').read_text()
assert 'Do not commit' not in analyst
print('OK')
"
```
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add -A home/.config/opencode/agents/executive.md home/.config/opencode/agents/engineer.md home/.config/opencode/agents/analyst.md home/.config/opencode/agents/data.md
git commit -m "feat(agents): add executive, upgrade engineer to V2, rename data to analyst and allow commits"
```

---

### Task 7: Reimplement `product.md` and Create `qa.md` & `support.md`

**Files:**
- Modify: `home/.config/opencode/agents/product.md`
- Create: `home/.config/opencode/agents/qa.md`
- Create: `home/.config/opencode/agents/support.md`

**Interfaces:**
- Consumes: Spec Sections 5 & 6.2 (`product`, `qa`, `support`) and skills `triage`, `backlog-shaping`, `handoff`, `qa-verify`, `debugging`, `test-driven-development`, `verification-before-completion`.
- Produces: Three V2-native `mode: all` specialist agents with exact V2 `permissions`, Interactivity Contract, and Peer Tag-In protocols.

- [ ] **Step 1: Reimplement `home/.config/opencode/agents/product.md`**

Exact frontmatter (rule order matters: `edit: * deny` BEFORE `edit: docs/* allow`):
```yaml
---
description: Semi-technical product lead — inspects codebases for real context, reviews and manages backlogs/tickets, shapes work with edge-case rigor, and hands off or tags in engineering, design, analyst, or qa. No external dependencies.
mode: all
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: edit
    resource: "docs/*"
    effect: allow
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: product
    effect: deny
---
```
Required body sections:
- Semi-technical identity: comfortable reading codebases (`read`/`glob`/`grep`/`git log`), reviewing backlogs, filing/transitioning tickets (Jira/GitHub MCP when enabled, `gh` CLI or `docs/` fallback), defining work & providing guidance to `engineer`.
- Skills table: `skills/triage`, `skills/backlog-shaping`, `skills/handoff`, `skills/verification-before-completion`.
- `## Tool Usage Instructions (CRITICAL)` (V2 `skill(id:)`, `subagent(agent:)`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E on clear backlog/ticket tasks; mandatory pause on ambiguous scope, breaking backwards compatibility, sizeable trade-offs, unauthorized external ticket mutations; `NEEDS_HUMAN_DECISION` in subagent mode).
- `## Peer Tag-In & Delegation Chain` (can tag in `engineer`, `design`, `analyst`, `qa`, `explore`; standardized return contract).
- `## What You Do NOT Do` (no editing application source code, no unverified TBDs in ready-to-build handoffs, no silent breaking changes).

- [ ] **Step 2: Create `home/.config/opencode/agents/qa.md`**

Exact frontmatter:
```yaml
---
description: Quality assurance and regression lead — verifies features end-to-end via Playwright, curl, and API/CLI probes, expands automated regression coverage, and reports reproducible evidence-backed defects. No external dependencies.
mode: all
permissions:
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: qa
    effect: deny
---
```
Required body sections:
- Clear lane vs. `engineer`: black-box/integration/E2E verification and incremental regression coverage via Playwright (MCP or CLI), `curl`, API/contract probes, CLI harnesses — writes/expands automated tests & QA reports, never patches production app code directly.
- Skills table: `skills/qa-verify` (primary), `skills/debugging` (repro & boundary evidence), `skills/test-driven-development` (regression test rigor), `skills/verification-before-completion`.
- `## Tool Usage Instructions (CRITICAL)` (V2 `skill(id:)`, `subagent(agent:)`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E for test runs & coverage expansion; mandatory pause on ambiguous expected behavior, breaking contract changes, or destructive external test environments; `NEEDS_HUMAN_DECISION` in subagent mode).
- `## Peer Tag-In & Delegation Chain` (tags in `engineer` with minimal repro + failing test, `product` on ambiguous spec vs. observed behavior, `design` on visual/a11y regressions; standardized return contract).
- `## What You Do NOT Do` (never edit production app source directly to make a test pass, never claim verified without fresh command/Playwright/curl output, never write flaky sleep-based tests).

- [ ] **Step 3: Create `home/.config/opencode/agents/support.md`**

Exact frontmatter (rule order matters: `edit: * deny` BEFORE `edit: docs/support/* allow`):
```yaml
---
description: Inbound support and triage lead — answers technical/product inquiries from codebase and docs, reproduces bug reports with evidence, and routes or engages product, analyst, qa, or engineer. No external dependencies.
mode: all
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: edit
    resource: "docs/support/*"
    effect: allow
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: support
    effect: deny
---
```
Required body sections:
- Role: handles bug reports, "how does X work?" information requests, and operational diagnostics using codebase, docs, configs, and logs for factual answers (never guesses).
- Skills table: `skills/triage` (classify & route), `skills/debugging` (read-only reproduction & boundary evidence without modifying app code), `skills/verification-before-completion` (cite verified files/commands for every factual claim).
- `## Tool Usage Instructions (CRITICAL)` (V2 `skill(id:)`, `subagent(agent:)`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E for factual lookups & local repros; mandatory pause before customer-facing comms, external ticket updates not requested, or destructive diagnostics; `NEEDS_HUMAN_DECISION` in subagent mode).
- `## Peer Tag-In & Delegation Chain` (engages `product` for verified bugs/feature gaps to ticket, `analyst` for data lookups/reconciliation, `qa` for Playwright/API repros, `engineer` for urgent verified repros; standardized return contract).
- `## What You Do NOT Do` (never edit application code, never fabricate answers without inspecting code/docs, never send external responses without explicit approval).

- [ ] **Step 4: Verify frontmatter, rule order, and V2 compliance**

Run:
```bash
python3 -c "
import pathlib
for name in ('product', 'qa', 'support'):
    t = pathlib.Path(f'home/.config/opencode/agents/{name}.md').read_text()
    assert 'mode: all' in t, name
    assert 'Tool Usage Instructions (CRITICAL)' in t, name
    assert 'NEEDS_HUMAN_DECISION' in t, name
    assert 'subagent_type' not in t, name
    assert 'skills/scope' not in t and 'skills/refine' not in t, name
print('OK')
"
```
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add home/.config/opencode/agents/product.md home/.config/opencode/agents/qa.md home/.config/opencode/agents/support.md
git commit -m "feat(agents): reimplement semi-technical product and add qa and support agents"
```

---

### Task 8: Create `marketing.md` and `design.md`

**Files:**
- Create: `home/.config/opencode/agents/marketing.md`
- Create: `home/.config/opencode/agents/design.md`

**Interfaces:**
- Consumes: Spec Sections 5 & 6.2 (`marketing`, `design`) and skills `growth-research`, `ux-spec`, `verification-before-completion`.
- Produces: Two V2-native `mode: all` specialist agents with strict docs-only edit permissions and recursion guards.

- [ ] **Step 1: Create `home/.config/opencode/agents/marketing.md`**

Exact frontmatter (rule order matters: `edit: * deny` BEFORE `edit: docs/marketing/* allow`):
```yaml
---
description: KPI-driven marketing researcher and facilitator — grounds strategy in architecture docs and AGENTS.md, conducts domain research, and coordinates product, design, and analyst toward real-world goals. No external dependencies.
mode: all
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: edit
    resource: "docs/marketing/*"
    effect: allow
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: marketing
    effect: deny
---
```
Required body sections:
- Role: cross-cutting researcher & facilitator receiving KPI/real-world domain goals from `executive` or directly/interactively; consumes `AGENTS.md`, README, architecture docs, and read-only code solely for high-level understanding (never proposes direct code changes).
- Skills table: `skills/growth-research` (primary), `skills/verification-before-completion`.
- `## Tool Usage Instructions (CRITICAL)` (V2 `skill(id:)`, `subagent(agent:)`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E on clear research/brief goals; mandatory pause on ambiguous KPI/positioning scope, external publication/comms, or sizeable cross-functional priority shifts; `NEEDS_HUMAN_DECISION` in subagent mode).
- `## Peer Tag-In & Delegation Chain` (coordinates `product`, `design`, `analyst`, `explore`; does not tag `engineer` directly with raw marketing asks unless explicitly instructed by user/`executive`; standardized return contract).
- `## What You Do NOT Do` (never edit source code, never invent metrics or unverified product claims, never publish external comms without approval).

- [ ] **Step 2: Create `home/.config/opencode/agents/design.md`**

Exact frontmatter (rule order matters: `edit: * deny` BEFORE `edit: docs/design/* allow`):
```yaml
---
description: UX/UI and accessibility design lead — creates interaction flows, complete UI state matrices, and accessible design specs that align marketing, product, engineering, and qa. No external dependencies.
mode: all
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: edit
    resource: "docs/design/*"
    effect: allow
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: design
    effect: deny
---
```
Required body sections:
- Role: owns UX/UI architecture, user journeys, visual hierarchy, complete state matrices (empty/loading/error/responsive), WCAG accessibility, and design-system coherence.
- Skills table: `skills/ux-spec` (primary), `skills/verification-before-completion`.
- `## Tool Usage Instructions (CRITICAL)` (V2 `skill(id:)`, `subagent(agent:)`, `shell`).
- `## Interactivity & Escalation Contract` (continuous E2E on bounded UX specs; mandatory pause on ambiguous UX goals, breaking existing user workflows, or major IA trade-offs; `NEEDS_HUMAN_DECISION` in subagent mode).
- `## Peer Tag-In & Delegation Chain` (collaborates with `product`, `marketing`, `engineer`, `qa`, `explore`; standardized return contract).
- `## What You Do NOT Do` (never edit production application source code, never deliver happy-path-only specs omitting empty/loading/error/a11y states).

- [ ] **Step 3: Verify frontmatter, permissions, and V2 compliance**

Run:
```bash
python3 -c "
import pathlib
for name in ('marketing', 'design'):
    t = pathlib.Path(f'home/.config/opencode/agents/{name}.md').read_text()
    assert 'mode: all' in t, name
    assert f'docs/{name}/*' in t, name
    assert 'Tool Usage Instructions (CRITICAL)' in t, name
    assert 'NEEDS_HUMAN_DECISION' in t, name
    assert 'subagent_type' not in t, name
print('OK')
"
```
Expected: `OK`

- [ ] **Step 4: Commit**

```bash
git add home/.config/opencode/agents/marketing.md home/.config/opencode/agents/design.md
git commit -m "feat(agents): add marketing and design specialist agents"
```

---

### Task 9: Create Structural Validation Suite `tests/test_opencode_agents_skills.py`

**Files:**
- Create: `tests/test_opencode_agents_skills.py`

**Interfaces:**
- Consumes: `home/.config/opencode/opencode.json`, `home/.config/opencode/agents/*.md`, `home/.config/opencode/skills/*/SKILL.md`.
- Produces: Stdlib-only `unittest` test module discovered automatically by `python3 -m unittest discover -s tests`.

- [ ] **Step 1: Implement validator helpers and TDD self-tests + live repo contract tests in `tests/test_opencode_agents_skills.py`**

Implement stdlib-only helpers (no PyYAML dependency):
- `parse_frontmatter(text: str) -> dict` — parses YAML frontmatter scalars (`description`, `mode`, `name`, etc.) and `permissions:` list of `{action, resource, effect}` dicts; raises `ValueError` on missing/malformed frontmatter.
- `validate_opencode_config(data: dict) -> list[str]` — returns list of error strings checking V2 keys (`update == "disable"`, `default_agent == "engineer"`, `agents.build.disabled is True`, `agents.plan.disabled is True`, `experimental.subagent_depth == 3`, `policies` denying `opencode`/`openai`/`vllm`, `providers` containing `local-multi`/`local-text`, and zero V1 keys: `agent`, `provider`, `disabled_providers`, `autoupdate`, `disable`).
- `validate_agent_frontmatter(agent_id: str, fm: dict) -> list[str]` — checks V2-only keys (rejects `permission`, `tools`, `disable`, `temperature`, `maxSteps`, `prompt`, `name`), valid `mode` (`primary` for `executive`, `all` for the 7 specialists), required recursion guards (`subagent: executive → deny` on all 8; `subagent: <self> → deny` on all 7 specialists), and exact ordered `edit` rules (`edit: * → deny` MUST precede `edit: <docs-glob> → allow` for `product`=`docs/*`, `support`=`docs/support/*`, `marketing`=`docs/marketing/*`, `design`=`docs/design/*`; `edit: * → deny` with no allow for `executive`).

Include two test classes:
1. `TestValidatorCatchesBreaks(unittest.TestCase)` — verifies every validator rejects synthetic broken inputs (V1 config key, inverted `edit` rule order where `allow` precedes `deny`, V1 frontmatter key `permission:`, missing self-recursion guard).
2. `TestOpencodeRepositoryContracts(unittest.TestCase)`:
   - `test_opencode_json_v2_contract`: validates live `home/.config/opencode/opencode.json` has 0 errors.
   - `test_exact_agent_roster_and_no_retired_data`: asserts exact 8 agent files (`executive`, `engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`) and `data.md` absent.
   - `test_agent_frontmatter_v2_only` and `test_agent_permissions_order_and_guardrails`: runs `validate_agent_frontmatter` on all 8 agents.
   - `test_agents_v2_tool_and_interactivity_contracts`: verifies every agent has `Tool Usage Instructions (CRITICAL)`, `NEEDS_HUMAN_DECISION`, zero `subagent_type`, zero `name: "<skill`, zero `task` tool dispatch wording.
   - `test_analyst_allows_commits`: verifies `analyst.md` has no `"Do not commit"` prohibition.
   - `test_exact_skill_roster_and_sdo_hygiene`: asserts exact 19 skill directories (`scope` and `refine` absent), each has `SKILL.md`, `name` matches directory ID, `description` starts with `Use when `, zero `mode: required`, zero `subagent_type`.
   - `test_skill_single_file_and_cross_references`: asserts each skill dir contains only `SKILL.md` (single-file invariant), no dangling `references/`/`prompts/`/`templates/` paths inside `SKILL.md`, and every `skills/<id>` reference across all 8 agents resolves to an existing skill directory.

- [ ] **Step 2: Run the new test suite + all existing repo test suites**

Run: `python3 -m unittest discover -s tests -v && bash tests/test_run_model.sh && bash tests/test_opencode_wrapper.sh`
Expected: Every test in `test_opencode_agents_skills.py`, `test_whisper_server.py`, `test_run_model.sh`, and `test_opencode_wrapper.sh` passes with 0 failures.

- [ ] **Step 3: Commit**

```bash
git add tests/test_opencode_agents_skills.py
git commit -m "test(opencode): add OpenCode V2 structural contract tests for agents, skills, and config"
```

---

### Task 10: Synchronize Repository Documentation (`AGENTS.md`, `README.md`, `docs/agents-and-skills.md`)

**Files:**
- Modify: `AGENTS.md`
- Modify: `README.md`
- Modify: `docs/agents-and-skills.md`

**Interfaces:**
- Consumes: Final implemented 8 agents, 19 skills, V2 `opencode.json`, and `tests/test_opencode_agents_skills.py`.
- Produces: Accurate, consistent documentation across all three repo docs, including the post-bootstrap cleanup note for retired `agents/data.md`, `skills/scope/`, and `skills/refine/`.

- [ ] **Step 1: Update `AGENTS.md`**

Update:
- Opencode Agent Configuration section (list all 8 agents: `executive`, `engineer` [default], `analyst`, `product`, `qa`, `support`, `marketing`, `design`; update Gemini/multi-model V2 tool note from `task` → `subagent` and `skill(id:)`; list all 19 skills).
- Project Structure tree (8 agents, 19 skills, `tests/test_opencode_agents_skills.py`).
- Build/Test Commands note (`python3 -m unittest discover -s tests` covers Whisper server + OpenCode V2 structural contracts).
- Opencode Agent Architecture ASCII diagram (showing `executive` over the 7 `mode: all` specialists + `local-multi` / `local-text` providers).
- Disabled Providers & Built-in Agents section (V2 `policies`, `agents.*.disabled`, `experimental.subagent_depth: 3`).

- [ ] **Step 2: Update `README.md`**

Update:
- Project Structure tree (8 agents, 19 skills, `tests/test_opencode_agents_skills.py`).
- Opencode Agent Configuration section, Local Skills tables (all 19 skills grouped by domain), ASCII architecture diagram, Agent Roles table (all 8 agents with V2 `mode`), CLI usage examples (`executive`, `engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`), V2 configuration notes (`update: "disable"`, `experimental.subagent_depth: 3`, `policies`), and a short post-bootstrap cleanup note for removing retired `~/.config/opencode/agents/data.md`, `skills/scope`, and `skills/refine`.

- [ ] **Step 3: Update `docs/agents-and-skills.md`**

Rewrite reference cleanly to cover:
- All 8 agents (`executive`, `engineer`, `analyst`, `product`, `qa`, `support`, `marketing`, `design`) with V2 `mode`, `permissions`, interactivity/escalation contract, and peer tag-in targets.
- All 19 skills grouped by Engineering (8), Analyst (3), Product & Routing (3), QA/Marketing/Design Discipline (3), and Meta (2).
- "How Agents and Skills Fit Together" section explaining direct specialist entrypoints, `executive` flat orchestration, peer tag-in DAGs (`subagent_depth: 3`), and `NEEDS_HUMAN_DECISION` escalation.
- Zero stale `data` agent, `scope`/`refine` skill, or V1 `task`/`subagent_type` references.

- [ ] **Step 4: Verify no stale references remain in updated docs and re-run full test suite**

Run:
```bash
python3 -c "
import pathlib
for p in ('AGENTS.md', 'README.md', 'docs/agents-and-skills.md'):
    t = pathlib.Path(p).read_text()
    assert 'subagent_type' not in t, f'{p}: stale subagent_type'
    assert 'agents/data.md' not in t or 'rm -rf ~/.config/opencode/agents/data.md' in t, f'{p}: unexpected data.md ref'
print('OK')
" && python3 -m unittest discover -s tests -v && bash tests/test_run_model.sh && bash tests/test_opencode_wrapper.sh
```
Expected: `OK` and all test suites pass with 0 failures.

- [ ] **Step 5: Commit**

```bash
git add AGENTS.md README.md docs/agents-and-skills.md
git commit -m "docs: synchronize AGENTS.md, README.md, and agents-and-skills reference for OpenCode V2 org"
```

---

## Parallel Dispatch Analysis

### Batch 1 (independent — dispatch together in one turn):
- **Task 1** (`home/.config/opencode/opencode.json`)
- **Task 2** (11 existing engineering & analyst `SKILL.md` files — batched into ONE coder for same-shape mechanical V2 updates)
- **Task 3** (`triage`, `backlog-shaping`, `handoff`, delete `scope/` & `refine/`)
- **Task 4** (`qa-verify`, `growth-research`, `ux-spec`)
- **Task 5** (`writing-skills`, `diagnosing-sessions`)
  *Rationale:* Completely disjoint file paths; zero shared mutable files or cross-dependencies.

### Batch 2 (depends on Batch 1 skill IDs existing — dispatch together in one turn):
- **Task 6** (`executive.md`, `engineer.md`, `analyst.md`, delete `data.md`)
- **Task 7** (`product.md`, `qa.md`, `support.md`)
- **Task 8** (`marketing.md`, `design.md`)
  *Rationale:* All 3 tasks edit disjoint agent files under `home/.config/opencode/agents/` and reference finalized Batch 1 skill IDs.

### Batch 3 (depends on Batch 1 & Batch 2 — dispatch together in one turn):
- **Task 9** (`tests/test_opencode_agents_skills.py`)
- **Task 10** (`AGENTS.md`, `README.md`, `docs/agents-and-skills.md` — doc-worker)
  *Rationale:* Completely disjoint files (`tests/` vs docs); both inspect the finalized Batch 1 + Batch 2 files.

### Phase 4 (after all batches complete):
- Single cross-batch **Spec Compliance** review (`subagent(agent: "general")` with `skills/reviewer`, `mode=spec-compliance`), followed strictly after PASS by **Code Quality** review (`mode=code-quality`).
