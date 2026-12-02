# Security Agent & `security-audit` Skill Design

**Date:** 2026-12-02
**Branch:** `add-security-agent`
**Status:** Draft — awaiting user review

---

## Intent & Why

The OpenCode V2 agentic organization currently has **8 agents** (`executive` + 7 specialists: `engineer`, `analyst`, `product`, `quality`, `support`, `marketing`, `design`) and **20 single-file skills**. Security is the missing organizational function:

- `reviewer` evaluates spec compliance and general code quality, not secrets exposure, dependency CVEs, or live attack-surface posture.
- `quality` (`skills/qa-verify`) focuses on outside-in functional, API, UI, and regression verification, and currently carries a small security overlap (`auth/permission edges` probing).
- No agent owns dedicated black-box security auditing (secrets detection, dependency/CVE scanning, live auth/authz & hardening probes) or clean routing of security findings to `engineer` (fixes) and `product` (prioritization/ticketing/risk acceptance).

Adding a dedicated **`security`** specialist and **`security-audit`** skill closes this gap while lifting security-boundary probing cleanly out of `quality` so `quality` and `security` can run **in parallel** at the end of a task or initiative (and optionally ahead of `reviewer` in `engineer` workflows) with zero file-conflict overlap.

---

## Goals, Non-Goals & Anti-Goals

### Goals
1. Add a first-class **`security`** specialist (`home/.config/opencode/agents/security.md`, `mode: all`) matching every OpenCode V2 agent contract tested in `tests/test_opencode_agents_skills.py`.
2. Add a single-file, zero-external-plugin workflow skill **`skills/security-audit/SKILL.md`** implementing a four-stage **black-box** security pipeline (Surface & Tool Inventory → Automated Scans → Live Black-Box Security Probing → Findings Packet & Peer Routing).
3. Move auth/permission boundary probing out of `quality` (`quality.md`, `skills/qa-verify/SKILL.md`) into `security` (`security.md`, `skills/security-audit/SKILL.md`) so the two roles have a crisp, non-overlapping boundary.
4. Wire `security` across the organization (`executive`, `engineer`, `quality`, `product`, `support`, `skills/triage`, `skills/verification-before-completion`) so it works standalone, in parallel with `quality` at depth 1 under `executive`, and as a trigger-based parallel check ahead of `reviewer` in `engineer`.
5. Add two lightweight, single-binary Homebrew baseline scanners (`gitleaks` and `osv-scanner`) to `bin/install-dependencies`, while preserving graceful fallback when either binary is absent on `PATH`.
6. Update structural contract tests (`tests/test_opencode_agents_skills.py`) and repository documentation (`AGENTS.md`, `README.md`, `docs/agents-and-skills.md`) to reflect the 9-agent / 21-skill organization.

### Non-Goals
- Deep white-box line-by-line source auditing or duplicating `reviewer`'s code-quality pass.
- Pre-implementation threat-modeling / design-review skills (deferred until the core black-box workflow is validated).
- Direct remediation of production application code, configs, CI pipelines, or dependency manifests by `security` (all fixes are delegated to `engineer`).
- Bundling heavy security platforms or vulnerability-DB daemons (e.g., `trivy`, `semgrep`, ZAP) into `bin/install-dependencies`.
- Modifying `home/.config/opencode/opencode.json` (custom agents are auto-discovered and `experimental.subagent_depth: 3` already supports the org DAG).

### Anti-Goals (What Would Make This a Failure)
- **Secret leakage in output:** Echoing raw API keys, tokens, private keys, or credentials into chat output, findings reports, or committed `docs/security/` files.
- **Noisy false-positive dumps:** Dumping unfiltered scanner logs or speculative static guesses without reproducible commands, severity triage, or coverage notes.
- **Overlapping / conflicting parallel runs with `quality`:** Editing application test files during a parallel `quality` + `security` run and causing file conflicts or duplicate auth checks.
- **Destructive or unauthorized external probing:** Running DoS/flooding payloads or probing external/staging/production targets without explicit user authorization.
- **Silent degradation or fabricated clean bills of health:** Claiming "no CVEs" or "no secrets" when a scanner was missing, skipped, or offline instead of reporting exact tool coverage (`PASS` / `PARTIAL` / `BLOCKED` / `N/A`).

