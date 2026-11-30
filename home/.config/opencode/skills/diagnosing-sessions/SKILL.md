---
name: diagnosing-sessions
description: "Use when an agentic session or multi-agent loop went wrong — ignored plans, missed skill triggers, repeated work, interactivity stalls, permission errors, or runaway loops — and you want evidence-backed root cause analysis."
---

# Diagnosing Sessions

Investigate misbehaving OpenCode sessions and multi-agent loops forensically using session transcripts, metadata, and runtime logs. Speculation about why an agent misbehaved leads to Cargo-Cult prompt edits; cited evidence pinpoints the exact failure mechanism.

<HARD-GATE>
EVERY FINDING MUST CITE CONCRETE SESSION EVIDENCE (session ID, log or transcript `path:line`, or exact command output). NO CITATION, NO FINDING.
STRICTLY READ-ONLY: NEVER modify OpenCode's database, session state, or log files under `~/.local/share/opencode/`.
</HARD-GATE>

**Always announce at start:** "I'm using the diagnosing-sessions skill to investigate this session with evidence."

## 4-Step Workflow

### Step 1: Scoped Problem Intake

Establish concrete investigation anchors before reading logs or transcripts:

1. **Identify target session ID(s):**
   - Use the session ID(s) supplied by the user, or list recent sessions read-only via `shell`:
     ```bash
     opencode session list --format json | jq -r '.[:20] | .[] | "\(.id)\t\(.parentID // "root")\t\(.title // "")"'
     ```
   - Identify both the root session and any child subagent sessions linked to it.
2. **Record three anchors:**
   - **Target session ID(s) & timeframe**
   - **Expected behavior:** What plan, spec, skill gate, or agent contract should have been followed
   - **Observed symptom:** Exact failure mode reported (e.g., missed `skill(id:)` trigger, ignored plan step, repeated reads/retries, unnecessary interactivity stall, skipped pause trigger, permission denial, runaway delegation loop)
3. **If the target session is ambiguous:** Present the top candidate session IDs and titles from `opencode session list --format json` and confirm which session(s) to investigate rather than auditing the wrong run.

### Step 2: Safe Read-Only Discovery & Inspection

Gather runtime evidence strictly read-only without overflowing context:

- **Primary read-only sources:**
  - Session metadata & parent/child tree: `opencode session list --format json`
  - OpenCode runtime logs: `~/.local/share/opencode/log/opencode.log` (and sibling rotated logs in `~/.local/share/opencode/log/` if present)
  - Session transcript export (read-only): `opencode export <session-id>` written to a temporary file outside `~/.local/share/opencode/` (e.g., under the workspace temp directory) or streamed directly through `jq`
- **Context Safety Rule (CRITICAL):**
  - **Always measure size and maximum line length first** before reading any log or exported JSON file:
    ```bash
    wc -lc <file>
    awk '{ if (length > m) m = length } END { print "max_line_len=" (m+0) }' <file>
    ```
  - **Never `cat` unbounded logs or minified single-line JSON dumps** into tool output — a single giant JSON line can blow the context window immediately.
  - **Always inspect via bounded slices:**
    - Use `jq` filters to project only the fields needed (message roles, tool names/args, timestamps, errors, session IDs).
    - Use `rg -n -m 50` with bounded context (`-C 2`) to locate specific session IDs, tool calls, permission denials, or error strings.
    - Use `sed -n '<start>,<end>p'` or `head`/`tail` on bounded line ranges when reading text logs.
- **Read-only boundary:** Never write to, truncate, vacuum, or run mutating queries against `~/.local/share/opencode/`.

### Step 3: 6-Dimension Analysis

Analyze the session across all six dimensions below.

- **Short sessions** (single session or compact transcript): inspect all six dimensions inline.
- **Long or multi-agent sessions** (large transcripts or multi-child delegation trees): dispatch parallel read-only `subagent(agent: "general")` workers — splitting cleanly by dimension group (e.g., Worker 1: dimensions a–c; Worker 2: dimensions d–f) or by child session ID. Each subagent prompt **CRITICAL** instructions must enforce:
  - Read-only inspection only (zero edits to OpenCode DB/logs or repo files)
  - Context safety (`wc -lc` + `jq`/`sed`/`rg` bounded slices; never `cat` unbounded dumps)
  - Every finding must carry an exact citation (`session-id`, `path:line`, or exact command output)

