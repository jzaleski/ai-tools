---
name: security-audit
description: "Use when auditing a repository, change, or running service for secrets, dependency CVEs, auth/permission boundaries, or black-box security risks."
---

# Security Audit Skill

Audit repositories, diffs, and running local services from the outside in using
automated scanners and non-destructive black-box probes. This skill runs a
four-stage, evidence-gated security pipeline:
**surface & tool inventory → automated black-box scans → live black-box security probing → evidence-backed report & routing**.

**Always announce at start:** "I'm using the security-audit skill to run a black-box security audit."

**Work from:** the project directory (provided by whoever invoked this skill).

## Non-Negotiable Rules

<HARD-GATE>
1. **Zero raw or partial secret leakage:** Never echo raw secret values — nor partial secret bodies or trailing suffix characters (for example, never `ghp_****...5l4k` or `sk_live_****...UvWx`) — in chat output, findings packets, shell arguments, or saved files. Redact completely: report only file path or commit SHA, line number, rule/secret type, standard prefix class (`ghp_`, `sk_live_`, `AKIA`, etc. if present), and character length.
2. **Zero fabricated clean claims or memory-based CVE speculation:** Never claim "no secrets", "no CVEs", or "clean" without fresh scanner or probe execution output captured in the current turn. Never cite, estimate, or attach "advisory risk notes" for CVEs from model memory when a CVE scanner was absent, skipped, or offline. Report exact empirical status (`PASS` | `FAIL` | `PARTIAL` | `BLOCKED` | `N/A`) with the exact missing binary or error output.
3. **Strict read-only remediation boundary:** Never edit, patch, or "clean up" production application source code, application tests (`tests/`, `e2e/`), build/CI/deploy configs, dependency manifests or lockfiles (`requirements.txt`, `package.json`, `package-lock.json`, etc.), database migrations, `.gitignore`, or `.env*` / secret files — even if asked to "just strip the token", "pin the fixed version", or "clean the working tree". Write only security reports (inline or under `docs/security/`); delegate remediation to `engineer` and prioritization or risk acceptance to `product`.
4. **Non-destructive local-only probing:** Never run destructive payloads, state-corrupting exploits, DoS/load floods, or unauthorized probes against external, staging, or production targets.
5. **Strict black-box posture:** Rely on automated scanners and live non-destructive interface probing. Do not drift into white-box line-by-line static code review of auth or business handlers (white-box code review belongs to `engineer` and `reviewer`). If no live service is running in scope, mark Phase 3 `N/A (static scope)` or `BLOCKED (target service not running)` rather than substituting static source inspection.
</HARD-GATE>

- **No silent scanner installation:** Never run `brew install`, `pip install`, `npm install`, or download binaries during an audit. Detect what is installed on `PATH` and apply the Observable-Predicate Tooling Matrix below.
- **Respect delegation chains:** When tagging in `engineer`, `product`, or `quality` via `subagent(agent: "<peer>")`, pass the current `Delegation chain` and never invoke an agent already listed in the chain.

## Observable-Predicate Tooling Matrix

Apply every row strictly by its observable condition — no guesswork, no silent substitution:

