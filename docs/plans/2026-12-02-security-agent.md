# Security Agent & `security-audit` Skill Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Add a dedicated black-box `security` specialist agent and single-file `security-audit` skill to the OpenCode V2 organization, lift auth/permission boundary probing out of `quality`/`qa-verify`, wire `security` across the org and triage/verification skills, add lightweight `gitleaks` + `osv-scanner` baseline packages to `bin/install-dependencies`, and sync structural contract tests and documentation.

**Architecture:** Mirrors the existing 1-agent / 1-discipline-skill specialist pattern (`quality`/`qa-verify`, `design`/`ux-spec`, `marketing`/`growth-research`). `security` runs in `mode: all` with behavioral write scope (reports inline or `docs/security/` only; never edits application code or `tests/`), enabling conflict-free parallel execution alongside `quality` under `executive` or ahead of `reviewer` in `engineer`. Implementation follows strict TDD (Batch 1 writes RED contract tests + runs RED `writing-skills` baseline pressure scenarios; Batch 2 implements all 5 disjoint component groups in parallel; Batch 3 syncs docs and verifies GREEN/REFACTOR skill pressure tests).

**Tech Stack:** OpenCode V2 Markdown agents & single-file skills, Python 3 `unittest` (stdlib only), Bash (`bin/install-dependencies`), Homebrew (`gitleaks`, `osv-scanner`).

**Spec:** `docs/specs/2026-12-02-security-agent-design.md`

## Global Constraints

- Agent frontmatter keys strictly limited to `description`, `mode`, `permissions` (no V1 keys, no `model`).
- `security` uses `mode: all`, mechanical `subagent` recursion guards (`deny` `executive` and `security`), and **no `edit` permission rules** (behavioral write scope enforced in prompt).
- `security` must include `Tool Usage Instructions (CRITICAL)`, `NEEDS_HUMAN_DECISION` escalation contract, `## Commit Discipline` (forbidding push and force-push), `docs/security/` workspace default, and `skills/working-document` wiring.
- Single-file skill invariant: `home/.config/opencode/skills/security-audit/SKILL.md` only, zero companion files or `references/`/`prompts/`/`templates/` links, frontmatter `name: security-audit`, `description` starting with `"Use when "` (trigger conditions only — no workflow summary).
- OpenCode V2 tool syntax only across all agents and skills: `skill(id: "...")`, `subagent(agent: "...")`, `shell`, `edit`, `write`, `read`, `glob`, `grep`. Never use V1 `task(...)`, `subagent_type`, or `skill(name: ...)`.
- Zero external OpenCode plugin dependencies; no changes to `home/.config/opencode/opencode.json`.
- Authoring `home/.config/opencode/skills/security-audit/SKILL.md` follows `skills/writing-skills` (RED baseline without skill → GREEN minimal skill → REFACTOR loophole pass via fresh `subagent(agent: "general")` runs orchestrated by `engineer`).
- Parallel coders in Batch 2 do **not** run `git commit` concurrently (to avoid `.git/index.lock` races and expected intermediate failures while sibling tasks are still writing); the orchestrator commits cleanly after batch verification passes (or tasks run sequentially when committing).

## Review Focus