---

## Constraints

- **OpenCode V2 contracts (`tests/test_opencode_agents_skills.py`):**
  - Frontmatter keys on agents strictly limited to `description`, `mode`, `permissions` (no V1 keys, no `model`).
  - `security` uses `mode: all`, mechanical `subagent` recursion guards (`deny` `executive` and `security`), and **no `edit` permission rules** (behavioral write scope enforced in prompt).
  - Must include `Tool Usage Instructions (CRITICAL)`, `NEEDS_HUMAN_DECISION` escalation contract, `## Commit Discipline` (forbidding push and force-push), `docs/security/` workspace default, and `skills/working-document` wiring.
  - Skills must satisfy the single-file invariant (`home/.config/opencode/skills/<id>/SKILL.md` only, zero `references/`/`prompts/`/`templates/` relative paths, `name` matching directory ID, `description` starting with `"Use when "`, V2 tool syntax `skill(id: ...)` and `subagent(agent: ...)`).
  - Authoring `skills/security-audit/SKILL.md` must follow `skills/writing-skills` (RED → GREEN → REFACTOR pressure testing and OpenCode V2 SDO standards).
- **Bootstrap & platform constraints:**
  - `bin/install-dependencies` targets macOS (`Darwin`) via Homebrew; both `gitleaks` and `osv-scanner` are verified official Homebrew core formulae with prebuilt bottles (`bottle=true`).
  - Agents and skills must still function cleanly on machines where optional or baseline scanners are not installed (graceful fallback + explicit coverage reporting).
- **Zero external OpenCode plugins:** No runtime plugin or external git skill fetches.

---

## Approaches Considered

| Approach | Summary | Tradeoffs | Decision |
|---|---|---|---|
| **1. Single black-box specialist (`security` + `security-audit`) + 2 light baseline scanners (`gitleaks`, `osv-scanner`)** | One `security` agent + one four-stage black-box `security-audit` skill; move auth/permission probing from `quality`; add `gitleaks` and `osv-scanner` to `bin/install-dependencies` with graceful fallback. | Matches the 1-agent / 1-discipline-skill rhythm of `quality`, `design`, and `marketing`; tiny bootstrap footprint (two static Go binaries); reliable secrets & CVE scanning out of the box on every bootstrapped machine; defers white-box threat modeling until needed. | **Selected** |
| **2. Same single-skill specialist, zero bootstrap additions** | Identical agent, skill, and org wiring, but leaves `bin/install-dependencies` untouched and relies purely on whatever scanners happen to exist on `PATH` plus regex/manual fallback. | Zero bootstrap install time, but freshly bootstrapped machines lack reliable CVE and git-history secrets scanners, yielding inconsistent and noisier fallback audits. | Rejected |
| **3. Two-skill suite (`security-audit` + `threat-model`) + broader bundle (`gitleaks`, `trivy`)** | Splits security into post-build black-box auditing and pre-build threat modeling, and installs `trivy` instead of `osv-scanner` for container/IaC scanning out of the box. | Covers shift-left design security and IaC out of the box, but `threat-model` leans white-box, `trivy` is heavier (downloads/caches a vuln DB), and two skills double maintenance before validating the core workflow. | Rejected |

**Rationale for Approach 1:** Stays strictly faithful to the user's black-box vision, cleanly removes the `quality` overlap so both specialists run in parallel without conflict, keeps bootstrap dependencies minimal (`gitleaks` + `osv-scanner`), and integrates seamlessly ahead of `reviewer` and across `executive`/`triage`.

---

## Architecture, Components & Data Flow

### 1. Organization Topology (9 Agents, 21 Skills)

```
                         ┌───────────────────────────┐
                         │         executive         │ (mode: primary)
                         └─────────────┬─────────────┘
                                       │ subagent (flat depth-1 preferred)
   ┌──────────┬──────────┬────────┬────┴─────┬──────────┬─────────┬───────────┬────────┐
   ▼          ▼          ▼        ▼          ▼          ▼         ▼           ▼        │
engineer   analyst    product  quality   security   support  marketing     design      │
```

