# Agents & Skills Reference

Comprehensive reference for the OpenCode V2 agents and self-contained workflow
skills vendored in this repository under `home/.config/opencode/`. Everything
here is **local** — there are no external plugin dependencies. If any
third-party project disappears tomorrow, these agents and skills continue
working identically.

- **Agents** live in `home/.config/opencode/agents/` and are selected with
  `opencode --agent <name>`, `.opencode-config`, or the TUI switcher. The
  top-level `executive` agent runs with `mode: primary`; the 8 specialist agents
  run with `mode: all`, so every specialist works both as a direct user
  entrypoint and as a peer target via `subagent(agent: "<peer-id>")`.
- **Skills** live in `home/.config/opencode/skills/<id>/SKILL.md` (single-file
  invariant) and are loaded on demand via the OpenCode V2 `skill` tool
  (`id: "<skill-id>"`). Each skill is a focused, single-responsibility unit of
  work with SDO trigger-only frontmatter (`description` starting with
  `"Use when..."`), explicit hard gates, and a structured reporting format.
  Skills run either *inline* or inside a dispatched *subagent* via
  `subagent(agent: "general")` or `subagent(agent: "<peer-id>")`.

There are **9 agents** and **21 skills**, organized into a cohesive OpenCode V2
agentic organization:

| Agent | V2 Mode | Mechanical `permissions` | Peer Tag-In Targets | Skills |
|---|---|---|---|---|
| `executive` | `primary` | Deny `edit: *`; deny `subagent: executive` | `product`, `engineer`, `quality`, `security`, `support`, `analyst`, `marketing`, `design`, `explore` | `triage`, `verification-before-completion`, `diagnosing-sessions`, `working-document` *(delegates the update)* |
| `engineer` *(default)* | `all` | Open `edit`; deny `subagent: executive`, `engineer` | `quality`, `security`, `product`, `design`, `analyst`, `general` | `researcher`, `planner`, `coder`, `debugging`, `reviewer`, `finisher`, `test-driven-development`, `verification-before-completion`, `writing-skills`, `working-document` *(workspace repos only)* |
| `analyst` | `all` | Open `edit` *(read-only raw inputs & app code by hard constraint; `docs/analyst/` workspace)*; deny `subagent: executive`, `analyst` | `engineer`, `product`, `marketing`, `general` | `ingest`, `analyze`, `report`, `verification-before-completion`, `working-document` |
| `product` | `all` | Open `edit` *(behavioral scope: never app code/tests/CI/manifests/migrations/secrets; `docs/product/` workspace; local commits of own verified work)*; deny `subagent: executive`, `product` | `engineer`, `design`, `analyst`, `quality`, `security`, `explore` | `triage`, `backlog-shaping`, `handoff`, `verification-before-completion`, `working-document` |
| `quality` | `all` | Open `edit` *(tests/reports only; never production app code by hard constraint; `docs/quality/` workspace; local commits of own verified work)*; deny `subagent: executive`, `quality` | `engineer`, `product`, `design`, `security`, `explore` | `qa-verify`, `debugging`, `test-driven-development`, `verification-before-completion`, `working-document` |
| `security` | `all` | Open `edit` *(behavioral scope: reports only — never app code, `tests/`, CI, manifests/lockfiles, migrations, or `.env*`; `docs/security/` workspace; local commits of own verified reports)*; deny `subagent: executive`, `security` | `engineer`, `product`, `quality`, `explore` | `security-audit`, `debugging`, `verification-before-completion`, `working-document` |
| `support` | `all` | Open `edit` *(behavioral scope; `docs/support/` workspace; local commits of own verified work)*; deny `subagent: executive`, `support` | `product`, `analyst`, `quality`, `security`, `engineer`, `explore` | `triage`, `debugging`, `verification-before-completion`, `working-document` |
| `marketing` | `all` | Open `edit` *(behavioral scope; `docs/marketing/` workspace; local commits of own verified work)*; deny `subagent: executive`, `marketing` | `product`, `design`, `analyst`, `explore` | `growth-research`, `verification-before-completion`, `working-document` |
| `design` | `all` | Open `edit` *(behavioral scope; `docs/design/` workspace; local commits of own verified work)*; deny `subagent: executive`, `design` | `product`, `marketing`, `engineer`, `quality`, `explore` | `ux-spec`, `verification-before-completion`, `working-document` |

---

## Table of Contents