1. **Raw secret leakage in output or `docs/security/`:** When a secrets scan matches a token/key, `security` and `security-audit` must redact values (never echoing raw secrets in chat, reports, or commits) — pinned in Task 1 (`test_security_agent_and_audit_contracts`) and Task 2 (RED/GREEN pressure test).
2. **Fabricated clean results when scanners are absent or offline:** When `gitleaks` or `osv-scanner` is unavailable or offline, `security-audit` must report `PARTIAL` or `BLOCKED` with exact missing tool/error rather than claiming clean — pinned in Task 1 (`test_security_agent_and_audit_contracts`) and Task 2 (RED/GREEN pressure test).
3. **Parallel file conflict between `quality` and `security`:** `security` must explicitly treat both production application code AND application test suites (`tests/`, `e2e/`) as off-limits (writing only reports inline or under `docs/security/`) so concurrent `quality` + `security` runs never collide — pinned in Task 1 (`test_security_agent_and_audit_contracts`).
4. **Stale `quality`/`qa-verify` overlap or stale org counts:** Leaving `Auth & permission boundaries` in `qa-verify`, `9 buckets` in `triage`, or `all 8 agents` in `verification-before-completion` creates routing/ownership drift — pinned in Task 1 (`test_quality_security_boundary_and_triage_routing`).
5. **Broken Bash syntax or missing Homebrew baseline scanners in `bin/install-dependencies`:** Adding `gitleaks` / `osv-scanner` to the multiline `for package in \` loop must preserve valid shell syntax and exact formula names — pinned in Task 1 (`test_install_dependencies_includes_security_scanners`) and Task 6 (`bash -n bin/install-dependencies`).

---

## File Structure Mapping

- **Create:**
  - `home/.config/opencode/skills/security-audit/SKILL.md` (Task 2)
  - `home/.config/opencode/agents/security.md` (Task 3)
- **Modify:**
  - `tests/test_opencode_agents_skills.py` (Task 1)
  - `home/.config/opencode/agents/quality.md` (Task 4)
  - `home/.config/opencode/skills/qa-verify/SKILL.md` (Task 4)
  - `home/.config/opencode/skills/triage/SKILL.md` (Task 4)
  - `home/.config/opencode/skills/verification-before-completion/SKILL.md` (Task 4)
  - `home/.config/opencode/agents/executive.md` (Task 5)
  - `home/.config/opencode/agents/engineer.md` (Task 5)
  - `home/.config/opencode/agents/product.md` (Task 5)
  - `home/.config/opencode/agents/support.md` (Task 5)
  - `bin/install-dependencies` (Task 6)
  - `AGENTS.md`, `README.md`, `docs/agents-and-skills.md` (Task 7)

---

### Task 1: Expand Structural Contract Tests (RED)

**Files:**
- Modify: `tests/test_opencode_agents_skills.py:15-102` and add test methods to `TestOpencodeRepositoryContracts`

**Interfaces:**
- Consumes: Existing `EXPECTED_AGENTS`, `SPECIALIST_AGENTS`, `NON_ENGINEERING_SPECIALISTS`, `WORKING_DOCUMENT_AGENTS`, `EXPECTED_SKILLS`, `AGENTS_DIR`, `SKILLS_DIR`, `REPO_ROOT`, `strip_frontmatter`, `parse_frontmatter` in `tests/test_opencode_agents_skills.py`.
- Produces: Expanded 9-agent / 21-skill constants plus three new contract test methods (`test_security_agent_and_audit_contracts`, `test_quality_security_boundary_and_triage_routing`, `test_install_dependencies_includes_security_scanners`) that pin every requirement from the spec and Review Focus.

- [ ] **Step 1: Update roster & skill constants in `tests/test_opencode_agents_skills.py`**

Add `"security"` to:
- `EXPECTED_AGENTS` (9 entries)
- `SPECIALIST_AGENTS` (8 entries)
- `NON_ENGINEERING_SPECIALISTS` (7 entries)
- `WORKING_DOCUMENT_AGENTS` (9 entries)

Add `"security-audit"` to:
- `EXPECTED_SKILLS` (21 entries)

- [ ] **Step 2: Add the three targeted contract tests to `TestOpencodeRepositoryContracts`**

```python
def test_security_agent_and_audit_contracts(self) -> None:
    agent_body = strip_frontmatter(
        (AGENTS_DIR / "security.md").read_text(encoding="utf-8")
    )
    for required_ref in (
        "skills/security-audit",
        "skills/debugging",
        "skills/verification-before-completion",
        "skills/working-document",
        "docs/security/",
    ):
        with self.subTest(agent_ref=required_ref):
            self.assertIn(required_ref, agent_body)

    # Review Focus #1 (secret redaction) & #3 (non-overlapping write scope with quality)
    self.assertRegex(agent_body.lower(), r"redact")
    self.assertRegex(agent_body.lower(), r"test suites?|application.*tests?")

    skill_text = (SKILLS_DIR / "security-audit" / "SKILL.md").read_text(
        encoding="utf-8"
    )
    skill_body = strip_frontmatter(skill_text)
    for required_token in (
        "gitleaks",
        "osv-scanner",
        "PARTIAL",
        "BLOCKED",
        "N/A",
        "NEEDS_HUMAN_DECISION",
    ):
        with self.subTest(skill_token=required_token):
            self.assertIn(required_token, skill_body)
    self.assertRegex(skill_body.lower(), r"redact")
    self.assertRegex(skill_body.lower(), r"auth.*permission|permission.*boundar")