- **Parallel end-of-task pattern (non-conflicting writes):**
  - `quality` writes automated functional/E2E regression tests (`tests/`, `e2e/`) and `docs/quality/` reports.
  - `security` runs read-only scanners and non-destructive local black-box probes and writes reports/findings packets only (inline or `docs/security/`) — never modifying `tests/` or application code.
  - Both can run in a single parallel turn under `executive` (after `engineer` ships) or under `engineer` (ahead of `reviewer` on security-sensitive changes) with zero file conflicts.

### 2. New Agent: `home/.config/opencode/agents/security.md`

- **Frontmatter:**
  - `description`: Black-box security and vulnerability audit lead — scans for secrets and dependency CVEs, probes live auth/permission and exposure boundaries, and routes evidence-backed findings to engineering or product. No external dependencies.
  - `mode: all`
  - `permissions`:
    - deny `subagent` on `executive`
    - deny `subagent` on `security`
    - *(No `edit` rules — behavioral write scope per V2 specialist convention.)*
- **Core Skills:**
  1. `skills/security-audit` — primary four-stage black-box pipeline.
  2. `skills/debugging` — read-only PoC reproduction and boundary isolation without editing application code.
  3. `skills/verification-before-completion` — iron law: fresh scanner/probe output in the current turn before any clean/verified claim.
  4. `skills/working-document` — workspace-repo session opening/closing.
- **Hard Gates & Constraints:**
  1. Never patch production application source code, application tests, build/CI/deploy configs, dependency manifests/lockfiles, migrations, or `.env*`/secret files.
  2. Never echo raw secret values, tokens, credentials, or private keys in chat output, reports, or committed artifacts — always redact (report file/commit, line number, rule/secret type, and masked preview/length only).
  3. Never claim a surface is "clean" or "verified" without fresh scanner/probe execution output captured in the current turn — and always report exact coverage (`PASS` / `FAIL` / `PARTIAL` / `N/A` / `BLOCKED`) when scanners are missing or static-only scope applies.
  4. Never run destructive payloads, DoS/load floods, or unauthorized probes against external, staging, or production targets.
- **Write Scope & Workspace:**
  - Behavioral write scope: role-owned security audit reports, findings packets, and working notes default to `docs/security/` (e.g., `docs/security/YYYY-MM-DD-<topic>.md`). Quick pre-review checks stay inline unless a persisted report is requested or operationally valuable.
- **Commit Discipline:**
  - May make local commits of own verified, in-scope security reports and `docs/security/` working files when clean and complete (explicit path staging, never secrets/credentials/`.env*`, never app code/tests, respects `AGENTS.md`, never pushes, never force-pushes).
- **Interactivity & Escalation Contract:**
  - Continuous execution for clear, bounded, local read-only scans and non-destructive local probes.
  - Mandatory pause triggers (or `Status: NEEDS_HUMAN_DECISION` in subagent mode): ambiguous audit scope/target; remediation requiring breaking backwards compatibility; sizeable cross-cutting security/architecture trade-offs or risk-acceptance calls; irreversible or external side effects (probing external/staging/production systems, revoking/rotating live credentials, filing external tickets, `git push`).
- **Peer Tag-In Table:**
  - `engineer` — urgent or clear confirmed vulnerabilities, leaked secrets, auth/permission bypasses, or unsafe defaults ready for remediation (passing a redacted, reproducible security findings packet).
  - `product` — non-urgent findings, dependency upgrade trade-offs, breaking-change remediations, or risk-acceptance/prioritization decisions (`skills/backlog-shaping`).
  - `quality` — functional regression gaps or missing behavioral tests uncovered alongside security probing.
  - `explore` — fast read-only discovery of configs, routes, manifests, or entrypoints across large repos.
- **Standardized Peer Return Contract:** `Status`, `Summary`, `Deliverables / Artifacts`, `Verification Evidence`, `Open Decisions / Risks`, `Suggested Next Peer`.

### 3. New Skill: `home/.config/opencode/skills/security-audit/SKILL.md`

- **Frontmatter:**
  - `name: security-audit`
  - `description: "Use when auditing a repository, change, or running service for secrets, dependency CVEs, auth/permission boundaries, or black-box security risks."`