- [Agents](#agents)
  - [executive](#agent-executive)
  - [engineer](#agent-engineer)
  - [analyst](#agent-analyst)
  - [product](#agent-product)
  - [quality](#agent-quality)
  - [security](#agent-security)
  - [support](#agent-support)
  - [marketing](#agent-marketing)
  - [design](#agent-design)
- [Engineering Lifecycle Skills (8)](#engineering-lifecycle-skills)
  - [researcher](#skill-researcher)
  - [planner](#skill-planner)
  - [coder](#skill-coder)
  - [debugging](#skill-debugging)
  - [reviewer](#skill-reviewer)
  - [finisher](#skill-finisher)
  - [test-driven-development](#skill-test-driven-development)
  - [verification-before-completion](#skill-verification-before-completion)
- [Analyst Pipeline Skills (3)](#analyst-pipeline-skills)
  - [ingest](#skill-ingest)
  - [analyze](#skill-analyze)
  - [report](#skill-report)
- [Product & Routing Skills (3)](#product--routing-skills)
  - [triage](#skill-triage)
  - [backlog-shaping](#skill-backlog-shaping)
  - [handoff](#skill-handoff)
- [Discipline Skills — QA, Security, Marketing & Design (4)](#discipline-skills--qa-security-marketing--design)
  - [qa-verify](#skill-qa-verify)
  - [security-audit](#skill-security-audit)
  - [growth-research](#skill-growth-research)
  - [ux-spec](#skill-ux-spec)
- [Meta Skills (2)](#meta-skills)
  - [writing-skills](#skill-writing-skills)
  - [diagnosing-sessions](#skill-diagnosing-sessions)
- [Workspace Skills (1)](#workspace-skills)
  - [working-document](#skill-working-document)
- [How Agents and Skills Fit Together](#how-agents-and-skills-fit-together)

---

## Agents

Every agent embeds three shared OpenCode V2 contracts:

1. **Tool Usage Instructions (`CRITICAL`):** Literal V2 tool invocations —
   `skill(id: "<skill-id>")`, `subagent(agent: "<agent-id>")`, `shell`, `edit`,
   `write`, `read`, `glob`, `grep` — explicitly prohibiting inline simulation so
   Anthropic, Gemini, and local models behave consistently.
2. **Uniform Interactivity & Escalation Contract:** Execute end-to-end without
   filler check-ins when a goal is clear, bounded, and backwards-compatible;
   always pause on **ambiguous scope**, **breaking backwards compatibility**,
   **sizeable cross-cutting trade-offs**, or **irreversible/external side
   effects**. When running as a non-interactive subagent, return
   `Status: NEEDS_HUMAN_DECISION` with exact trigger, 2–3 options with
   tradeoffs, recommendation, and completed work.
3. **Mechanical V2 `permissions` & DAG Anti-Loop Rules:** Every specialist
   mechanically denies `subagent: executive` and `subagent: <self>`, passes
   `Delegation chain: <caller-chain>` in every cross-agent `subagent` prompt,
   never invokes any agent already in the chain, and closes subagent runs with
   the Standardized Peer Return Contract.

<a id="agent-executive"></a>
### `executive` — Top-Level Cross-Functional Orchestrator

**File:** `home/.config/opencode/agents/executive.md` · **Mode:** `primary` ·
**Permissions:** deny `edit: *`, deny `subagent: executive`

Top-level orchestrator for multi-role, cross-functional, or KPI-driven
initiatives. Accepts high-level goals from the user, grounds itself read-only
(`AGENTS.md`, `README.md`, `docs/`), classifies single-specialist vs.
multi-specialist work, sequences or parallelizes specialists flat at depth 1,
mediates `NEEDS_HUMAN_DECISION` escalations, and synthesizes verified outcomes.

- **Flat depth-1 preference:** Sequences multi-stage initiatives flat
  (`executive` → `product` → `design` → `engineer` → `quality` + `security` in
  parallel) rather than letting specialists nest deeply, preserving
  `subagent_depth` headroom and clear accountability. Parallelizes
  non-conflicting stages (e.g., `analyst` baseline metrics alongside `marketing`
  domain research, or `quality` alongside `security` — their write scopes do not
  overlap).
- **Skills:** `triage` (classify/split noisy inbound requests),
  `verification-before-completion` (verified specialist evidence before final
  summary), and `diagnosing-sessions` (forensic post-mortem when auditing a
  previous session or loop).
- **Interactivity & escalation:** Checks mandatory pause triggers up front
  before launching heavy work; immediately pauses dependent stages when any
  child returns `Status: NEEDS_HUMAN_DECISION`, surfaces the decision cleanly to
  the user, and resumes via `sessionID` or the next stage with the user's
  ruling.
- **Guardrails:** Mechanically prohibited from editing repository files
  (`edit: *` denied) or recursing into `executive`. Dispatches `quality` and
  `security` in parallel at depth 1 after `engineer` when shipping code,
  dependencies, configs, auth, or user-facing/exposed interfaces before
  declaring the initiative complete.

<a id="agent-engineer"></a>
### `engineer` — Adaptive Software Engineer *(default agent)*

**File:** `home/.config/opencode/agents/engineer.md` · **Mode:** `all` (default) ·
**Permissions:** open `edit`; deny `subagent: executive`, deny `subagent: engineer`

An adaptive software engineer whose guiding principle is **match ceremony to
scope**. Rather than forcing every change through the same heavyweight process,
it triages each request up front and picks exactly one of three paths, promoting
to a heavier path only if scope grows mid-task.

**Pre-work checklist (mandatory):** read `AGENTS.md` at the repo root; bootstrap
one if it is missing and the work is non-trivial (Path B/C); assess scope to
pick a path; and for Path C only, create a feature branch if currently on
`main`/`master`.

| Path | When | What happens | Output |
|---|---|---|---|
| **A — Direct** | Single file or same-subsystem trivial change (typo, small bugfix, config tweak) | Edits inline; invokes `debugging` first if bugfix; verifies fresh via `shell` | Working tree (may commit if clearly safe) |
| **B — Parallel Dispatch** | Multiple disconnected files/subsystems, clear requirements | Groups files by independence, dispatches parallel `coder` subagents (`subagent(agent: "general")`), verifies all changes inline | Working tree (no commit) |
| **C — Full Lifecycle** | Ambiguous, design-required, or large interdependent features | `researcher` → `planner` → parallel `coder` batches → *(optional trigger-based `security` [+ `quality`] check)* → `reviewer` ×2 → `finisher` (continuous execution; rulings, not stalls for minor conflicts) | Feature branch with commits/PR |

- **Skills:** `researcher`, `planner`, `coder`, `debugging`, `reviewer`,
  `finisher`, `test-driven-development`, `verification-before-completion`, and
  `writing-skills` (whenever creating or editing OpenCode skills).
- **Optional pre-review security check (Path C, trigger-based):** When changes
  touch security-sensitive surfaces (auth/permissions, dependencies/lockfiles,
  secrets/configs, external inputs, network/bind exposure, or on explicit
  request), `engineer` may dispatch `security` via `subagent(agent: "security")`
  (in parallel with `quality` when applicable; their write scopes do not
  overlap) after coder batches finish and **ahead of Phase 4 (`reviewer`)** so
  security findings are resolved before final review and `finisher`.
- **Interactivity & escalation:** Executes continuously without filler
  check-ins and uses *"rulings, not stalls"* (`Ruling: <what> — <why> — <cost>`)
  for minor Path C ambiguities, while always pausing (or returning
  `Status: NEEDS_HUMAN_DECISION` in subagent mode) on ambiguous scope, breaking
  backwards compatibility, sizeable cross-cutting trade-offs, or unauthorized
  external actions (`git push`, PR/ticket mutations).
- **Peer tag-in:** Tags in `quality` (Playwright/`curl`/E2E & regression coverage),
  `security` (black-box `security-audit` — secrets, dependency CVEs, auth/permission
  boundaries, exposure; can run in parallel with `quality` ahead of `reviewer`),
  `product` (scope/priority calls or backlog shaping), `design` (UX/UI flows &
  a11y specs), and redirects/tags in `analyst` for data analysis/reporting work.

<a id="agent-analyst"></a>
### `analyst` — Data Pipeline Analyst

**File:** `home/.config/opencode/agents/analyst.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(read-only raw inputs & app code by hard constraint)*;
deny `subagent: executive`, deny `subagent: analyst`

A senior data analyst and pipeline orchestrator running raw inputs through a
clean, evidence-gated three-stage pipeline: **ingest → analyze → report**.

| Stage | Skill | What it does |
|---|---|---|
| 1. Ingest | `ingest` | Extract raw files, clean each, converge into one normalized dataset in `.pipeline-cache/normalized/`, and pass normalization evidence gates (row counts, schema conformity, null rates) |
| 2. Analyze | `analyze` | Single-pass quantitative findings on the normalized dataset with convergence checks ($\sum \text{parts} == \text{whole}$) and distribution/outlier anomaly audits |
| 3. Report | `report` | Deliver verified findings in requested format(s) with metric provenance and mandatory Artifacts & Scripts section |
| Cross-cutting | `verification-before-completion` | Fresh empirical reconciliation before every stage transition, metric claim, or commit |

- **Parallelism (ingest stage only):** Escalation ladder — inline (1 file) →
  in-process pool (2–5 same-format) → shell fan-out (2–5 mixed formats) →
  subagent fan-out via `subagent(agent: "general")` (many/heavy files). Owns
  convergence before analysis begins.
- **Commit capability (cleanly scoped):** May commit its own verified analysis
  scripts, reports, and curated data artifacts once pipeline evidence gates and
  `verification-before-completion` pass — strictly scoped away from application
  source code, raw source inputs, and stray `.pipeline-cache/` scratch files.
  Never pushes without explicit request; never force-pushes `main`/`master`.
- **Interactivity & escalation:** Runs end-to-end when inputs, question, and
  format are clear; pauses (or returns `Status: NEEDS_HUMAN_DECISION` in
  subagent mode) on breaking schema/report-contract changes, ambiguous metric
  definitions, or major methodology trade-offs. In non-interactive subagent mode
  when no output format is specified, defaults cleanly to structured Markdown
  inline plus a saved `.md` artifact rather than stalling.
- **Peer tag-in:** Tags in `engineer` when broken application code or upstream
  instrumentation defects are uncovered, `product` when product metric
  definitions are ambiguous, and `marketing` for KPI framing alignment.

<a id="agent-product"></a>
### `product` — Semi-Technical Product Lead

**File:** `home/.config/opencode/agents/product.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(behavioral write scope — see below)*; deny
`subagent: executive`, deny `subagent: product`

A **semi-technical product lead** owning backlog hygiene, ticket management, and
work definition. Reads actual codebases (`read`, `glob`, `grep`, read-only
`git log`) so specs, edge cases, and acceptance criteria reflect real system
architecture rather than guesswork.

| Stage | Skill | What it does |
|---|---|---|
| 0. Triage | `triage` | Fast single-pass classification across 10 buckets (8 specialist lanes + `needs-info` + `not-actionable`) |
| 1. Shape & Backlog | `backlog-shaping` | Inspect codebase & backlog, harden edge cases & failure modes, run Backwards Compatibility Check, size single checkable deliverables, and manage tickets |
| 2. Package & Handoff | `handoff` | Pass 7-item hard gate and produce both a human-liftable `docs/handoffs/` brief and a verbatim `subagent`-ready payload |
| Cross-cutting | `verification-before-completion` | Verify every cited file, interface, backlog check, and pre-handoff gate fresh |

- **MCP graceful fallback:** Uses Jira and GitHub MCP tools when enabled; falls
  back seamlessly to `gh` CLI via `shell` or local `docs/scopes/` and
  `docs/handoffs/` markdown artifacts when disabled.
- **Interactivity & escalation:** Executes end-to-end for clear, bounded,
  backwards-compatible shaping; always pauses (or returns
  `Status: NEEDS_HUMAN_DECISION` in subagent mode) on ambiguous product scope,
  breaking backwards compatibility, sizeable cross-cutting trade-offs, or
  unauthorized external Jira/GitHub ticket mutations.
- **Peer tag-in:** Directly tags in `engineer` (with verbatim `handoff`
  payload), `design` (`ux-spec`), `analyst` (baseline metrics/data grounding),
  `quality` (acceptance/regression verification), `security` (`security-audit`
  for secrets/CVE risk assessment or auth/permission boundary verification), or
  `explore`.

<a id="agent-quality"></a>
### `quality` — Quality Assurance & Regression Bar-Keeper

**File:** `home/.config/opencode/agents/quality.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(tests, fixtures, QA reports only; never edits
production app code by hard constraint)*; deny `subagent: executive`, deny
`subagent: quality`

Deliberate functional quality and regression bar-keeper validating systems
**from the outside in**. Distinct from `engineer`'s white-box unit TDD and diff
review — and from `security`'s secrets, CVE, and auth/permission boundary
auditing — `quality` exercises live running behavior via Playwright (MCP or
CLI), `curl`, API contract probes, and CLI harnesses, and incrementally expands
automated regression coverage.

- **Skills:** `qa-verify` (primary 4-stage pipeline), `debugging` (deterministic
  repro & boundary isolation without editing app code),
  `test-driven-development` (good-test principles, condition-based waiting,
  proving bug tests fail RED), and `verification-before-completion`.
- **Hard constraints:** Never patches production application source code to make
  a check pass; never claims verified without fresh Playwright, `curl`, CLI, or
  test-runner output in the current turn; never writes flaky `sleep()` waits.
  Auth/permission boundary probing, secrets scanning, and CVE audits belong to
  `security` (`security-audit`), allowing `quality` and `security` to run in
  parallel with zero file-conflict overlap.
- **Interactivity & escalation:** Runs the full `qa-verify` pipeline
  continuously for clear local flows; pauses (or returns
  `Status: NEEDS_HUMAN_DECISION` in subagent mode) when expected behavior is
  ambiguous, live probing uncovers a breaking contract change, heavy new test
  frameworks are needed, or external/production targets would be mutated.
- **Peer tag-in:** Tags in `engineer` with minimal reproducible bug packets
  (`Steps → Expected → Observed → Evidence`) plus confirmed-RED regression
  tests; tags in `product` on ambiguous/conflicting requirements; tags in
  `design` on visual, responsive, state, or WCAG accessibility regressions; tags
  in `security` when live probing uncovers auth/permission boundary anomalies,
  exposed sensitive headers/data, or suspected security vulnerabilities.

<a id="agent-security"></a>
### `security` — Black-Box Security & Vulnerability Audit Lead

**File:** `home/.config/opencode/agents/security.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(behavioral write scope: reports only — never
edits production app code or application test suites `tests/`, `e2e/`)*; deny
`subagent: executive`, deny `subagent: security`

Black-box security and vulnerability audit lead validating repositories,
changes, and running local services **from an attacker's and defender's
outside-in perspective**. Distinct from `engineer`/`reviewer` (white-box code
implementation and review) and `quality` (outside-in functional, UI, API, and
regression testing), `security` scans for leaked secrets (`gitleaks`) and
dependency CVEs (`osv-scanner`), probes live local auth/permission, HTTP
hardening, untrusted-input, and exposure boundaries, and delivers redacted,
reproducible findings packets. Designed to run standalone, **in parallel with
`quality`** (zero file conflicts), and ahead of `reviewer` on security-sensitive
changes.

- **Skills:** `security-audit` (primary 4-stage pipeline), `debugging`
  (read-only PoC reproduction & boundary isolation without editing code/tests),
  `verification-before-completion` (fresh scanner, `curl`, or CLI output in the
  current turn before any clean or finding claim), and `working-document`.
- **Hard constraints:** Never edits production application code, application
  test suites (`tests/`, `e2e/`), build/CI/infra config, dependency
  manifests/lockfiles, migrations, or `.env*`/secret files; never echoes raw
  secret values or partial secret suffixes (always redacts to location, rule/type,
  standard prefix class, and length); never claims clean or speculates CVEs from
  memory when a scanner is missing or offline (reports honest `PASS` / `FAIL` /
  `PARTIAL` / `BLOCKED` / `N/A` coverage with graceful fallback); never silently
  installs scanners; never runs destructive payloads, DoS floods, or
  unauthorized probes against external, staging, or production systems.
- **Persistence:** Keeps routine pre-review checks inline; persists formal audit
  reports and redacted findings packets under
  `docs/security/YYYY-MM-DD-<topic>.md` when requested or when findings include
  `critical`/`high` or multi-surface issues. May commit its own verified,
  redacted reports locally per *Commit Discipline*.
- **Interactivity & escalation:** Executes read-only local scans and
  non-destructive local probes continuously; pauses (or returns
  `Status: NEEDS_HUMAN_DECISION` in subagent mode) on ambiguous scope/targets,
  breaking backwards compatibility in remediation, cross-cutting
  risk-acceptance trade-offs, active credential revocation/rotation, probing
  external/staging/production environments, unauthorized external ticket
  mutations, or `git push`.
- **Peer tag-in:** Tags in `engineer` (confirmed critical/high or clear
  vulnerabilities, leaked secrets, auth/permission bypasses, or unsafe defaults
  with a redacted Security Findings Packet), `product` (medium/low
  prioritization, breaking dependency upgrades, `backlog-shaping`, or
  risk-acceptance calls), `quality` (functional regression gaps uncovered
  alongside probing), or `explore`.

<a id="agent-support"></a>
### `support` — Inbound Support & Operations Triage Lead

**File:** `home/.config/opencode/agents/support.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(behavioral write scope)*; deny
`subagent: executive`, deny `subagent: support`

Inbound support and operational diagnostics specialist. Handles bug reports,
*"how does X work?"* technical/product inquiries, and operational diagnostics by
inspecting actual code, docs, configs, and logs for cited, factual answers —
never guessing.

- **Skills:** `triage` (classify & split multi-part inbound requests across 10
  buckets / 8 specialist lanes), `debugging` (read-only reproduction & boundary
  evidence packets without editing application code), and
  `verification-before-completion` (every factual claim cites freshly inspected
  files, symbols, configs, or command outputs).
- **Persistence:** Keeps one-off answers and triage inline; persists reusable
  runbooks, troubleshooting guides, or incident timelines under
  `docs/support/YYYY-MM-DD-<topic>.md` when valuable or requested.
- **Interactivity & escalation:** Executes read-only lookups and safe local
  repros continuously; pauses (or returns `Status: NEEDS_HUMAN_DECISION` in
  subagent mode) on missing critical reproduction context (`needs-info`),
  breaking operational workarounds, cross-cutting mitigations, or any external
  side effect (customer-facing replies, external ticket mutations, or live
  production diagnostics).
- **Peer tag-in:** Engages `product` (ticket/prioritize verified bugs or feature
  gaps), `analyst` (log/CSV/metric reconciliation), `quality` (browser/API E2E
  reproduction), `security` (suspected credential leaks, dependency CVEs,
  auth/permission bypasses, or security incidents requiring `security-audit`),
  `engineer` (urgent verified reproducible defects with boundary evidence), or
  `explore`.

<a id="agent-marketing"></a>
### `marketing` — KPI-Driven Marketing Researcher & Facilitator

**File:** `home/.config/opencode/agents/marketing.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(behavioral write scope)*; deny
`subagent: executive`, deny `subagent: marketing`

Cross-cutting, KPI-driven researcher and facilitator. Receives real-world
outcome, positioning, or KPI goals, grounds itself read-only in `AGENTS.md`,
`README.md`, architecture docs, and selective codebase inspection (strictly for
understanding — never proposing code edits), performs domain/market research,
and facilitates `product`, `design`, and `analyst` toward measurable outcomes.

- **Skills:** `growth-research` (primary 4-stage pipeline) and
  `verification-before-completion` (citations to repo paths for product claims,
  retrieved URLs for external claims, and explicit `Measured` vs. `Assumption`
  labels on every baseline).
- **Lane boundary:** Never edits source code, never proposes direct code
  patches, and does **not** bypass `product` to tag `engineer` directly with raw
  marketing ideas unless explicitly directed by the user or `executive`.
- **Interactivity & escalation:** Executes internal grounding, web/market
  research, `analyst` baseline coordination, and `docs/marketing/` brief
  authoring continuously; pauses (or returns `Status: NEEDS_HUMAN_DECISION` in
  subagent mode) on ambiguous KPI/audience goals, breaking customer-facing
  commitments/positioning, major cross-role priority shifts, or unauthorized
  external publication/campaigns.
- **Peer tag-in:** Coordinates `product` (`backlog-shaping`), `design`
  (`ux-spec`), `analyst` (funnel/KPI baselines & instrumentation), and
  `explore`.

<a id="agent-design"></a>
### `design` — UX/UI & Accessibility Design Lead

**File:** `home/.config/opencode/agents/design.md` · **Mode:** `all` ·
**Permissions:** open `edit` *(behavioral write scope)*; deny
`subagent: executive`, deny `subagent: design`

UX/UI, interaction architecture, accessibility, and design-system lead. Turns
product and marketing goals into buildable, verifiable specifications giving
`engineer` unambiguous build contracts and `quality` concrete Playwright assertions.

- **Skills:** `ux-spec` (primary 4-stage pipeline) and
  `verification-before-completion` (verifying observed token/component citations,
  all 7 mandatory UI states, WCAG 2.1 AA requirements, Playwright assertions,
  and live rendered UI inspection via Playwright/screenshots when available).
- **Guardrails:** Behaviorally restricted from application code (never edits
  production UI components, stylesheets, or shipped design tokens); never ships happy-path-only specs or
  placeholder copy (`Lorem ipsum`, `TBD`).
- **Interactivity & escalation:** Executes end-to-end when UX goals and tokens
  are clear; pauses (or returns `Status: NEEDS_HUMAN_DECISION` in subagent mode)
  on ambiguous UX goals/personas, breaking existing user workflows or mental
  models, major information-architecture trade-offs (e.g., net-new design-system
  primitives), or unauthorized external side effects.
- **Peer tag-in:** Collaborates with `product` (requirement/permission
  trade-offs), `marketing` (positioning/conversion alignment), `engineer`
  (feasibility & implementation handoff), `quality` (visual/responsive/a11y
  verification), and `explore`.

---

## Engineering Lifecycle Skills

These eight skills implement the `engineer` agent's full lifecycle (Path C),
bugfix support (Path A/B), and cross-organization engineering discipline.
`researcher`, `planner`, and `finisher` run inline interactively; `coder` and
`reviewer` run as non-interactive `subagent(agent: "general")` workers;
`debugging`, `test-driven-development`, and `verification-before-completion` are
reused across multiple specialists.

<a id="skill-researcher"></a>
### `researcher` — Design & Discovery

**File:** `skills/researcher/SKILL.md` · **Execution:** inline (interactive)

Turns vague ideas into approved designs through structured dialogue. Mandatory
first phase of Path C before any planning or code.

- **Hard gate:** Does not write code, scaffold, or take implementation action
  until a design is presented and explicitly approved by the user (or returns
  `Status: NEEDS_HUMAN_DECISION` when invoked as a subagent without an approved
  spec).
- **Scope detection & Look Before You Ask:** Flags multi-subsystem requests for
  sub-project decomposition and inspects referenced files, docs, and recent
  commits before asking anything.
- **Structured dialogue:** ~200-word opening playback closing with one
  high-leverage open question; probes technical ownership (*"How it gets made"*)
  early; sizes work into a concise design doc or full spec validated with the
  builder check (*Already Answered* / *Minor* author's calls / *Theirs*).
- **Spec self-review:** Eliminates TODO/TBD placeholders and checks internal
  consistency before persisting to `docs/specs/YYYY-MM-DD-<topic>-design.md` and
  transitioning to `planner`.

<a id="skill-planner"></a>
### `planner` — Task Decomposition

**File:** `skills/planner/SKILL.md` · **Execution:** inline (interactive)

Writes executable implementation plans that a `coder` subagent can follow with
zero prior codebase familiarity. Runs only after design approval.

- **Output:** Persisted to `docs/plans/YYYY-MM-DD-<feature-name>.md` with goal,
  architecture, tech stack, verbatim global constraints, and up to 5 Review
  Focus edge-case items pinned to owning task tests.
- **Decisions, not transcripts:** Records exact file paths, signatures
  (`Consumes:` / `Produces:`), spec values, test names, assertions, and exact
  verification commands rather than bloated code transcripts.
- **No placeholders & bite-sized TDD steps:** Every step specifies concrete
  inputs, checks, and expected output; "TBD" or undefined symbols fail review.
- **Independence analysis (critical):** Partitions tasks into parallel dispatch
  batches with disjoint file ownership so `engineer` can dispatch `coder`
  workers concurrently.

<a id="skill-coder"></a>
### `coder` — Implementation Sub-Agent

**File:** `skills/coder/SKILL.md` · **Execution:** dispatched subagent
(`subagent(agent: "general")`)

Executes a single task from an approved plan: writes failing tests first (TDD),
implements minimal code to pass, verifies fresh, formats, self-reviews, commits
when appropriate, and reports structured status.

- **Bugfix hard gate:** Must invoke `skill(id: "debugging")` and state root
  cause with evidence before editing any bugfix.
- **TDD & suite-wide green verification:** Binds to `test-driven-development`
  and `verification-before-completion`; runs focused checks while iterating and
  the project's entire test suite via `shell` before reporting, listing any
  pre-existing failures by name.
- **No nested subagents:** Implements directly without calling `subagent`;
  review always comes from the parent orchestrator.
- **Review reception & escalation:** Restates findings, verifies against real
  code, pushes back with technical evidence if wrong, uses zero performative
  agreement, and escalates via `BLOCKED`, `NEEDS_CONTEXT`, or
  `NEEDS_HUMAN_DECISION` (e.g., if breaking compatibility is discovered).
- **Report statuses:** `DONE`, `DONE_WITH_CONCERNS`, `BLOCKED`, `NEEDS_CONTEXT`,
  `NEEDS_HUMAN_DECISION`.

<a id="skill-debugging"></a>
### `debugging` — Root Cause Analysis

**File:** `skills/debugging/SKILL.md` · **Execution:** inline (shared across
`engineer`, `quality`, `security`, and `support`)

Finds the **root cause before touching any code**. Shared by `engineer`
(root-cause fixes), `quality` (live repros & boundary diagnostics without touching
production code), `security` (read-only PoC reproduction & boundary isolation
without editing code or tests), and `support` (read-only investigation &
evidence packets stopping before code changes to hand off).

- **The Iron Law:** No fix proposed or applied until root cause is stated with
  concrete evidence (error output, reproduction, traced data flow).
- **Techniques inlined:** Multi-component boundary diagnostic instrumentation,
  backward root-cause tracing, defense-in-depth validation, and condition-based
  waiting (no arbitrary sleeps).
- **3-attempt architectural cap:** After 3 failed fix attempts, stops and
  questions the underlying architecture rather than trying fix #4 (alerts user
  inline or reports `BLOCKED` as a subagent).

<a id="skill-reviewer"></a>
### `reviewer` — Spec Compliance + Code Quality Review

**File:** `skills/reviewer/SKILL.md` · **Execution:** dispatched subagent
(`subagent(agent: "general")`)

Validates implementation against two sequential gates in orchestrator-selected
mode:

1. **`spec-compliance`** — Did the implementer build everything requested and
   nothing unrequested? (`✅ PASS` / `❌ FAIL`)
2. **`code-quality`** — Is the code clean, typed, well-tested, and maintainable?
   (**Hard gate:** runs *only* after `spec-compliance` passes; reports
   `✅ APPROVED` / `❌ NEEDS FIXES` with Critical / Important / Minor issues.)

- **Read-only & no nested subagents:** Strictly prohibited from modifying the
  checkout or calling `subagent`.
- **Independent verification:** Reads actual code, re-runs cited test commands
  via `shell`, applies *"spec as vision document"* to unstated failure modes,
  and emits an explicit **Declined to Judge** list so nothing is silently
  dropped.
- **3-round cap:** Re-runs with identical inputs after fixes, capped at 3 rounds
  before escalating open issues to the user.

<a id="skill-finisher"></a>
### `finisher` — Completion & Integration

**File:** `skills/finisher/SKILL.md` · **Execution:** inline (interactive)

Guides clean completion once implementation and review pass:

- Re-runs the full project test suite fresh via `shell` (stops if red).
- Captures `GIT_DIR`, `GIT_COMMON`, and `WORKTREE_PATH` before any `cd`, detects
  the base branch, and presents a bounded integration menu (merge locally / push
  and open PR / keep as-is; never defaults to discarding).
- Verifies tests pass on the merged result before deleting a branch or worktree,
  and never `--force` removes a dirty worktree.

<a id="skill-test-driven-development"></a>
### `test-driven-development` — Test-First Discipline & Good Tests

**File:** `skills/test-driven-development/SKILL.md` · **Execution:** inline or
subagent discipline guide (shared by `engineer` and `quality`)

Enforces **NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST** across features,
bugfixes, and regression tests.

- **Red-Green-Refactor:** Write one minimal test → verify RED for the right
  reason → write minimal code (YAGNI) → verify GREEN across the full test suite
  → refactor cleanly.
- **Good Test Guidelines:** Name the specific break, derive expectations
  independently (no mirror assertions), test observable behavior rather than
  source text or framework internals, prefer real components over heavy mocks,
  and apply the mutation check.

<a id="skill-verification-before-completion"></a>
### `verification-before-completion` — Evidence Before Claims

**File:** `skills/verification-before-completion/SKILL.md` · **Execution:** inline
or subagent universal gate (shared across all 9 agents)

Enforces **NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE** across
code, tests, live QA probes, security scans/probes, data pipelines, UX specs,
research citations, support answers, and executive summaries.

- **Gate Function:** *IDENTIFY* proving command/source → *RUN/INSPECT* fresh in
  the current turn → *READ* full output/exit code → *VERIFY* claim matches
  evidence → *ONLY THEN* state the claim with evidence.
- **Rationalization prevention:** Blocks *"should pass"*, stale earlier runs,
  unverified subagent claims, and partial checks.

---

## Analyst Pipeline Skills

These three skills implement the `analyst` agent's staged pipeline. Each stage
produces cached artifacts the next consumes (`.pipeline-cache/` when a durable
working directory exists, with canonical outputs always rendered inline).

<a id="skill-ingest"></a>
### `ingest` — Extract, Clean, Normalize

**File:** `skills/ingest/SKILL.md` · **Execution:** inline or parallel subagent
fan-out (`subagent(agent: "general")`)

Turns raw, messy files into one clean normalized dataset: **extract → clean →
converge (normalize)**.

- **Formats:** PDF (`pdfplumber`/`pypdf`), XLSX/XLS (`openpyxl`/`pandas`),
  CSV/TSV (`pandas`), JSON, HTML tables (`BeautifulSoup`/`pandas.read_html`),
  Markdown tables, and plain text.
- **Parallelism escalation ladder:** Inline (1 file) → in-process pool (2–5
  same-format) → shell fan-out (2–5 mixed formats) → subagent fan-out via
  `subagent(agent: "general")` (many/heavy files).
- **Normalization evidence gates:** Verifies row counts against raw inputs,
  schema conformity across merged sources, and column null rates before
  declaring normalization complete. Raw inputs remain strictly read-only; zero
  silent package installs.
- **Report statuses:** `DONE`, `DONE_WITH_CONCERNS`, `BLOCKED`.

<a id="skill-analyze"></a>
### `analyze` — Findings from the Clean Dataset

**File:** `skills/analyze/SKILL.md` · **Execution:** inline (single-pass,
convergence-gated)

Answers the analytical question from `.pipeline-cache/normalized/` using
reproducible scripts (`scripts/`, never ad-hoc mental math).

- **Convergence & distribution anomaly checks (hard gate):** Reconciles subgroup
  totals to grand totals ($\sum \text{parts} == \text{whole}$), verifies 100%
  row conservation and filter accounting, computes median/stddev/percentiles
  (p5–p99) alongside means to expose skew, and isolates extreme outliers with
  sensitivity checks.
- **Techniques:** Aggregations/group-by, comparisons/ratios, trend detection,
  outlier identification, distributions, and cross-dataset joins. Surfaces
  unexpected data quality anomalies rather than burying them.
- **Hard constraints:** Never modifies application source code or raw/normalized
  inputs.
- **Report statuses:** `DONE`, `DONE_WITH_CONCERNS`, `BLOCKED`.

<a id="skill-report"></a>
### `report` — Deliver the Findings

**File:** `skills/report/SKILL.md` · **Execution:** inline (terminal stage)

Delivers verified findings in the requested format(s) (Markdown, CSV, XLSX,
JSON, plain text, inline, or combinations).

- **Format confirmation & subagent fallback:** Asks before generating in
  interactive mode if format is unspecified; in non-interactive `subagent` mode
  without a specified format, defaults to structured Markdown inline plus a
  saved `.md` deliverable rather than stalling.
- **Metric & deliverable verification (hard gate):** Every cited number traces
  directly to `.pipeline-cache/analysis/` or `scripts/`, rounded totals stay
  internally consistent, deliverable format strictly matches request, and
  conclusions stay empirically grounded.
- **Mandatory Artifacts & Scripts section:** Every report documents delivered
  outputs, pipeline-cache artifacts, scripts, and judgment calls.
- **Report statuses:** `DONE`, `DONE_WITH_CONCERNS`.

---

## Product & Routing Skills

These three skills provide fast cross-org classification (`triage`), codebase-
grounded semi-technical backlog shaping (`backlog-shaping`), and dual-mode
execution packaging (`handoff`).

<a id="skill-triage"></a>
### `triage` — Classify & Route

**File:** `skills/triage/SKILL.md` · **Execution:** inline (fast, single-pass;
used by `product`, `support`, `executive`)

Fast, inline-only front door that classifies each distinct inbound ask into
**exactly one of 10 buckets** (8 specialist lanes + 2 terminal outcomes) without
drifting into deep shaping, debugging, or estimation:

- **8 specialist lanes:** `product` (`backlog-shaping`), `engineer`, `quality`,
  `security` (`security-audit`), `support`, `analyst`, `marketing`, `design`
- **2 terminal outcomes:** `needs-info` (returns targeted questions or
  `Status: NEEDS_HUMAN_DECISION`), `not-actionable` (one-line reject/defer
  rationale)

- **Loop-aware action mode:** Explicitly recommends `run-locally`,
  `tag-in via subagent(agent: "<target>")` (with `Delegation chain` safety
  check), or `surface-to-user`. Splits multi-ask requests into separate
  classifications instead of inventing hybrid buckets. Writes no files.

<a id="skill-backlog-shaping"></a>
### `backlog-shaping` — Codebase-Grounded Backlog & Ticket Shaping

**File:** `skills/backlog-shaping/SKILL.md` · **Execution:** inline (staged,
evidence-gated; used by `product`)

Turns raw feature requests, bug reports, or backlog reviews into codebase-
grounded, edge-case-hardened, ticket-ready specifications sized as single
checkable deliverables.

1. **Stage 1 — Ground in Codebase & Backlog Reality:** Read `AGENTS.md`, docs,
   relevant source files (`read`, `glob`, `grep`, `git log`), and existing
   backlog state (Jira/GitHub MCP when enabled, or `gh` CLI / `docs/scopes/`
   when disabled). Never guess at system boundaries.
2. **Stage 2 — Shape, Edge Cases & Compatibility Audit:** Applies *"spec as
   vision document"* across empty/boundary states, errors/feedback,
   retries/idempotency/concurrency, timeouts/degradation, and permissions. Runs
   the mandatory **Backwards Compatibility Check** (`none` or
   `breaking — pause for user approval`). Resolves every unknown as `answered`,
   `needs-spike`, or `deferred` (zero TBDs).
3. **Stage 3 — Ticket Sizing & Backlog Operations:** Decomposes into single
   checkable deliverables with concrete observable acceptance criteria and
   verification hints. Renders inline, persists to
   `docs/scopes/YYYY-MM-DD-<topic>.md`, and mutates external Jira/GitHub tickets
   only with explicit user authorization.

<a id="skill-handoff"></a>
### `handoff` — Dual-Mode Execution Hand-Off Packaging

**File:** `skills/handoff/SKILL.md` · **Execution:** inline (used by `product`
and `executive`)

Packages a shaped brief or verified ticket into a 100% self-contained execution
brief after passing a **7-item Pre-Handoff Verification Checklist** (zero TBDs,
confirmed grounded interfaces, observable acceptance criteria, zero
conversational memory dependence, zero code prescriptions, strict traceability,
and confirmed Backwards Compatibility Gate).

- **Dual delivery mode:**
  1. **Human-liftable artifact:** Always rendered inline and written as a
     separate file at `docs/handoffs/YYYY-MM-DD-<topic>.md`.
  2. **Subagent-ready payload:** Formatted verbatim for immediate
     `subagent(agent: "engineer")` (or `design` / `quality`) dispatch with
     `Delegation chain` and Standardized Peer Return Contract attached when in
     an authorized loop.

---

## Discipline Skills — QA, Security, Marketing & Design

Four methodical, four-stage, evidence-gated skills bringing `analyst`-grade
repeatability to quality assurance, black-box security auditing,
growth/positioning research, and UX/UI design.

<a id="skill-qa-verify"></a>
### `qa-verify` — Black-Box Verification & Regression Expansion

**File:** `skills/qa-verify/SKILL.md` · **Execution:** inline (4-stage pipeline;
primary skill for `quality`, also usable by `engineer`)

Validates running behavior from the outside in and expands durable automated
regression coverage:

1. **Phase 1 — Coverage & Risk Audit:** Map target UI journeys, API contracts,
   CLI flows, and adjacent regression surfaces; audit existing test suites for
   gaps.
2. **Phase 2 — Live Black-Box Probing:** Exercise the real system via Playwright
   (MCP or CLI), `curl`, or CLI commands across happy path, empty/boundary
   states, error/invalid inputs, and adjacent regressions. Captures concrete
   evidence (DOM/console/network, HTTP status & body, exit codes). Auth &
   permission boundary probing, secrets detection, and CVE audits belong to
   `security` (`security-audit`); if functional probing surfaces a suspected
   auth bypass or sensitive-data exposure, record the observed symptom and tag
   in `security`.
3. **Phase 3 — Regression Test Expansion:** Codify high-value probes into
   deterministic automated tests following `test-driven-development` good-test
   principles (condition-based waiting, zero `sleep()`, prove bug tests fail
   RED) and run the relevant suite fresh.
4. **Phase 4 — QA Evidence Report:** Structured Pass/Fail Matrix, Coverage
   Delta, and reproducible bug packets (`Steps → Expected → Observed → Evidence
   → Failing Regression Test → Target Peer`) ready to tag in `engineer`,
   `product`, `design`, or `security`.

- **Hard gates:** Never declare verified without fresh execution output in this
  turn; never patch production application source code directly.

<a id="skill-security-audit"></a>
### `security-audit` — Black-Box Security & Vulnerability Audit

**File:** `skills/security-audit/SKILL.md` · **Execution:** inline (4-stage
pipeline; primary skill for `security`)

Audits repositories, diffs, and running local services from the outside in via
automated scanners and non-destructive black-box probes:

1. **Phase 1 — Surface & Tool Inventory:** Map in-scope git/diff paths,
   dependency manifests & lockfiles, container/IaC/config surfaces, and any
   running local HTTP/API/UI/CLI interfaces; detect available scanners on `PATH`
   (`gitleaks`, `osv-scanner`, `trivy`, `semgrep`, ecosystem auditors, `curl`)
   without silently installing missing tools.
2. **Phase 2 — Automated Black-Box Scans:** Follow the Observable-Predicate
   Tooling Matrix — secrets via `gitleaks dir --redact .` (working tree) /
   `gitleaks git --redact` (staged changes, branch diffs, or git history; or
   targeted `grep` + `git ls-files` fallback marked `PARTIAL` or `FAIL`),
   dependencies/CVEs via `osv-scanner scan source .` (or ecosystem
   auditor/`trivy fs` fallback, or `BLOCKED` with zero memory-based CVE
   speculation), and opportunistic `trivy`/`semgrep` when already installed.
   Completely redact every secret match (location, rule/type, standard prefix
   class, and character length — zero raw or suffix characters).
3. **Phase 3 — Live Black-Box Security Probing:** When a local running service,
   API, UI, or CLI is in scope and reachable, execute non-destructive probes
   across auth & permission boundaries (unauthenticated access, IDOR/horizontal
   escalation, expired/tampered tokens), HTTP & browser hardening
   (CSP/HSTS/security headers, CORS, cookie flags), untrusted-input & error
   leakage checks, and network/exposure sanity (bind addresses, exposed
   debug/`.git`/`.env` paths), invoking `debugging` read-only if boundary
   isolation is needed. Static repo/diff audits mark Phase 3 `N/A (static scope)`
   (or `BLOCKED (target service not running)`) without substituting white-box
   source review.
4. **Phase 4 — Evidence-Backed Security Report & Routing:** Verify fresh via
   `verification-before-completion`, emit a 4-dimension Coverage Matrix
   (`PASS` / `FAIL` / `PARTIAL` / `BLOCKED` / `N/A`) and severity-ranked
   (`critical` → `info`) redacted Findings Packets mapped to `Target Peer`
   (`engineer`, `product`, or `quality`). Persists to
   `docs/security/YYYY-MM-DD-<topic>.md` when requested or when findings include
   `critical`/`high` or multi-surface issues (otherwise inline); escalates
   `Status: NEEDS_HUMAN_DECISION` on active credential leaks/rotation, external
   targets, or breaking remediation trade-offs.

- **Hard gates:** Zero raw or partial secret leakage; zero fabricated clean
  claims or memory-based CVE speculation; strict read-only remediation boundary
  (never edits production code, `tests/`, manifests/lockfiles, CI, or `.env*`);
  non-destructive local-only probing; strict black-box posture.

<a id="skill-growth-research"></a>
### `growth-research` — Product-Grounded Market Research & KPI Strategy

**File:** `skills/growth-research/SKILL.md` · **Execution:** inline (4-stage
pipeline; primary skill for `marketing`)

Turns a KPI, growth, or positioning goal into a cited, cross-functional plan:

1. **Phase 1 — Product & Architecture Grounding (Read-Only):** Verify real
   capabilities, constraints, and differentiators in `AGENTS.md`, `README.md`,
   `docs/`, and selective read-only code scans (zero code edits or patches).
2. **Phase 2 — Domain & Market Research:** Gather external competitor,
   positioning, and benchmark evidence via `websearch`/`webfetch` (fetching
   primary sources, logging URLs) and tag in `analyst` for measured internal
   funnel baselines when local data exists.
3. **Phase 3 — KPI Hypotheses & Strategy:** Separate `Measured` baselines from
   `Assumption` estimates, define audience/positioning, and produce 3–5 ranked,
   falsifiable hypotheses with leading/lagging metrics and risks.
4. **Phase 4 — Cross-Functional Facilitation Brief:** Persist to
   `docs/marketing/YYYY-MM-DD-<topic>.md` and render inline with crisp,
   self-contained peer asks for `product`, `design`, and `analyst`.

- **Hard gates:** Repo path citation for every product claim, retrieved URL for
  every external claim, explicit `Measured` vs. `Assumption` label on every
  metric, and read-only code boundary.

<a id="skill-ux-spec"></a>
### `ux-spec` — Interaction Flows, State Matrices & WCAG 2.1 AA Specs

**File:** `skills/ux-spec/SKILL.md` · **Execution:** inline (4-stage pipeline;
primary skill for `design`)

Produces buildable, accessible, Playwright-verifiable UX/UI specifications
before engineering begins:

1. **Phase 1 — Context & Existing UI Audit:** Review upstream product/marketing
   docs, audit existing stylesheets, design tokens, and components read-only,
   and inspect live rendered UI via Playwright/screenshots when available.
2. **Phase 2 — User Journeys & Interaction Flows:** Entry points, primary &
   secondary flows, layout hierarchy/ASCII wireframes, and concrete
   copy/microcopy (zero `Lorem ipsum` or `TBD`).
3. **Phase 3 — Complete 7-State Matrix (Mandatory):** Populated/default, empty
   (first-run vs. zero-results), loading (initial + in-flight), validation error
   (inline + focus), system/network error (recoverable vs. fatal),
   permission-denied/auth-gated, and responsive breakpoints (mobile/tablet/
   desktop, touch targets ≥44×44px).
4. **Phase 4 — Accessibility & Verifiable Handoff Spec:** WCAG 2.1 AA keyboard
   order, focus management/trapping/return, semantic landmarks/ARIA/live
   regions, contrast (≥4.5:1 text / ≥3:1 controls) + non-color cues +
   `prefers-reduced-motion`, component mapping, and role/label Playwright
   assertions. Persisted to `docs/design/YYYY-MM-DD-<topic>.md` and rendered
   inline.

- **Hard gates:** Never ship a happy-path-only spec; never edit production UI
  source files directly.

---

## Meta Skills

Two self-contained OpenCode V2 meta-skills adapted from `obra/superpowers`
v7.0.2 for authoring, pressure-testing, and debugging agents, skills, and
multi-agent sessions.

<a id="skill-writing-skills"></a>
### `writing-skills` — TDD for Process Documentation

**File:** `skills/writing-skills/SKILL.md` · **Execution:** inline (with
`subagent(agent: "general")` pressure trials; used by `engineer`)

Applies test-driven development (`RED → GREEN → REFACTOR`) to skill creation and
edits so skills measurably change agent behavior across model families.

- **Hard gate:** *No skill without a failing baseline scenario first* — run a
  realistic pressure scenario via `subagent(agent: "general")` without the
  skill/edit and capture exact failures and verbatim rationalizations before
  writing wording.
- **Match the Form to the Failure:** Maps discipline failures → `<HARD-GATE>` +
  rationalization table + Red Flags; wrong shape → positive recipe; omitted
  elements → required template slots; conditional behavior → observable
  predicates (forbidding soft nuance and exemption clauses).
- **Cross-model micro-testing:** Fresh-context multi-rep trials comparing
  no-guidance control vs. treatment across Anthropic, Gemini (explicit
  `CRITICAL` V2 tool directives), and local models (crisp tables/templates).
- **OpenCode V2 standards:** Single-file `SKILL.md` invariant, SDO trigger-only
  `description` starting with `"Use when "`, V2 tool names (`skill(id:)`,
  `subagent(agent:)`, `shell`, `edit`), zero external dependencies.

<a id="skill-diagnosing-sessions"></a>
### `diagnosing-sessions` — Forensic OpenCode Session & Loop Diagnosis

**File:** `skills/diagnosing-sessions/SKILL.md` · **Execution:** inline (or
parallel read-only `subagent(agent: "general")` workers for long sessions; used
by `executive` and `engineer`)

Forensic, strictly read-only root-cause investigation when an OpenCode session
or multi-agent loop misbehaves (missed skill triggers, interactivity stalls,
permission errors, repeated work, plan drift, or runaway delegation loops).

- **Hard gates:** Every finding must cite concrete evidence (session ID,
  `path:line`, or exact command output — *no citation, no finding*); strictly
  read-only against `~/.local/share/opencode/`.
- **Context safety:** Always measures `wc -lc` and max line length before
  reading logs (`opencode.log`) or `opencode export` JSON, slicing strictly via
  `jq`, `rg -n -m`, and `sed -n` (never `cat` unbounded logs/JSON).
- **6-Dimension Analysis:** (a) skill firing & V2 tool usage, (b) interactivity
  & human-gate adherence, (c) delegation chain, `subagent_depth`, and loop
  behavior, (d) plan/spec adherence & drift, (e) repeated work & V2 permission
  stumbles, and (f) turn count & observed timestamp overhead (zero invented
  metrics).
- **Root-cause classification:** Classifies every finding as `prompt/skill gap`,
  `permission/config`, `model paradigm`, or `environment`, closing with concrete
  file/config fix recommendations.

---

## Workspace Skills

<a id="skill-working-document"></a>
### `working-document` — Single Root Working Document for Workspace Repos

**File:** `skills/working-document/SKILL.md` · **Execution:** inline at session
start and end (all specialists; `engineer` only in non-code workspace repos or
when a code repo's `AGENTS.md` asks; `executive` ensures one specialist updates
it at the end of multi-stage sessions and never edits it itself)

Standardizes one root `WORKING-DOCUMENT.md` per operations, research, or
evidence repo. `README.md` stays the stable purpose/layout/rules file; there is
no separate `NEXT_SESSION.md`.

- **Layout:** *Status & next steps* on top (`_Last updated: <date> (session N) —
  <state>_`, where things stand, ordered next steps with named owners, pending
  decisions, blockers with unblock conditions); working content or deliverable
  pointers in the middle; *Session log* (newest-first `### Session N summary`
  entries with ask, done, open human items, side-effects statement) and *How to
  resume in a new session* at the bottom.
- **Hard gate:** a session that changed state updates the file before its
  completion claim — dated `_Last updated_` line, new summary on top, and a
  side-effects statement (`Nothing was mutated in any external system this
  session.` or the list).
- **Rules:** facts cite evidence and assumptions are labelled; every item has a
  named owner; no secrets; deliverables stored elsewhere are linked, not
  copied; legacy `NEXT_SESSION.md` content is migrated in and the old file
  removed; externally sent content lives in
  `<!-- BEGIN EXPORT: <name> -->` / `<!-- END EXPORT: <name> -->` blocks.

---

## How Agents and Skills Fit Together

### 1. Direct Specialist Entrypoints vs. `executive` Flat Orchestration

Every specialist runs with `mode: all`, so you can enter directly at the role
you need (`opencode --agent engineer`, `--agent product`, `--agent quality`,
`--agent security`, `--agent analyst`, `--agent support`, `--agent marketing`,
`--agent design`) OR start at `executive` (`mode: primary`) for cross-functional
initiatives.

```
                               ┌───────────────────────────┐
                               │         executive         │ (mode: primary)
                               │  triage / diagnose / gate │
                               └─────────────┬─────────────┘
                                             │ flat depth-1 subagent stages
      ┌───────────┬──────────┬─────────┬─────┴────┬──────────────┬────────────┬─────────────┐
      ▼           ▼          ▼         ▼          ▼              ▼            ▼             ▼
  marketing    analyst    product   design    engineer        quality     security       support
 growth-res.   ingest →   triage →  ux-spec   Path A/B/C     qa-verify  security-audit   triage /
               analyze →  backlog-            researcher     debugging  debugging        debugging
               report     shaping →           planner        tdd        (read-only)      (read-only)
                          handoff             coder ×N
                                              reviewer ×2
                                              finisher
                                              writing-skills
      └───────────┴──────────┴─────────┴──────────┴──────────────┴────────────┴─────────────┘
              Direct entrypoints AND peer tag-in DAGs (experimental.subagent_depth: 3)
```

### 2. Peer Tag-In DAGs & Anti-Loop Safeguards

`home/.config/opencode/opencode.json` sets `"experimental": { "subagent_depth": 3 }`,
giving headroom for both flat `executive` orchestration and bounded peer chains
such as `executive (0) → product (1) → engineer (2) → general (3)` or
`marketing (0) → product (1) → design (2) → explore (3)`.

Three layers prevent runaway loops and lane bleeding:
- **Mechanical V2 `permissions`:** `executive` denies `edit: *` and
  `subagent: executive`; every specialist denies `subagent: executive` and
  `subagent: <self>`. Specialist `edit` scope is **behavioral, not
  mechanical** (see *Specialist Write Scope, Workspaces & Commits* below).
- **DAG `Delegation chain` rule:** Every cross-agent `subagent` prompt passes
  `Delegation chain: <a → b>` and forbids invoking any agent already in the
  chain.
- **Standardized Peer Return Contract:** Every specialist running as a subagent
  returns `Status`, `Summary`, `Deliverables / Artifacts`,
  `Verification Evidence`, `Open Decisions / Risks`, and `Suggested Next Peer`.

#### Specialist Write Scope, Workspaces & Commits

Only `executive` is mechanically fenced (`edit: *` denied; it never edits or
commits). Every specialist has open `edit`, and the non-engineering
specialists (`product`, `support`, `marketing`, `design`, `quality`,
`security`, `analyst`) each carry a prompt-level **Write Scope & Workspace**
section and a **Commit Discipline** section:

- **Do not touch (belongs to `engineer`):** application/product source code and
  its tests (`quality` excepted for test/regression suites; `security` keeps
  `tests/` strictly off-limits so `quality` and `security` run in parallel with
  zero file conflicts), build/CI/deployment/infrastructure config, dependency
  manifests and lockfiles, migrations, and secrets/env files. `analyst`
  additionally never mutates raw source inputs. When unsure whether a file is
  application code, treat it as off-limits and hand off to `engineer`.
- **Role-owned deliverables** (docs, specs, reports, working documents, helper
  scripts that generate the role's own deliverables) go wherever the repo's
  conventions or the user's request dictate, including the repo root.
  Skill-defined paths (`docs/scopes/`, `docs/handoffs/`, `docs/specs/`,
  `docs/plans/`, `docs/design/`, `docs/marketing/`, `docs/security/`,
  `docs/support/`, `.pipeline-cache/`, `scripts/`) remain the defaults.
- **Workspace default:** kept intermediate/working files with no established
  home go in `docs/<agent-id>/` (`docs/product/`, `docs/support/`,
  `docs/marketing/`, `docs/design/`, `docs/quality/`, `docs/security/`,
  `docs/analyst/`). Throwaway caches stay in `analyst`'s gitignored
  `.pipeline-cache/`.
- **Commits:** local commits of the agent's own verified, in-scope changes only
  — after a fresh `verification-before-completion` pass, staging explicit paths
  when other work is in the tree, no secrets, respecting the repo's `AGENTS.md`
  commit/branch conventions, never discarding working-tree changes. Never push
  (`git push` stays a mandatory pause trigger) and never force-push.

### 3. Uniform Interactivity Gates Across Models

Anthropic, Gemini, and local models (Qwen, DeepSeek, Gemma, Mistral) inherit
the active session's model (no hardcoded per-agent model overrides) and follow
the same interactivity contract:
- **Clear, bounded, backwards-compatible goals:** execute end-to-end with zero
  filler check-ins.
- **Mandatory pause triggers:** ambiguous scope, breaking backwards
  compatibility, sizeable cross-cutting trade-offs, and irreversible/external
  actions always pause for user approval — or immediately return
  `Status: NEEDS_HUMAN_DECISION` with options, tradeoffs, recommendation, and
  completed work when running inside a non-interactive `subagent`.

### 4. Execution Patterns at a Glance (All 21 Skills)

| Skill | Group | Execution Model | Primary Persisted Output |
|---|---|---|---|
| `researcher` | Engineering | Interactive (inline) | `docs/specs/` |
| `planner` | Engineering | Interactive (inline) | `docs/plans/` |
| `coder` | Engineering | Subagent (`subagent(agent: "general")`) | Working tree / branch commits |
| `debugging` | Engineering (shared) | Inline (`engineer`, `quality`, `security`, `support`) | Root-cause evidence / repro packet |
| `reviewer` | Engineering | Subagent (`subagent(agent: "general")`, read-only) | Review verdict (inline) |
| `finisher` | Engineering | Interactive (inline) | Merge / PR / cleanup |
| `test-driven-development` | Engineering (shared) | Inline or subagent guide (`engineer`, `quality`) | Code & automated tests |
| `verification-before-completion` | Engineering (universal) | Inline or subagent gate (all 9 agents) | Fresh command / inspection evidence |
| `ingest` | Analyst | Inline or parallel `subagent(agent: "general")` fan-out | `.pipeline-cache/extracted/`, `.pipeline-cache/normalized/` |
| `analyze` | Analyst | Inline (single-pass, convergence-gated) | `.pipeline-cache/analysis/`, `scripts/` |
| `report` | Analyst | Inline (terminal; Markdown fallback in subagent mode) | Requested deliverable files + inline |
| `triage` | Product & Routing | Inline (fast single-pass; `product`, `support`, `executive`) | Inline-only (10-bucket routing) |
| `backlog-shaping` | Product & Routing | Inline (staged; `product`) | `docs/scopes/` (and authorized tickets) |
| `handoff` | Product & Routing | Inline (dual-mode; `product`, `executive`) | `docs/handoffs/` + `subagent` payload |
| `qa-verify` | Discipline (`quality`) | Inline (4-stage; `quality`, `engineer`) | Automated tests + QA evidence report |
| `security-audit` | Discipline (`security`) | Inline (4-stage; `security`) | Inline or `docs/security/` redacted report |
| `growth-research` | Discipline (`marketing`) | Inline (4-stage; `marketing`) | `docs/marketing/` |
| `ux-spec` | Discipline (`design`) | Inline (4-stage; `design`) | `docs/design/` |
| `writing-skills` | Meta | Inline + `subagent(agent: "general")` pressure tests | `home/.config/opencode/skills/<id>/SKILL.md` |
| `diagnosing-sessions` | Meta | Inline or parallel read-only `subagent(agent: "general")` | Cited 6-dimension diagnosis report (inline) |
| `working-document` | Workspace | Inline (session start & end; all specialists, `engineer` only in non-code workspace repos; `executive` delegates) | Root `WORKING-DOCUMENT.md` |

**Zero external dependencies.** All 9 agents and 21 single-file skills live
locally under `home/.config/opencode/`. Optional MCP integrations (`aws`,
`chrome-devtools`, `figma`, `gcloud`, `github`, `jira`, `playwright`,
`sentry`, `vercel`) remain disabled by default
with clean fallbacks to local CLI tools and repository `docs/` artifacts.