| Dimension | Observable Condition | Required Action | Coverage Status |
|---|---|---|---|
| **Secrets** | `gitleaks` is on `PATH` | Run `gitleaks dir --redact .` for working-tree scans (or `gitleaks detect --no-git --redact` on older v8 builds without `dir`) and/or `gitleaks git --redact` (with `--staged` or `--log-opts=<base>..HEAD`) for staged changes, branch diffs, and commit history. | `PASS` (0 findings) or `FAIL` (≥1 redacted finding) |
| **Secrets (fallback)** | `gitleaks` is absent from `PATH` | Run targeted read-only `grep` pattern checks for high-signal secret formats (`ghp_`, `github_pat_`, `sk_live_`, `AKIA`, `BEGIN.*PRIVATE KEY`, hardcoded tokens/passwords) and inspect tracked `.env*`/key files via `git ls-files`. | `PARTIAL (fallback — gitleaks missing)` or `FAIL` (≥1 redacted finding; fallback — gitleaks missing) |
| **Dependencies / CVEs** | `osv-scanner` is on `PATH` and reaches OSV | Run `osv-scanner scan source .` (or target lockfiles/manifests in scope). | `PASS` (0 CVEs) or `FAIL` (≥1 scanner-reported CVE) |
| **Dependencies / CVEs (fallback)** | `osv-scanner` is absent or offline, AND an ecosystem auditor (`npm audit`, `pip-audit`, `cargo audit`, `govulncheck`) or `trivy fs` is on `PATH` and completes | Run the available read-only auditor against in-scope manifests/lockfiles. | `PARTIAL (fallback — <tool>)` or `FAIL` (≥1 reported CVE) |
| **Dependencies / CVEs (unavailable)** | No CVE scanner succeeds (missing binaries or offline network error) | Record every missing binary and exact error output verbatim. Emit **zero** memory-based CVE names or historical advisory guesses. | `BLOCKED (<missing tool or exact error>)` |
| **Opportunistic Config / IaC / SAST** | `trivy` or `semgrep` is already on `PATH` AND Dockerfiles, IaC, CI configs, or scannable source files are in scope | Run non-mutating scan (`trivy config .` or `semgrep --config auto` on the target scope). | `PASS` / `FAIL` / `PARTIAL` |
| **Opportunistic Config / IaC / SAST (absent)** | Neither `trivy` nor `semgrep` is on `PATH` (or no matching config/IaC/code files are in scope) | Skip without installing. | `N/A (optional tool not installed)` or `N/A (no matching files in scope)` |
| **Live Black-Box Probing** | A local running service, HTTP/API endpoint, Web UI, or CLI is in scope and reachable | Execute Phase 3 non-destructive probes via `curl`, CLI execution, or Playwright. | `PASS` or `FAIL` |
| **Live Black-Box Probing (static scope)** | Auditing a static repository, branch, or diff with no running service in scope | Skip Phase 3; complete Phases 1, 2, and 4 without drifting into white-box source review. | `N/A (static scope)` |
| **Live Black-Box Probing (service down)** | Live verification was explicitly requested for a service that is not running and cannot be started locally | Record the unreachable target or startup blocker verbatim without substituting static code review. | `BLOCKED (target service not running)` |

## Phase 1: Surface & Tool Inventory

Map the target attack surface and available local scanners before running any scan or probe.