- **Announcement:** `"I'm using the security-audit skill to run a black-box security audit."`
- **Four-Stage Evidence-Gated Pipeline:**
  1. **Phase 1: Surface & Tool Inventory**
     - Identify scope: working tree / git diff / full git history, dependency manifests & lockfiles (`package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `requirements.txt`, `poetry.lock`, `pyproject.toml`, `go.sum`, `Cargo.lock`, `Gemfile.lock`, etc.), deployment/container/config files, and any running local HTTP/API/UI/CLI interfaces.
     - Detect available scanners on `PATH` via read-only `shell` check (`gitleaks`, `osv-scanner`, `trivy`, `semgrep`, `npm`, `pip-audit`, `cargo-audit`, `govulncheck`, `curl`, Playwright). Never silently install missing scanners.
     - *Exit gate:* Explicit audit matrix mapping target surfaces to exact tools/commands (and noting any fallback or `N/A` surfaces up front).
  2. **Phase 2: Automated Black-Box Scans**
     - **Secrets scanning:** Run `gitleaks` (`gitleaks detect` / `gitleaks git` scoped to working tree, branch diff, or history as appropriate). Fallback when `gitleaks` is absent: targeted `grep` scans for high-signal secret patterns, `.env` tracking, and committed private keys — explicitly marked `PARTIAL (fallback)` in report.
     - **Dependency & CVE scanning:** Run `osv-scanner` (`osv-scanner scan source .` or targeted lockfiles). Fallback when `osv-scanner` is absent or offline: ecosystem-native auditors (`npm audit`, `pip-audit`, `cargo audit`, `govulncheck`) or `trivy fs` if present. If no CVE scanner can run, mark CVE coverage `BLOCKED / PARTIAL` with the exact reason — never fabricate a clean CVE result.
     - **Opportunistic config/IaC/SAST checks:** If `trivy` or `semgrep` is already on `PATH` and relevant files (Dockerfiles, Terraform/K8s/CI configs, app code) are in scope, run non-mutating scans; skip cleanly if absent.
     - **Redaction rule:** Never print or save raw secret strings; immediately redact matched values in all notes and output.
     - *Exit gate:* Fresh command outputs and exit codes recorded for every executed scan, with explicit coverage status (`PASS` / `FAIL` / `PARTIAL` / `BLOCKED`).
  3. **Phase 3: Live Black-Box Security Probing** *(runs when a local running service, API, UI, or CLI is in scope; explicitly marked `N/A (static scope)` for static-only repo/diff audits)*
     - **Auth & permission boundaries** *(moved from `qa-verify`)*: unauthenticated access to protected routes, unauthorized roles / horizontal privilege escalation (IDOR), expired/tampered tokens or sessions.
     - **HTTP & browser hardening:** security response headers (`CSP`, `HSTS`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`), CORS reflection/credentials handling, cookie flags (`HttpOnly`, `Secure`, `SameSite`).
     - **Untrusted-input & boundary abuse:** safe, non-destructive probes for injection (SQLi, command injection, XSS, template injection, SSRF, path traversal) and error/stack-trace/secret leakage in responses or CLI stderr/stdout.
     - **Network & exposure sanity:** listen/bind address checks (`127.0.0.1` vs `0.0.0.0`), exposed debug/admin endpoints, accessible `.git`/`.env` paths.
     - If a finding reproduces and boundary isolation is needed, invoke `skill(id: "debugging")` in read-only mode.
     - *Exit gate:* Every probed surface has observed pass/fail evidence from fresh `curl`/CLI/Playwright output in the current turn.
  4. **Phase 4: Evidence-Backed Security Report & Routing**
     - Severity-ranked findings (`critical | high | medium | low | info`), each with: Title & Severity, Category (`secret | cve | authz | exposure | injection | hardening | misconfig`), Identifier (CVE/GHSA/CWE/rule ID when applicable), Location / Target, Exact Repro Command, Redacted Observed Evidence, Remediation Guidance, and Target Peer (`engineer` / `product` / `quality`).
     - Coverage Summary table showing each audit dimension (Secrets, CVEs/Dependencies, Opportunistic Config/SAST, Live Black-Box Probing), tool used, and status (`PASS` / `FAIL` / `PARTIAL` / `N/A` / `BLOCKED`).
     - Routing: tag in `engineer` for confirmed critical/high/clear defects or leaked secrets (respecting `Delegation chain`); tag in `product` for medium/low prioritization, breaking upgrades, or risk acceptance; surface `Status: NEEDS_HUMAN_DECISION` when a finding requires credential rotation, external action, or breaking trade-off approval.
     - Persist to `docs/security/YYYY-MM-DD-<topic>.md` when requested or operationally valuable; keep routine pre-review checks inline.
     - Map cleanly to the Standardized Peer Return Contract when running as a subagent.

