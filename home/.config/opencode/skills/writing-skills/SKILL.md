---
name: writing-skills
description: "Use when creating new OpenCode skills, editing existing skills, or testing whether a skill reliably changes agent behavior across models."
---

# Writing Skills

Writing skills is test-driven development applied to process documentation. A skill is only worth keeping if it measurably changes agent behavior under realistic conditions—not because the prose sounds convincing to a human reader.

<HARD-GATE>
NO SKILL WITHOUT A FAILING BASELINE SCENARIO FIRST.
Do NOT write a new skill or edit an existing skill until you have run a realistic pressure scenario via `subagent(agent: "general")` WITHOUT the skill (or without the proposed edit) and captured the agent's exact failure and verbatim rationalizations. If the baseline already succeeds, you have no evidence the skill or edit is needed.
</HARD-GATE>

**Always announce at start:** "I'm using the writing-skills skill to design and verify this skill."

## The RED → GREEN → REFACTOR Cycle

Every new skill and every behavioral edit to an existing skill follows this exact loop:

1. **RED — Observe Baseline Failure:**
   - Construct a concrete, realistic scenario that creates the pressure or ambiguity the skill is meant to guard against (combine pressures when testing discipline: time urgency + sunk cost + plausible shortcut + ambiguity).
   - Dispatch a fresh `subagent(agent: "general")` **without** the skill loaded.
   - Record exactly what failed: skipped steps, wrong output shape, omitted fields, broken rules, and **verbatim rationalizations** the agent used to justify the shortcut.
2. **GREEN — Write the Minimal Skill:**
   - Match the guidance form to the observed failure class (see table below).
   - Address only the failures and rationalizations you actually observed—no speculative rules or filler prose.
   - Re-run the exact same scenario via `subagent(agent: "general")` **with** the skill loaded (instructing it to invoke `skill(id: "<skill-id>")` first) and verify the failure is eliminated.
3. **REFACTOR — Close New Loopholes:**
   - Probe with follow-up pressure variants (stronger urgency, edge-case inputs, partial compliance shortcuts).
   - Capture any *new* rationalization or loophole the agent invents to route around the rule.
   - Tighten the skill to close each observed loophole and re-run until compliance holds cleanly.

## Match the Form to the Failure

Different failure modes respond to different documentation structures. Using the wrong form wastes tokens and fails under pressure.

| Observed Failure Class | Right Form | Wrong Form |
|---|---|---|
| **Skips or violates a rule under pressure** (discipline failure) | Explicit `<HARD-GATE>` prohibition + verbatim rationalization table (`Excuse \| Reality`) + concrete Red Flags | Soft guidance, rationale-only prose, polite advice ("try to", "remember to") |
| **Complies with intent, wrong output shape or order** | Positive recipe stating the exact parts in exact order (numbered steps or concrete layout) | Prohibition list ("don't forget X, don't put Y first") — banning bad shapes never defines the right shape |
| **Omits a required element or check** | Structural required field/slot in an explicit output template (requiring an explicit value or `"none"` sentinel) | Prose reminder buried in a paragraph ("also be sure to mention...") |
| **Applies a rule inconsistently (conditional behavior)** | Observable predicate conditional (`If <observable condition>, do X; otherwise do Y`) | Unconditional rule paired with a vague exemption clause ("always do X, unless it's trivial") |

### No-Nuance-Clause & No-Exemption-Clause Rules

- **No nuance clauses:** Never weaken a discipline rule with hedging phrases (*"when appropriate"*, *"where practical"*, *"if time permits"*, *"generally"*, *"try to"*). Under pressure, every model treats a hedge as permission to skip the rule.
- **No exemption clauses:** Never write an unconditional rule followed by a soft carve-out (*"Always run tests, except for trivial changes"*). If behavior genuinely depends on context, replace the rule with an **observable predicate** tied to verifiable facts (e.g., file count, presence of an error, explicit user approval, subagent vs. primary execution context).

## Micro-Testing Wording Across Models

A single passing run proves almost nothing—models are stochastic and differ sharply across families. Before locking wording in place:

1. **Fresh-context samples:** Run every trial in a clean `subagent(agent: "general")` session so earlier conversation turns cannot leak hints or bias behavior.
2. **Mandatory no-guidance control:** Always run the identical prompt *without* the skill (or *without* the proposed wording change). If control already passes, the scenario does not discriminate—strengthen the scenario or drop the unnecessary edit.
3. **Multi-rep variance check:** Run at least 3 independent repetitions per condition (control vs. treatment) on the target prompt and count pass/fail against concrete, observable assertions (e.g., *did it literally call `skill(id:)`?*, *did it include every required template slot?*, *did it halt at the gate?*).
4. **Cross-model portability checks:** Verify wording holds across the three model families used in this environment:
   - **Anthropic:** High literal instruction fidelity; watch for over-constraining rules that cause unnecessary refusals or rigid boilerplate.
   - **Gemini:** Tends to skip tool calls or simulate skill execution in prose unless given explicit `CRITICAL` literal tool-call directives (`skill(id: "...")`, `subagent(agent: "...")`).
   - **Local models (Qwen, DeepSeek, Gemma, Mistral):** Tighter instruction-following budgets; prefer crisp tables, numbered recipes, explicit `<HARD-GATE>` blocks, and concrete templates over long narrative prose.
5. **Keep only net-positive wording:** If an added paragraph does not improve pass rate over control across repetitions, delete it.

## OpenCode V2 & Repository Standards