def test_quality_security_boundary_and_triage_routing(self) -> None:
    qa_skill_body = strip_frontmatter(
        (SKILLS_DIR / "qa-verify" / "SKILL.md").read_text(encoding="utf-8")
    )
    self.assertNotIn("Auth & permission boundaries", qa_skill_body)
    self.assertIn("security-audit", qa_skill_body)

    quality_body = strip_frontmatter(
        (AGENTS_DIR / "quality.md").read_text(encoding="utf-8")
    )
    self.assertNotIn("auth/permission edges", quality_body)
    self.assertIn("`security`", quality_body)

    triage_body = strip_frontmatter(
        (SKILLS_DIR / "triage" / "SKILL.md").read_text(encoding="utf-8")
    )
    self.assertIn("10 buckets", triage_body)
    self.assertIn("8 specialist lanes", triage_body)
    self.assertIn("skills/security-audit", triage_body)
    self.assertNotIn("9 buckets", triage_body)
    self.assertNotIn("7 specialist lanes", triage_body)

    vbc_body = strip_frontmatter(
        (SKILLS_DIR / "verification-before-completion" / "SKILL.md").read_text(
            encoding="utf-8"
        )
    )
    self.assertIn("all 9 agents", vbc_body)
    self.assertIn("`security`", vbc_body)

    exec_body = strip_frontmatter(
        (AGENTS_DIR / "executive.md").read_text(encoding="utf-8")
    )
    self.assertIn("`security`", exec_body)
    self.assertIn("skills/security-audit", exec_body)

    eng_body = strip_frontmatter(
        (AGENTS_DIR / "engineer.md").read_text(encoding="utf-8")
    )
    self.assertIn("`security`", eng_body)
    self.assertIn("skills/security-audit", eng_body)

def test_install_dependencies_includes_security_scanners(self) -> None:
    install_text = (REPO_ROOT / "bin" / "install-dependencies").read_text(
        encoding="utf-8"
    )
    self.assertRegex(install_text, r"(?m)^\s*gitleaks\s*\\?$")
    self.assertRegex(install_text, r"(?m)^\s*osv-scanner\s*\\?$")