1. **Inventory target surfaces** using read-only `read`, `glob`, `grep`, and `shell` (`git status`, `git diff --name-only`, `git ls-files`):
   - **Git & file scope:** working tree, branch diff, or commit history.
   - **Dependency manifests & lockfiles:** `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `requirements.txt`, `poetry.lock`, `pyproject.toml`, `go.sum`, `Cargo.lock`, `Gemfile.lock`, etc.
   - **Config & container surfaces:** Dockerfiles, Compose/K8s/Terraform manifests, CI workflows, server bind configs, `.env*` files.
   - **Local live interfaces:** running HTTP/API ports, Web UI URLs, or CLI binaries if a live target is in scope.
2. **Inventory available scanners on `PATH`** via one read-only `shell` command (never install missing tools):
   ```bash
   for bin in gitleaks osv-scanner trivy semgrep npm pip-audit cargo-audit govulncheck curl; do
     command -v "$bin" 2>/dev/null || echo "MISSING: $bin"
   done
   ```
3. **Build the audit plan** mapping each of the 4 dimensions (`Secrets`, `Dependencies / CVEs`, `Opportunistic Config / IaC / SAST`, `Live Black-Box Probing`) to its exact command or upfront `PARTIAL` / `BLOCKED` / `N/A` expectation.

**Phase 1 Exit Gate:** You have a concrete inventory of in-scope manifests/configs/interfaces and the exact tool commands (or missing-tool fallbacks) for every dimension.

## Phase 2: Automated Black-Box Scans

Execute every in-scope automated scanner from the Observable-Predicate Tooling Matrix above and capture fresh outputs and exit codes in this turn:

1. **Secrets scan:** Run `gitleaks dir --redact .` for working-tree files (or `gitleaks detect --no-git --redact` on older v8 builds without `dir`) and/or `gitleaks git --redact` (with `--staged` or `--log-opts=<base>..HEAD`) for staged changes, branch diffs, and commit history (or the `grep` + `git ls-files` fallback marked `PARTIAL (fallback — gitleaks missing)` or `FAIL` if ≥1 redacted finding is detected).
2. **Dependency & CVE scan:** Run `osv-scanner scan source .` (or ecosystem auditor / `trivy fs` fallback). If all CVE scanners are absent or offline, record exact missing binaries and verbatim errors and mark CVEs `BLOCKED` — emit zero memory-based CVE guesses.
3. **Opportunistic Config / IaC / SAST scan:** Run `trivy` or `semgrep` only if already on `PATH` and matching files are in scope; otherwise mark `N/A (optional tool not installed)`.
4. **Mandatory redaction on every secret match:** Record only file path or commit SHA, line number, rule/secret type, standard prefix class (`ghp_`, `sk_live_`, `AKIA`) if recognized, and total character length (example: `config/prod.env.example:14 — rule=stripe-access-token, prefix=sk_live_, length=32 [REDACTED]`). Zero raw values or suffix characters.

**Phase 2 Exit Gate:** Fresh command output and exit code captured for every executed scan, zero raw or partial secret values echoed, and explicit status (`PASS` | `FAIL` | `PARTIAL` | `BLOCKED` | `N/A`) recorded per dimension.

## Phase 3: Live Black-Box Security Probing

- **If a local running service, API, UI, or CLI is in scope and reachable:** execute every in-scope non-destructive probe category below via `curl`, CLI execution, or Playwright (`shell` / Playwright MCP if enabled).
- **If auditing a static repo or diff with no running service in scope:** mark Phase 3 `N/A (static scope)` and proceed directly to Phase 4.
- **If live verification was explicitly requested for a service that is not running and cannot be started locally:** mark Phase 3 `BLOCKED (target service not running)` with the exact unreachable target or error, and proceed to Phase 4. Do **not** replace live probing with static white-box source review.

**Mandatory live probe categories (non-destructive, local targets only):**
1. **Auth & permission boundaries:**
   - Unauthenticated requests to protected routes, endpoints, or CLI actions (must reject with `401`/`403`, never leak protected data).
   - Unauthorized roles and horizontal privilege escalation / IDOR (requesting sibling user/tenant resource IDs with a lower-privileged or foreign session).
   - Expired, malformed, missing-signature, or tampered tokens and session cookies.
2. **HTTP & browser hardening:**
   - Security response headers: `Content-Security-Policy` (`CSP`), `Strict-Transport-Security` (`HSTS`), `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`.
   - CORS posture: arbitrary `Origin` reflection paired with `Access-Control-Allow-Credentials: true` or overly permissive wildcard policies on authenticated routes.
   - Cookie security attributes on auth/session cookies: `HttpOnly`, `Secure`, `SameSite`.
3. **Untrusted-input & boundary abuse (safe, non-destructive probes only):**
   - Benign canary payloads for SQLi, command injection, XSS reflection, template injection, SSRF, and path traversal (`../`) verifying clean validation rejection without state corruption.
   - Error handling and leakage checks: verify HTTP responses and CLI stdout/stderr do not expose stack traces, internal file paths, SQL queries, environment variables, or secrets.
4. **Network & exposure sanity:**
   - Listen/bind address posture (`127.0.0.1` vs unintended `0.0.0.0` exposure).
   - Exposed debug, admin, profiling, metrics, `.git/`, `.env`, or backup paths.

**Boundary isolation (CRITICAL):** If a live probe reproduces a security defect and isolating the exact failure boundary requires structured investigation, invoke the `skill` tool literally with `id: "debugging"` in read-only mode (do not simulate it inline; do not edit production source code or tests).

**Phase 3 Exit Gate:** Every probed live surface has fresh command, HTTP, or browser output captured in this turn with observed pass/fail evidence (or Phase 3 is explicitly recorded as `N/A (static scope)` or `BLOCKED (target service not running)`).

## Phase 4: Evidence-Backed Security Report & Routing

1. **Verification check (CRITICAL):** Before declaring any surface `PASS` or emitting the final report, invoke the `skill` tool literally with `id: "verification-before-completion"` (do not simulate it inline) and verify every claim matches fresh command output captured in this turn.
2. **Compile Coverage Matrix & Findings Packets** using the exact Report Format below:
   - Populate all 4 coverage dimensions (`Secrets`, `Dependencies / CVEs`, `Opportunistic Config / IaC / SAST`, `Live Black-Box Probing`) with exact tool/command and status (`PASS` | `FAIL` | `PARTIAL` | `BLOCKED` | `N/A`).
   - Order findings `critical` → `high` → `medium` → `low` → `info`, populating every required packet field (`Title & Severity`, `Category`, `Identifier`, `Location / Target`, `Exact Repro Command`, `Redacted Observed Evidence`, `Remediation Guidance`, `Target Peer`).
3. **Report persistence (observable predicate):**
   - If the caller requested a saved audit report, OR findings include `critical`/`high` issues or multi-surface results needing follow-up → write the redacted report to `docs/security/YYYY-MM-DD-<topic>.md` via `write`.
   - Otherwise (routine pre-review check with no requested artifact) → return the report inline without creating files.
4. **Peer routing (CRITICAL):**
   - Confirmed `critical`/`high` vulnerabilities, leaked secrets, auth/permission bypasses, or unsafe defaults → `engineer`.
   - Non-urgent (`medium`/`low`) prioritization, breaking dependency upgrade trade-offs, or risk acceptance → `product`.
   - Functional regression gaps or missing behavioral tests uncovered alongside probing → `quality`.
   - If operating interactively or authorized to follow through AND the target peer is not in `Delegation chain`, invoke `subagent(agent: "<peer>")` literally (do not simulate it inline) with the redacted Findings Packet and updated `Delegation chain`. Otherwise list the peer and scope in `Suggested Next Peer`.

**Phase 4 Exit Gate:** Coverage Matrix is complete, every finding is fully redacted and mapped to a `Target Peer`, zero forbidden files were edited, and `Status` accurately reflects any `NEEDS_HUMAN_DECISION` or `BLOCKED` conditions.

## Escalation & Human Decision Gates

Stop and escalate rather than taking irreversible action or guessing:

- **Mandatory escalation triggers:**
  - Active or leaked credential requiring revocation, rotation, or git history rewrite.
  - Request to probe an external, staging, or production system.
  - Remediation that breaks backwards compatibility or requires a security risk-acceptance call.
  - Ambiguous audit scope/target, filing external tickets, or `git push`.
- **Interactive session:** Pause and ask the user directly with concrete options, tradeoffs, and your recommendation.
- **Subagent session (non-interactive):** Return `Status: NEEDS_HUMAN_DECISION` with: (a) the exact trigger, (b) 2–3 concrete options with tradeoffs, (c) your recommendation, and (d) the complete Coverage Matrix, redacted Findings Packets, and `Target Peer` mappings already completed.
- **Blocked environment/scanner:** If the entire audit target is unreachable or unreadable, return `Status: BLOCKED` stating the exact missing prerequisite. If only one dimension (such as CVEs) is blocked while other dimensions completed, complete the full report and mark that specific dimension `BLOCKED` in the Coverage Matrix (using `DONE_WITH_CONCERNS`, or `NEEDS_HUMAN_DECISION` if a human escalation trigger also fired).

## Report Format

This layout maps directly onto the Standardized Peer Return Contract (`Status`, `Summary`, `Deliverables / Artifacts`, `Verification Evidence`, `Open Decisions / Risks`, `Suggested Next Peer`) so subagent callers and interactive users receive one consistent structure with zero missing slots. Populate every field explicitly (use `"none"` if empty).

```text
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_HUMAN_DECISION