Every skill in this repository must strictly conform to OpenCode V2 conventions:

- **Single-file invariant:** Each skill lives at `home/.config/opencode/skills/<id>/SKILL.md` and must be 100% self-contained. Inline all rubrics, checklists, templates, and examples cleanly inside `SKILL.md` — never create companion subdirectories or external relative file links.
- **SDO (Skill Description Optimization) frontmatter hygiene:**
  - YAML frontmatter contains only `name` and `description` (no stale legacy fields).
  - `name` matches the directory `<id>` exactly.
  - `description` **must start with `"Use when "`** and describe **triggering conditions and symptoms only** — never summarize the skill's workflow steps inside `description`. (When a description summarizes the workflow, models follow the summary and skip loading the skill.)
- **OpenCode V2 tool names only:**
  - `skill` with `id: "<skill-id>"`
  - `subagent` with `agent: "<agent-id>"`
  - `shell` for terminal commands
  - `edit` / `write` for file changes
  - `read` / `glob` / `grep` for codebase inspection
- **Literal `CRITICAL` tool-call directives:** Whenever a skill instructs an agent to load another skill or spawn a subagent, state the exact V2 tool call (`skill(id: "...")` or `subagent(agent: "...")`) and explicitly forbid simulating it inline so Gemini and local models execute literally.
- **Zero external dependencies:** Skills must work using built-in tools and local files. If a skill can benefit from optional MCP servers, specify the CLI or local-file fallback when MCPs are disabled.
- **Token economy:** Keep prose tight and scannable. Prefer tables, numbered steps, and explicit templates over repeated paragraphs.

## Skill Creation Checklist

Before claiming a new or edited skill is ready, verify every item fresh:

- [ ] **RED baseline recorded:** Ran realistic pressure scenario via `subagent(agent: "general")` without the skill/edit and captured exact failures and verbatim rationalizations.
- [ ] **Form matches failure:** Discipline failures use `<HARD-GATE>` + rationalization table + Red Flags; shape failures use positive recipes; omitted fields use required template slots; conditional rules use observable predicates.
- [ ] **Zero hedges or soft exemptions:** Removed nuance clauses ("when appropriate", "generally") and soft exemption clauses.
- [ ] **GREEN & REFACTOR verified:** Re-ran the pressure scenario (and loophole variants) with the skill loaded across multiple fresh-context reps; verified compliance vs. no-guidance control.
- [ ] **Cross-model checked:** Wording includes literal V2 tool directives for Gemini/local models and concise structured sections without bloat.
- [ ] **Single-file invariant:** Everything lives inside `home/.config/opencode/skills/<id>/SKILL.md` with zero companion subdirectories or external relative links.
- [ ] **Frontmatter SDO-clean:** `name` matches folder ID; `description` starts with `"Use when "` and lists trigger conditions only (no workflow summary).
- [ ] **OpenCode V2 tool names only:** Uses `skill(id:)`, `subagent(agent:)`, `shell`, `edit` exclusively.
- [ ] **Repository checks pass:** Ran fresh structural validation and repo test suites (`skills/verification-before-completion`).

## Red Flags

**Never:**
- Write a new skill or behavioral edit from intuition without first observing a failing baseline
- Summarize the skill's workflow steps inside the frontmatter `description`
- Add soft hedging clauses (*"when appropriate"*, *"if needed"*, *"try to"*) to a discipline gate
- Use a prohibition list ("don't do X") when the failure is a wrong output shape or missing template field
- Claim wording works after a single passing run without a no-guidance control
- Split a skill across external companion files or relative links
- Reference legacy V1 tool names or outdated parameter names

**Always:**
- Capture verbatim rationalizations from baseline subagent runs and quote them in the rationalization table
- Match the documentation form directly to the observed failure class
- Use observable predicates for every conditional rule
- Test with fresh-context `subagent(agent: "general")` runs comparing no-guidance control against treatment
- Keep `SKILL.md` single-file, SDO-clean, and OpenCode V2-native

## Common Rationalizations

| Excuse | Reality |
|---|---|
| "This skill is obviously needed; I don't need a baseline test" | Without a failing baseline, you are guessing what actually breaks and risking rules that address the wrong failure mode. |
| "I'm just making a small wording tweak, no need to re-test" | Small wording edits routinely introduce hedges, break SDO triggers, or fail to fix the underlying loophole. Test the edit against control. |
| "Adding a summary to `description` helps the agent know what the skill does" | Summarizing the workflow in `description` causes agents to follow the summary and skip invoking `skill(id:)`. Triggers only. |
| "Adding 'when appropriate' makes the rule more reasonable" | Under pressure, models classify every hard case as "not appropriate" and bypass the gate. Use an observable predicate or no exception. |
| "One passing test run proves the wording works" | Single runs hide model variance. Run multiple fresh-context reps and compare against a no-guidance control. |
| "Putting examples in a separate companion file keeps `SKILL.md` cleaner" | This repo enforces a single-file `SKILL.md` invariant so skills stay portable and self-contained with zero broken relative paths. |
| "The model knows what I mean by 'run the skill'" | Gemini and local models frequently simulate steps in prose unless instructed to literally invoke `skill(id: "...")` or `subagent(agent: "...")`. |

## Related

- **`test-driven-development`** — the same RED → GREEN → REFACTOR discipline applied to code.
- **`diagnosing-sessions`** — surface real session failures and rationalizations to feed into RED baselines.
- **`verification-before-completion`** — run fresh structural checks and test suites before declaring any skill change complete.