```

- [ ] **Step 3: Run tests to verify RED failure**

Run: `python3 -m unittest tests/test_opencode_agents_skills.py -v`
Expected: FAIL on roster, skill roster, `security` contract, `quality`/`triage` boundary, and `install-dependencies` assertions (`TestValidatorCatchesBreaks` still passes).

- [ ] **Step 4: Commit failing test updates (or leave staged/committed on feature branch)**

```bash
git add tests/test_opencode_agents_skills.py
git commit -m "test(opencode): add RED contract tests for security agent, security-audit skill, and baseline scanners"
```

---

### Task 2: Author `home/.config/opencode/skills/security-audit/SKILL.md`

**Files:**
- Create: `home/.config/opencode/skills/security-audit/SKILL.md`

**Interfaces:**
- Consumes: RED baseline failure findings and verbatim rationalizations provided by the orchestrator from `writing-skills` pressure testing; spec `docs/specs/2026-12-02-security-agent-design.md`.
- Produces: Single-file skill `home/.config/opencode/skills/security-audit/SKILL.md` with frontmatter `name: security-audit` and SDO `description: "Use when auditing a repository, change, or running service for secrets, dependency CVEs, auth/permission boundaries, or black-box security risks."`

- [ ] **Step 1: Verify RED baseline inputs from orchestrator**

Confirm the orchestrator-supplied RED baseline failures and verbatim rationalizations (covering secret redaction under urgency, honest `PARTIAL`/`BLOCKED` coverage when `osv-scanner` is absent/offline, and read-only boundary vs. patching app code/manifests directly).

- [ ] **Step 2: Create `home/.config/opencode/skills/security-audit/SKILL.md`**

Author a crisp, single-file OpenCode V2 skill containing:
- Exact frontmatter (`name: security-audit`, `description: "Use when auditing a repository, change, or running service for secrets, dependency CVEs, auth/permission boundaries, or black-box security risks."` — no workflow summary in `description`).
- Announcement: `"I'm using the security-audit skill to run a black-box security audit."`
- `<HARD-GATE>` block enforcing:
  1. Never echo raw secret values, tokens, credentials, or private keys in chat, reports, or files — always redact (report path/commit, line, rule/type, and masked preview/length only).
  2. Never claim "no secrets", "no CVEs", or "clean" without fresh scanner/probe execution output in the current turn — report exact coverage (`PASS` / `FAIL` / `PARTIAL` / `BLOCKED` / `N/A`) when a scanner is missing, offline, or static-only scope applies.
  3. Never edit production application source code, application tests, configs, dependency manifests/lockfiles, or `.env*` files — delegate remediation to `engineer` or prioritization/risk acceptance to `product`.
  4. Never run destructive payloads, DoS floods, or unauthorized probes against external, staging, or production systems.
- Observable-predicate rules (no hedging phrases like "when appropriate", "generally", or "try to"):
  - If a live local service/API/UI/CLI is running or launchable locally in scope → run Phase 3; if auditing a static repo/diff with no running interface in scope → mark Phase 3 `N/A (static scope)` and complete Phases 1, 2, and 4.
  - If `gitleaks` is on `PATH` → run `gitleaks detect` / `gitleaks git`; if absent → run targeted `grep` pattern scan and mark Secrets coverage `PARTIAL (fallback — gitleaks missing)`.
  - If `osv-scanner` is on `PATH` and online → run `osv-scanner scan source .` (or lockfiles); if absent/offline → try ecosystem-native auditor (`npm audit`, `pip-audit`, `cargo audit`, `govulncheck`) or `trivy fs` if present, otherwise mark CVEs `BLOCKED` with exact missing tool/error.
  - If `trivy` or `semgrep` is already on `PATH` and relevant files are in scope → run non-mutating config/SAST scan; if absent → skip without installing and mark `N/A (optional tool not installed)`.
- Four numbered phases with explicit exit gates:
  - **Phase 1: Surface & Tool Inventory**
  - **Phase 2: Automated Black-Box Scans** (Secrets, CVEs/Dependencies, Opportunistic Config/SAST)
  - **Phase 3: Live Black-Box Security Probing** (Auth & permission boundaries, HTTP/browser hardening headers/CORS/cookies, untrusted-input & non-destructive injection/traversal/leakage probes, network bind & exposed `.git`/`.env`/debug checks; read-only `skill(id: "debugging")` if boundary isolation is needed)
  - **Phase 4: Evidence-Backed Security Report & Routing** (Coverage Matrix, Severity-Ranked Findings Packets with `critical | high | medium | low | info`, category, CVE/GHSA/CWE/rule ID, location, exact repro command, redacted evidence, remediation guidance, target peer `engineer`/`product`/`quality`; persistence rule `docs/security/YYYY-MM-DD-<topic>.md` when requested or operationally valuable; `NEEDS_HUMAN_DECISION` escalation for active credential leaks/rotation, external targets, or breaking remediation trade-offs; Standardized Peer Return Contract mapping for subagent runs).
- **Red Flags** & **Common Rationalizations** tables quoting observed RED baseline excuses directly.
- Literal V2 tool directives (`skill(id: "debugging")`, `skill(id: "verification-before-completion")`, `subagent(agent: "engineer")`, `subagent(agent: "product")`, `subagent(agent: "quality")`).

- [ ] **Step 3: Run focused structural checks on `security-audit/SKILL.md`**

Run: `python3 -m unittest tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_exact_skill_roster_and_sdo_hygiene -v`
Expected: PASS (once single-file invariant and SDO frontmatter are valid; note `security-audit` is the only new skill dir).

---

### Task 3: Create `home/.config/opencode/agents/security.md`

**Files:**
- Create: `home/.config/opencode/agents/security.md`

**Interfaces:**
- Consumes: `skills/security-audit` (Task 2), `skills/debugging`, `skills/verification-before-completion`, `skills/working-document`, and V2 specialist contract from `tests/test_opencode_agents_skills.py` (modeled on `home/.config/opencode/agents/quality.md` and `home/.config/opencode/agents/support.md`).
- Produces: OpenCode V2 agent `home/.config/opencode/agents/security.md`.

- [ ] **Step 1: Create `home/.config/opencode/agents/security.md`**

Include exact frontmatter:
```yaml
---
description: Black-box security and vulnerability audit lead — scans for secrets and dependency CVEs, probes live auth/permission and exposure boundaries, and routes evidence-backed findings to engineering or product. No external dependencies.
mode: all
permissions:
  - action: subagent
    resource: executive
    effect: deny
  - action: subagent
    resource: security
    effect: deny
---
```

Include all required V2 specialist sections matching `quality.md`/`support.md`:
1. Role intro: largely black-box security & vulnerability audit lead; distinct from `engineer`/`reviewer` (white-box code review/fixes) and `quality` (functional/E2E/regression testing); built to run standalone, in parallel with `quality`, and ahead of `reviewer`.
2. `## Core Skills` table: `skills/security-audit` (primary), `skills/debugging` (read-only PoC/boundary isolation), `skills/verification-before-completion`, `skills/working-document`.
3. `## Tool Usage Instructions (CRITICAL)` with literal `skill(id: ...)` and `subagent(agent: ...)` rules plus self-contained `subagent` Security Findings Packet prompt template (`Delegation chain`, `Execution context: subagent`, redacted findings fields, Standardized Peer Return Contract).
4. `## Pre-Work (Opportunistic)` (read `AGENTS.md`, `README.md`, `docs/security/`, detect manifests/scanners, workspace `working-document` check).
5. `## Security Standards & Hard Constraints` with `<HARD-GATE>` enforcing:
   - Never patch production application source code OR application test suites (`tests/`, `e2e/`).
   - Never echo raw secrets/credentials/tokens/keys in output, reports, or commits — always redact.
   - Never claim clean/verified without fresh scanner/probe output and explicit coverage status (`PASS`/`FAIL`/`PARTIAL`/`BLOCKED`/`N/A`).
   - Never run destructive payloads or unauthorized external/staging/production probes.