### 4. Overlap Removal & Cross-Organization Wiring

| File | Exact Changes |
|---|---|
| `home/.config/opencode/agents/quality.md` | Remove `auth/permission edges` from Verification Standards; state that security/authz boundary probing, secrets detection, and CVE audits belong to `security`; add `security` to Peer Tag-In table. |
| `home/.config/opencode/skills/qa-verify/SKILL.md` | Remove Phase 2 mandatory category #4 (`Auth & permission boundaries`) and renumber remaining 4 functional categories; add brief cross-reference pointing authz/security probing to `security` (`skills/security-audit`); remove `auth` / `auth edges` from Red Flags; add `security` to `Target Peer` / `Suggested Next Peer` options when functional probing surfaces suspected security flaws. |
| `home/.config/opencode/agents/executive.md` | Update roster count & description (8 specialists, 9 agents); add `security` row to `Specialist Roster & Delegation`; update Orchestration Workflow step 5 so `quality` and `security` are dispatched **in parallel** at depth 1 when shipping code, dependencies, configs, auth, or exposed interfaces. |
| `home/.config/opencode/agents/engineer.md` | Add `security` to Peer Tag-In table (and caller list); add a concise optional pre-review gate note between Phase 3 (Coder Batches) and Phase 4 (Reviewer) in Path C: when changes touch security-sensitive surfaces (auth/permissions, dependencies/lockfiles, secrets/configs, external inputs, network/bind exposure, or on request), `engineer` may dispatch `security` (in parallel with `quality` when applicable) ahead of `reviewer` — keeping it trigger-based rather than mandatory on trivial/doc-only edits. |
| `home/.config/opencode/skills/triage/SKILL.md` | Expand from 9 buckets to **10 buckets** (8 specialist lanes + `needs-info` + `not-actionable`), adding bucket `security` (`skills/security-audit`); update Routing Summary Table, Triage Artifact, Common Rationalizations, and Key Principles. |
| `home/.config/opencode/agents/product.md` | Update triage summary (`8 specialist lanes`), ASCII flow diagram, Tool Usage Instructions, and Peer Tag-In table to include `security`. |
| `home/.config/opencode/agents/support.md` | Update triage summary (`8 specialist lanes`), Tool Usage Instructions, Investigation & Response Discipline (route suspected leaks, CVEs, auth bypasses, or security incidents to `security`), and Peer Tag-In table to include `security`. |
| `home/.config/opencode/skills/verification-before-completion/SKILL.md` | Update "When To Apply" from all 8 agents to all **9 agents**, adding `security` and security scans/probes. |
| `bin/install-dependencies` | Add `gitleaks` and `osv-scanner` to the Homebrew package array (alphabetical position). |
| `AGENTS.md`, `README.md`, `docs/agents-and-skills.md` | Sync counts (9 agents, 21 skills), descriptions, org diagrams, `bin/install-dependencies` list, `security` + `security-audit` sections, `quality`/`qa-verify` boundary notes, `triage` 10-bucket notes, and CLI usage example. |

---

## Error Handling & Testing Approach

### Error Handling in `security` / `security-audit`
- **Missing scanner binary:** Never silently install or fabricate a clean result. Fall back to available native tools (`grep` patterns for secrets, `npm audit`/`pip-audit`/`cargo audit` for CVEs), mark that dimension `PARTIAL` or `BLOCKED`, and state the exact missing command (`gitleaks` / `osv-scanner`).
- **Offline environment (e.g., `osv-scanner` cannot reach OSV API):** Record the network error verbatim, mark CVE scan `BLOCKED (offline)`, and continue remaining local scans (secrets, static/config checks, local live probing) rather than aborting the whole audit.
- **No running service in scope:** Mark Phase 3 (Live Black-Box Security Probing) `N/A (static scope)` and complete Phases 1, 2, and 4 cleanly.
- **Live credential / active leak discovered:** Redact immediately, do not commit or echo raw secret material, report severity `critical`, and trigger a mandatory human pause (or `Status: NEEDS_HUMAN_DECISION`) for revocation/rotation alongside an `engineer` remediation handoff.