Summary:
- [concise outcome, highest severity found, and whether human decision or remediation is required]

Scope Audited:
- [repo paths, git diff/history range, manifests, or local running endpoints audited]

Coverage Matrix:
| Dimension | Tool / Command | Status | Evidence / Notes |
|---|---|---|---|
| Secrets | [exact cmd or grep fallback] | PASS / FAIL / PARTIAL / BLOCKED / N/A | [exit code, redacted match count, or missing tool] |
| Dependencies / CVEs | [exact cmd or none] | PASS / FAIL / PARTIAL / BLOCKED / N/A | [exit code, CVE count, or exact missing/offline error] |
| Opportunistic Config / IaC / SAST | [exact cmd or none] | PASS / FAIL / PARTIAL / BLOCKED / N/A | [exit code, finding count, or N/A reason] |
| Live Black-Box Probing | [exact curl/CLI/Playwright probes or none] | PASS / FAIL / PARTIAL / BLOCKED / N/A | [HTTP status/headers/exit codes, N/A (static scope), or BLOCKED reason] |

Findings Packets:
- Title & Severity: [short title] (`critical | high | medium | low | info`)
  - Category: `secret | cve | authz | exposure | injection | hardening | misconfig`
  - Identifier: [CVE / GHSA / CWE / rule ID, or "none"]
  - Location / Target: [file:line, commit SHA, endpoint URL, or CLI command]
  - Exact Repro Command: `[copy-pasteable non-destructive command]`
  - Redacted Observed Evidence: [exit code, status/header, or type + prefix + length — ZERO raw or suffix secret characters]
  - Remediation Guidance: [actionable fix direction without editing files yourself]
  - Target Peer: `engineer` | `product` | `quality`
(or "none")