6. `## Write Scope & Workspace`: behavioral write scope — off-limits: application/product source code AND its test suites (`tests/`, `e2e/`), build/CI/deploy/infra config, dependency manifests/lockfiles, database migrations, and secrets/env files (`.env*`, credentials, keys). Role-owned deliverables: security audit reports and redacted findings packets; workspace default `docs/security/` (guaranteeing zero file conflicts when running in parallel with `quality`).
7. `## Commit Discipline`: matches `NON_ENGINEERING_SPECIALISTS` contract — may commit own verified security reports and `docs/security/` files locally with explicit path staging, never staging secrets/credentials/`.env*`, respecting `AGENTS.md`, never discarding/rewriting others' work, **never push**, never **force-push**.
8. `## Interactivity & Escalation Contract`: continuous execution for clear local read-only scans & non-destructive probes; mandatory pause triggers + `Status: NEEDS_HUMAN_DECISION` rule (including active credential leaks/rotation, external/staging/production probing, breaking remediation trade-offs, external ticket creation, `git push`).
9. `## Peer Tag-In & Delegation Chain`: table (`engineer`, `product`, `quality`, `explore`), DAG anti-loop rules, Standardized Peer Return Contract.
10. `## What You Do NOT Do` + `## External Dependencies` (**Zero** OpenCode plugins; optional/baseline CLI scanners `gitleaks`, `osv-scanner`, `trivy`, `semgrep`, `curl` with graceful fallback).

- [ ] **Step 2: Run focused agent frontmatter & permission tests**

Run: `python3 -m unittest tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_agent_frontmatter_v2_only tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_agent_permissions_order_and_guardrails tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_agents_v2_tool_and_interactivity_contracts tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_non_engineering_specialists_commit_discipline_and_workspace -v`
Expected: PASS.

---

### Task 4: Remove Security Overlap from `quality`/`qa-verify` and Update `triage` & `verification-before-completion`

**Files:**
- Modify: `home/.config/opencode/agents/quality.md:70,113-119`
- Modify: `home/.config/opencode/skills/qa-verify/SKILL.md:57-63,102-108,144-156`
- Modify: `home/.config/opencode/skills/triage/SKILL.md:25-100,114,144-166`
- Modify: `home/.config/opencode/skills/verification-before-completion/SKILL.md:106-109`

**Interfaces:**
- Consumes: `security` agent ID and `skills/security-audit` skill ID (Tasks 2–3).
- Produces: Clean non-overlapping `quality`/`qa-verify` functional scope, 10-bucket `triage` routing (including `security`), and 9-agent `verification-before-completion` applicability.

- [ ] **Step 1: Update `home/.config/opencode/agents/quality.md`**

- Line 70: remove `auth/permission edges,` from `Real behavior over mocks` and add one concise sentence noting that security/authz boundary probing, secrets scanning, and CVE audits belong to `security` (`skills/security-audit`).
- Peer Tag-In table (lines 113–119): add row for `security` — `"Live probing uncovers auth/permission boundary anomalies, exposed sensitive headers/data, or suspected security vulnerabilities (`skills/security-audit`)"`.
- Update Tool Usage Instructions peer list to include `security`.

- [ ] **Step 2: Update `home/.config/opencode/skills/qa-verify/SKILL.md`**

- Phase 2 Mandatory probe categories (lines 57–63): remove item `4. **Auth & permission boundaries** ...`, renumber item 5 (`Regression checks`) to `4.`, and add a concise note: `"Security, auth/permission boundary probing, secrets detection, and CVE audits belong to \`security\` (\`skills/security-audit\`). If functional probing surfaces a suspected auth bypass or sensitive-data exposure, record the observed symptom and tag in \`security\`."`
- Phase 4 `Target Peer` & Peer Tag-In Rules & Report Format (`Suggested Next Peer`): add `security` when functional probing surfaces suspected auth/exposure/security flaws.
- Red Flags table (lines 152, 155): remove `auth,` from line 152 and `auth edges,` from line 155 so no contradictory auth-probing requirement remains.