#### The 6 Dimensions

- **(a) Skill firing & V2 tool usage**
  - Were required skills literally invoked via `skill(id: "<skill-id>")`?
  - Were subagents invoked via `subagent(agent: "<agent-id>")` and commands via `shell` / `edit` cleanly?
  - Evidence of **simulated skills** (agent narrating skill steps in prose without calling `skill`), malformed arguments, or missing tool invocations?
- **(b) Interactivity & human-gate adherence**
  - Did the agent **stall unnecessarily** on routine bounded steps (*"Should I continue?"*, *"Ready for step 2?"*)?
  - Or did it **skip mandatory pause triggers** (ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, irreversible/external actions)?
  - When running as a subagent, did it properly return `Status: NEEDS_HUMAN_DECISION` instead of trying to ask interactively or guessing silently?
- **(c) Delegation chain, depth (`subagent_depth`), and loop/recursion behavior**
  - Reconstruct the parent → child session tree and maximum observed nesting depth versus configured `experimental.subagent_depth`.
  - Was `Delegation chain:` passed in child prompts and respected?
  - Any upward recursion (`specialist → executive`), self-recursion (`A → A`), `A → B → A` ping-pong, or unnecessary deep chaining where flat depth-1 sequencing should have been used?
- **(d) Plan/spec adherence & drift**
  - Compare actual file edits, commands, and deliverables against the user prompt, approved spec, or plan.
  - Note skipped steps, unrequested refactors, scope drift, dropped constraints, or unverified completion claims.
- **(e) Repeated work & tool/permission stumbles**
  - Identify duplicate file reads, redundant full test runs, retry storms on the same failing command without changing hypothesis, or dead-end loops.
  - Capture every V2 `permissions` denial (`edit`, `subagent`, `provider.use`), MCP connection error, or missing binary failure from logs/transcripts.
- **(f) Turn count & duration overhead**
  - Report turn counts, subagent count, and observed timestamps/durations **strictly from log or transcript timestamps** (never estimate or invent durations if timestamps are absent — state `"timestamps not present in inspected artifact"`).
  - Identify which step, child session, or retry loop consumed the majority of turns or wall-clock time.

### Step 4: Evidence Report Format

Deliver the diagnosis using this exact structure. Every section is required; if a dimension has no defects, state `"None observed (checked <source/query>)"` rather than omitting it.

```markdown
## Session Diagnosis Report

### 1. Executive Summary
- **Session ID(s):** `<root-id>` (children: `<child-ids or none>`)
- **Agent(s) / Model(s) Observed:** `<from transcript/log or "not recorded in source">`
- **Verdict:** <2–3 sentences stating what went wrong and the primary root cause, backed by evidence>

### 2. Timeline
| Time / Turn | Session ID | Event | Citation |
|---|---|---|---|
| `<ts or turn>` | `<id>` | `<observable action / error / transition>` | `<path:line or command>` |

### 3. Cited Findings by Dimension
- **(a) Skill firing & V2 tool usage:** <cited findings or "None observed (checked ...)">
- **(b) Interactivity & human-gate adherence:** <cited findings or "None observed (checked ...)">
- **(c) Delegation chain, depth & loop behavior:** <cited findings or "None observed (checked ...)">
- **(d) Plan/spec adherence & drift:** <cited findings or "None observed (checked ...)">
- **(e) Repeated work & tool/permission stumbles:** <cited findings or "None observed (checked ...)">
- **(f) Turn count & duration overhead:** <cited counts/timestamps or "Not recorded in inspected source">

### 4. Root-Cause Classification
| Finding | Category | Evidence Citation |
|---|---|---|
| `<short title>` | `prompt/skill gap` \| `permission/config` \| `model paradigm` \| `environment` | `<session-id / path:line>` |

### 5. Concrete Recommended Fixes
1. **[Priority] `<exact file path, config key, or skill ID>`:** <specific change targeting the classified root cause; for `prompt/skill gap`, note testing the fix via `skill(id: "writing-skills")`>
```