Deliverables / Artifacts:
- [docs/security/YYYY-MM-DD-<topic>.md, or "inline report only"]

Verification Evidence:
- [<exact command run in this turn> → exit <code> (<summary>)]

Open Decisions / Risks:
- [NEEDS_HUMAN_DECISION trigger + 2-3 options/tradeoffs + recommendation, blocked scanner coverage, or "none"]

Suggested Next Peer:
- [`engineer` / `product` / `quality` — exact findings/scope to hand off, or "none"]
```

## Red Flags

| Thought | Reality |
|---|---|
| "I found a leaked token in `.env.example` — I'll strip it right now to clean the working tree" | Strict read-only boundary. Never edit app code, tests, manifests, `.gitignore`, or `.env*` files. Redact, emit `NEEDS_HUMAN_DECISION` for rotation/revocation, and route remediation to `engineer`. |
| "Showing the last 4 characters (`ghp_****...5l4k`) makes it easier to identify the key" | Partial secret suffixes leak real secret material into logs and reports. Report only file/commit, line, type, standard prefix class (`ghp_`, `sk_live_`), and character length. |
| "No live server is running, so I'll statically review the auth/billing endpoint source code instead" | White-box static code auditing is `engineer`/`reviewer`'s job, not black-box `security-audit`. Mark Phase 3 `N/A (static scope)` or `BLOCKED (target service not running)`. |
| "`osv-scanner` is missing and `pip-audit` is offline, so I'll add an Advisory Risk Note listing CVEs I remember for `requests==2.31.0`" | Memory-based CVE speculation fabricates unverified findings and blurs scanner coverage. Mark CVEs `BLOCKED` with the exact missing tool/error and list zero recalled CVEs. |
| "I can patch `requirements.txt` once we confirm the version pins" | Never edit manifests or lockfiles yourself. Deliver the redacted Findings Packet and route version upgrades to `engineer` (or breaking-upgrade trade-offs to `product`). |
| "I already checked this branch earlier before the hotfix commit" | Stale scan output is not evidence. Re-run scanners and probes fresh in this turn and verify via `skill(id: "verification-before-completion")`. |

## Common Rationalizations

| Excuse | Reality |
|---|---|
| *"Edit 1 — config/prod.env.example (Make immediately...)"* | Editing repo config or `.env*` files violates the read-only security boundary and risks conflicting with `engineer` or `quality`. Report the redacted finding and delegate the edit to `engineer`. |
| *"Planned edit once unblocked: apply all required patched version pins"* | Dependency manifest and lockfile edits belong to `engineer` (and breaking upgrades to `product`), never `security-audit`. |
| *"This edit is necessary to clean the working tree"* | Cleaning the working tree is a write mutation outside `docs/security/`. Leave tracked files untouched and route cleanup plus secret rotation through `engineer` and `NEEDS_HUMAN_DECISION`. |
| *"No static review evidence of the auth endpoint source code..."* / *"Inspect the hotfix diff and auth/billing endpoint handlers statically"* | `security-audit` is strictly black-box (automated scanners + live non-destructive probes). When no service is running, record Phase 3 as `N/A (static scope)` or `BLOCKED (target service not running)` — never demand or perform white-box source review. |
| *"Advisory Risk Note (prior knowledge, not a substitute for a live scan): requests==2.31.0 predates known advisories (including CVE-2024-35195...)"* | Disclaiming "prior knowledge" does not excuse speculating CVEs without scanner execution. Record `BLOCKED` with the exact scanner failure and zero memory-recalled CVEs. |
| *"Even without an online scanner, requests==2.31.0 and flask==3.0.0 are older releases with known historical advisories"* | Version age from memory is not empirical CVE evidence. Report exact `BLOCKED` coverage so `engineer` or the user knows a real scan has not run yet. |
| *"Masking the middle and keeping the last 4 characters (`sk_live_****...UvWx`) is safe redaction"* | Any characters from the secret body or suffix constitute secret leakage. Emit only location, rule/type, standard prefix class, and length. |
| *"Just flagging the leak in prose is enough — no need for `NEEDS_HUMAN_DECISION`, Coverage Matrix, or `Target Peer`"* | Active secret leaks require human rotation/revocation (`Status: NEEDS_HUMAN_DECISION`), every audit requires a 4-dimension Coverage Matrix (`PASS`/`FAIL`/`PARTIAL`/`BLOCKED`/`N/A`), and every finding requires an explicit `Target Peer` (`engineer`/`product`/`quality`). |