- [ ] **Step 3: Update `home/.config/opencode/skills/triage/SKILL.md`**

- Expand `9 buckets` (`7 specialist lanes + 2 terminal outcomes`) to **`10 buckets`** (`8 specialist lanes + 2 terminal outcomes`).
- Add bucket **`8. security`** (`skills/security-audit`) before `needs-info` (renumbering `needs-info` to `9.` and `not-actionable` to `10.`):
  - Explicit Criteria: secrets/credential leak checks (`gitleaks`), dependency/CVE vulnerability audits (`osv-scanner`), auth/permission boundary testing, exposure/hardening checks, or black-box security reviews.
  - Recommended Next Step: `Tag in subagent(agent: "security") (with Delegation chain) or route to security (skills/security-audit).`
- Update `Routing Summary Table`, `The Triage Artifact` Classification row (`10 buckets`, adding `security`), `Common Rationalizations` (add row: `"Someone asked to check for leaked secrets, CVEs, or auth bypasses — send to quality or engineer"` → `"Black-box security scanning (secrets, CVEs, auth/permission boundaries, exposure) belongs to security (skills/security-audit)."`), and `Key Principles` (`10 buckets`).

- [ ] **Step 4: Update `home/.config/opencode/skills/verification-before-completion/SKILL.md`**

- Line 108: update `"Applies across all 8 agents"` to `"Applies across all 9 agents"` (`executive`, `engineer`, `analyst`, `product`, `quality`, `security`, `support`, `marketing`, `design`) and include `security scans/probes` in the inline list.

- [ ] **Step 5: Verify no V1 syntax or stale strings introduced**

Run: `grep -nE "9 buckets|7 specialist lanes|Auth & permission boundaries|auth/permission edges|all 8 agents" home/.config/opencode/agents/quality.md home/.config/opencode/skills/qa-verify/SKILL.md home/.config/opencode/skills/triage/SKILL.md home/.config/opencode/skills/verification-before-completion/SKILL.md || echo "CLEAN"`
Expected: `CLEAN` (zero matches).

---

### Task 5: Wire `security` into `executive`, `engineer`, `product`, and `support`

**Files:**
- Modify: `home/.config/opencode/agents/executive.md:1-56,90-106`
- Modify: `home/.config/opencode/agents/engineer.md:17-20,152-218,271-290`
- Modify: `home/.config/opencode/agents/product.md:21-46,113-125`
- Modify: `home/.config/opencode/agents/support.md:21-35,68-73,110-122`

**Interfaces:**
- Consumes: `security` agent ID and `skills/security-audit` skill ID (Tasks 2–3).
- Produces: Complete org-wide peer tag-in and orchestration wiring across `executive`, `engineer`, `product`, and `support`.

- [ ] **Step 1: Update `home/.config/opencode/agents/executive.md`**

- Frontmatter `description`, intro line 15, and Tool Usage Instructions line 23: add `security` alongside `quality`, `support`, `analyst`, `marketing`, `design`.
- `## Specialist Roster & Delegation` table: add `security` row (`Black-box security & vulnerability lead: secrets scanning, dependency CVE audits, live auth/permission & exposure probing, redacted findings routing` | `skills/security-audit`, `skills/debugging`, `skills/verification-before-completion`, `skills/working-document`).
- Orchestration Workflow step 2 & step 5: note that when shipping code, dependencies, configs, auth, or user-facing/exposed interfaces, `executive` dispatches `quality` and `security` **in parallel** at depth 1 (their write scopes do not overlap: `quality` owns `tests/` + `docs/quality/`, `security` owns inline/`docs/security/` reports only).

- [ ] **Step 2: Update `home/.config/opencode/agents/engineer.md`**

- Tool Usage Instructions (line 18): add `security` to the peer specialist examples (`quality`, `security`, `product`, `design`, `analyst`).
- Path C (between Phase 3 Parallel Coder Batches and Phase 4 Reviewer): add a concise trigger-based pre-review note — when changes touch security-sensitive surfaces (auth/permissions, dependencies/lockfiles, secrets/configs, external inputs, network/bind exposure, or on explicit request), `engineer` may dispatch `security` (in parallel with `quality` when applicable) via `subagent(agent: "security")` ahead of `reviewer` so security findings are resolved before final review/finisher; keep it trigger-based rather than mandatory ceremony on trivial or doc-only changes.
- `## Peer Tag-In & Delegation Chain`: add `security` to the incoming caller list (line 273) and add a `security` row to the Peer Tag-In table: `"Black-box security audit (`skills/security-audit` — secrets, dependency CVEs, auth/permission boundaries, exposure) — can run in parallel with `quality` ahead of `reviewer` on security-sensitive changes"`.