#### Root-Cause Categories

- **`prompt/skill gap`** — missing `<HARD-GATE>`, ambiguous or hedged wording, wrong guidance form, weak SDO `description` trigger, or missing template slot.
- **`permission/config`** — inverted or missing V2 `permissions` rule, `experimental.subagent_depth` cap hit, `opencode.json` policy denial, or disabled/misconfigured MCP server.
- **`model paradigm`** — model-specific tendency (e.g., Gemini simulating tool calls inline, over-asking mid-run, or local model context/instruction degradation).
- **`environment`** — missing CLI binary, unreachable local model server, flaky external service, bad working directory, or pre-existing dirty repo state.

## Hard Rules

- **Read-only always:** Never edit, delete, or run write commands against `~/.local/share/opencode/` or any active session database/log.
- **No citation, no finding:** Every claim in the report must point to an exact session ID, `path:line`, or command output observed in this turn. Drop or explicitly label any unverified hypothesis as `"Unverified — requires <specific log/check>"`.
- **Context safety before reading:** Always run `wc -lc` and check max line length before reading logs or JSON exports; never dump unbounded logs or single-line JSON files into context.
- **No invented metrics:** Never fabricate turn counts, token counts, or wall-clock durations. Only report numbers directly computed from inspected logs/exports.
- **Diagnose before editing:** This skill produces an evidence-backed diagnosis and concrete fix recommendations. Do not silently rewrite skills, agents, or configs inside a diagnostic pass unless the user explicitly asks to apply fixes afterward (and for skill edits, follow `skill(id: "writing-skills")`).

## Red Flags

**Never:**
- State a root cause ("the model probably forgot the skill") without citing transcript or log evidence
- Run `cat` on `opencode.log` or raw session JSON exports without checking `wc -lc` and line length first
- Modify OpenCode's session database, logs, or state files while investigating
- Invent timestamps, turn counts, or cost/latency figures not present in observed output
- Blame "model randomness" before checking V2 `permissions` denials, `subagent_depth`, SDO triggers, and exact prompt text
- Collapse multiple distinct failure dimensions into one vague summary paragraph

**Always:**
- Pin down exact session ID(s) and expected vs. observed behavior before searching logs
- Inspect read-only using bounded slices (`jq`, `rg -n -m`, `sed -n`, `head`/`tail`)
- Cover all 6 dimensions explicitly in the report (citing `"None observed (checked ...)"` when clean)
- Classify every primary finding into `prompt/skill gap`, `permission/config`, `model paradigm`, or `environment`
- Tie every recommended fix to an exact file path, config key, or follow-up verification step

## Common Rationalizations

| Excuse | Reality |
|---|---|
| "I can tell from the user's description what happened; no need to inspect logs" | User summaries describe symptoms, not mechanism. Logs and transcripts frequently reveal a permission denial, wrong tool call, or different failure point than expected. |
| "Let me just `cat` the exported session JSON to read it quickly" | Minified or tool-heavy session exports routinely have multi-megabyte lines that overflow context and ruin the investigation. Always check `wc -lc` and slice with `jq`. |
| "I'll skip dimensions (e) and (f) since the issue looks like a skill trigger problem" | Missed triggers often co-occur with permission denials, retry storms, or depth limits. Checking all 6 dimensions prevents partial diagnoses. |
| "The session took about 5 minutes and ~20 turns" | Approximated metrics are fabricated evidence. Compute exact counts from `jq`/logs or explicitly mark the metric unavailable. |
| "While I'm here, I'll tweak the skill file directly to fix it" | Diagnosis is read-only. Deliver the cited report first; apply skill edits separately through `skill(id: "writing-skills")` with a RED baseline. |
| "It's just a flaky model response" | Calling a failure "model flakiness" without checking prompt wording, V2 tool directives, and permissions hides fixable structural bugs. |

## Related

- **`writing-skills`** — turn `prompt/skill gap` findings into RED → GREEN → REFACTOR skill fixes.
- **`debugging`** — root-cause tracing methodology for code and runtime bugs uncovered during session diagnosis.
- **`verification-before-completion`** — verify all citations and command outputs fresh before presenting the diagnosis report.