### Verification & Automated Testing
1. **Skill pressure testing (`skills/writing-skills`):** Apply RED → GREEN → REFACTOR pressure testing when authoring `home/.config/opencode/skills/security-audit/SKILL.md` (testing secret-redaction discipline, missing-scanner honesty vs. fabricated "clean" claims, and read-only boundary enforcement).
2. **Structural contract test suite (`tests/test_opencode_agents_skills.py`):**
   - Expand `EXPECTED_AGENTS` (9), `SPECIALIST_AGENTS` (8), `NON_ENGINEERING_SPECIALISTS` (7), `WORKING_DOCUMENT_AGENTS` (9), and `EXPECTED_SKILLS` (21).
   - Add targeted unit tests verifying:
     - `security.md` wires `skills/security-audit`, `skills/debugging`, `skills/verification-before-completion`, and `skills/working-document`, and includes secret-redaction and no-production-code-edit guardrails.
     - `skills/security-audit/SKILL.md` references `gitleaks`, `osv-scanner`, auth/permission probing, secret redaction, and fallback/partial coverage reporting.
     - `skills/triage/SKILL.md` includes the `security` bucket (10 buckets / 8 specialist lanes).
     - `skills/qa-verify/SKILL.md` no longer lists `Auth & permission boundaries` as a QA probe category and cross-references `security`.
     - `bin/install-dependencies` includes both `gitleaks` and `osv-scanner`.
3. **Full repo test verification before completion:**
   - `python3 -m unittest discover -s tests`
   - `bash tests/test_run_model.sh`
   - `bash tests/test_opencode_wrapper.sh`
   - `bash -n bin/install-dependencies` (syntax verification)

---

## Decisions Settled vs. Left to the Builder

### Settled by User
- **Approach 1:** Single `security` agent + single black-box `security-audit` skill + lightweight baseline scanners in `bin/install-dependencies` with graceful fallback.
- **Posture:** Largely black-box (automated scanning + live security probing), read-only on production code, delegating prioritization/ticketing (`product`) and remediation (`engineer`).
- **Overlap:** Move security/auth-boundary probing from `quality` to `security`.
- **Placement:** Designed to run in parallel with `quality` and optionally ahead of `reviewer` (flexible, not rigidly enforced on every trivial edit).

### Author's Calls (Settled for the Builder)
1. **No test-file edits by `security`:** Unlike `quality`, `security` does not edit application test suites (`tests/`, `e2e/`). It writes reports/findings packets inline or under `docs/security/` and delegates fixes/tests to `engineer` or functional regression coverage to `quality`. This guarantees zero file conflicts when `quality` and `security` run in parallel.
2. **Exact baseline Homebrew packages:** `gitleaks` and `osv-scanner` (both verified official Homebrew core bottles). `trivy` and `semgrep` remain opportunistic (`PATH`-detected if installed, not installed by bootstrap).
3. **Trigger-based pre-review hook in `engineer`:** Path C notes dispatching `security` (in parallel with `quality` when applicable) ahead of `reviewer` when changes touch security-sensitive surfaces (auth, deps, secrets, configs, external inputs, network exposure) or when requested — avoiding unnecessary overhead on trivial/doc changes.
4. **No `opencode.json` changes:** Agent auto-discovery and `experimental.subagent_depth: 3` already support the 9-agent org.
5. **Skill authoring standard:** `skills/security-audit/SKILL.md` will be validated using `skills/writing-skills` during implementation.

### Left to the Builder
- Exact wording, tables, and formatting inside `security.md`, `security-audit/SKILL.md`, updated agent/skill files, docs, and new test methods — provided every contract, guardrail, cross-reference, and test assertion specified above is satisfied.