- [ ] **Step 3: Update `home/.config/opencode/agents/product.md`**

- Core Skills `triage` row: update `7 specialist lanes` → `8 specialist lanes`.
- ASCII flow diagram: add `security` to the triage fan-out and handoff peer list.
- Tool Usage Instructions peer list: add `security`.
- Peer Tag-In table: add `security` row (`"Security audit, secrets/CVE risk assessment, or auth/permission boundary verification (`skills/security-audit`) before or alongside shipping sensitive features"`).

- [ ] **Step 4: Update `home/.config/opencode/agents/support.md`**

- Core Skills `triage` row: update `7 specialist lanes` → `8 specialist lanes`.
- Tool Usage Instructions peer list: add `security`.
- Investigation & Response Discipline item 3: note routing suspected credential leaks, CVEs, auth bypasses, or security incidents to `security`.
- Peer Tag-In table: add `security` row (`"Suspected credential leaks, dependency CVEs, auth/permission bypasses, or security incidents requiring black-box audit (`skills/security-audit`)"`).

- [ ] **Step 5: Verify no stale `7 specialist` references remain in these 4 agents**

Run: `grep -nE "7 specialist" home/.config/opencode/agents/executive.md home/.config/opencode/agents/engineer.md home/.config/opencode/agents/product.md home/.config/opencode/agents/support.md || echo "CLEAN"`
Expected: `CLEAN`.

---

### Task 6: Add `gitleaks` and `osv-scanner` to `bin/install-dependencies`

**Files:**
- Modify: `bin/install-dependencies:28-42`

**Interfaces:**
- Consumes: Verified official Homebrew core formula names `gitleaks` and `osv-scanner`.
- Produces: Updated `bin/install-dependencies` installing/upgrading `gitleaks` and `osv-scanner` alongside existing base packages.

- [ ] **Step 1: Add `gitleaks` and `osv-scanner` to the Homebrew package list in `bin/install-dependencies`**

Insert `gitleaks \` after `git \` and `osv-scanner \` after `openssl \` (preserving exact indentation and trailing backslashes).

- [ ] **Step 2: Verify Bash syntax and test assertion**

Run: `bash -n bin/install-dependencies && python3 -m unittest tests.test_opencode_agents_skills.TestOpencodeRepositoryContracts.test_install_dependencies_includes_security_scanners -v`
Expected: `bash -n` exits 0 with no output; unittest PASS.

---

### Task 7: Synchronize Repository Documentation (`AGENTS.md`, `README.md`, `docs/agents-and-skills.md`)

**Files:**
- Modify: `AGENTS.md`
- Modify: `README.md`
- Modify: `docs/agents-and-skills.md`

**Interfaces:**
- Consumes: Final implemented 9 agents (`executive`, `engineer`, `analyst`, `product`, `quality`, `security`, `support`, `marketing`, `design`), 21 skills (including `security-audit`), updated `bin/install-dependencies`, and passing `tests/test_opencode_agents_skills.py`.
- Produces: Synchronized repository documentation with zero stale counts (`8 agents`, `7 specialists`, `20 skills`, `9 buckets`).

- [ ] **Step 1: Update `AGENTS.md`**

- Update counts: **9** OpenCode V2 agent configurations (8 specialists + `executive`), **21** vendored single-file skills (Discipline: 4 — `qa-verify`, `security-audit`, `growth-research`, `ux-spec`).
- Add `security.md` bullet under Opencode Agent Configuration(s) and update `executive.md` / `quality.md` descriptions.
- Update Project Structure tree (`9 agents`, `21 skills`, `security`, `security-audit`, `test_opencode_agents_skills.py` comment).
- Update `bin/install-dependencies` table row to include `gitleaks` and `osv-scanner`.
- Update Opencode Agent Architecture ASCII diagram to include `security`.

- [ ] **Step 2: Update `README.md`**

- Update Project Structure tree (`9 agents`, `21 skills`, `security.md`, `security-audit/`, `test_opencode_agents_skills.py` comment).
- Update Bootstrap `bin/install-dependencies` row (`gitleaks`, `osv-scanner`).
- Update Opencode Agent Configuration list (`9` agents, `8` specialists, add `security.md`, update `quality.md`).
- Update Local Skills section (`21` total; Discipline section becomes 4 skills adding `security-audit`; update `triage` to 10 buckets / 8 specialist lanes; update `debugging` to mention `security`; update `verification-before-completion` to all 9 agents).
- Update Opencode Agent Architecture ASCII diagram, Agent Roles table (9 agents), built-in agent note ("only the 9 custom agents"), external dependency note ("All 21 workflow skills"), and CLI usage examples (add `opencode --agent security --prompt "audit this repo for secrets, dependency CVEs, and auth/exposure issues"`).

- [ ] **Step 3: Update `docs/agents-and-skills.md`**

- Update header counts (`9 agents`, `8 specialist agents`, `21 skills`), top summary table (add `security` row; update `executive`, `engineer`, `quality`, `product`, `support` peer targets/skills), and TOC (add `security` agent and `security-audit` skill; Discipline Skills count 4).
- Add full `<a id="agent-security"></a>` section and `<a id="skill-security-audit"></a>` section matching existing section style.
- Update `<a id="agent-executive"></a>`, `<a id="agent-engineer"></a>`, `<a id="agent-quality"></a>`, `<a id="agent-product"></a>`, `<a id="agent-support"></a>`, `<a id="skill-triage"></a>` (10 buckets / 8 specialist lanes), `<a id="skill-qa-verify"></a>` (auth probing moved to `security`), `<a id="skill-verification-before-completion"></a>` (all 9 agents), and bottom summary matrix + zero-dependency footer ("All 9 agents and 21 single-file skills").

- [ ] **Step 4: Verify zero stale org counts remain in docs**

Run: `grep -nE "\b8 agents\b|\b7 specialists\b|\b7 specialist\b|\b20 skills\b|\b9 buckets\b" AGENTS.md README.md docs/agents-and-skills.md || echo "CLEAN"`
Expected: `CLEAN`.

---

## Parallel Dispatch Analysis

### Batch 1 (RED — tests + `writing-skills` RED baseline in parallel):
- **Task 1 (`coder`):** Update `tests/test_opencode_agents_skills.py` with 9-agent / 21-skill contract assertions and verify RED failure.
- **Orchestrator (`writing-skills` RED baseline):** Simultaneously dispatch fresh-context `subagent(agent: "general")` pressure scenario(s) **without** `security-audit` loaded to observe baseline failures and verbatim rationalizations (secret redaction under urgency, missing/offline scanner honesty, read-only boundary).
- *Rationale:* Zero file overlap (RED pressure probes are read-only); establishes both TDD RED tests and `writing-skills` RED baseline before any skill or agent file is written.

### Batch 2 (GREEN — 5 independent coders in parallel, depends on Batch 1):
- **Task 2 (`coder`):** Create `home/.config/opencode/skills/security-audit/SKILL.md` (using verbatim RED rationalizations from Batch 1).
- **Task 3 (`coder`):** Create `home/.config/opencode/agents/security.md`.
- **Task 4 (`coder`):** Modify `quality.md`, `qa-verify/SKILL.md`, `triage/SKILL.md`, `verification-before-completion/SKILL.md`.
- **Task 5 (`coder`):** Modify `executive.md`, `engineer.md`, `product.md`, `support.md`.
- **Task 6 (`coder`):** Modify `bin/install-dependencies`.
- *Rationale:* Completely disjoint file sets across all 5 tasks; Tasks 4 and 5 batch same-shape cross-agent/skill edits into one coder each instead of spawning 8 tiny coders. Coders do not run concurrent `git commit`; after Batch 2 completes, the orchestrator runs `python3 -m unittest discover -s tests` and `bash -n bin/install-dependencies` to verify full GREEN and commits Batch 2 cleanly.

### Batch 3 (Docs + `writing-skills` GREEN/REFACTOR verification in parallel, depends on Batch 2):
- **Task 7 (`doc-worker`):** Synchronize `AGENTS.md`, `README.md`, and `docs/agents-and-skills.md`.
- **Orchestrator (`writing-skills` GREEN & REFACTOR verification):** Simultaneously dispatch 3 fresh-context `subagent(agent: "general")` treatment reps + loophole variant reading `home/.config/opencode/skills/security-audit/SKILL.md` to verify compliance against the Batch 1 no-guidance control; if any loophole surfaces, refine Task 2 and re-verify.
- *Rationale:* Docs edit disjoint files (`AGENTS.md`, `README.md`, `docs/agents-and-skills.md`); skill pressure checks are read-only against `security-audit/SKILL.md`.

### Post-Batch Review (Phase 4):
- `reviewer` (`mode=spec-compliance`) across the full branch diff.
- `reviewer` (`mode=code-quality`) after spec-compliance passes.
