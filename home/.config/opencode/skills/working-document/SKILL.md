---
name: working-document
description: "Use when starting, resuming, or ending a working session in an operations, research, or evidence repo, to read or update its WORKING-DOCUMENT.md, or when a legacy NEXT_SESSION.md is found."
---

# Working Document Skill

Keep a workspace repo's single root-level **`WORKING-DOCUMENT.md`** accurate. It holds the current status, the working content, and the session log in one file, so a fresh session (human or agent, with no conversation history) can pick up exactly where the last one stopped.

**Always announce at start:** "I'm using the working-document skill to read/update WORKING-DOCUMENT.md."

## The Workspace Pair

| File | Holds | Changes when |
|---|---|---|
| `README.md` | Stable facts: purpose, layout, rules, how to rebuild/verify | Structure or rules change |
| `WORKING-DOCUMENT.md` | **Top:** status & next steps. **Middle:** working content / deliverable body, or pointers to the deliverables kept elsewhere (e.g. a tracker spreadsheet) plus working analysis. **Bottom:** session log + how to resume | End of every session that changed state |

There is **no** separate `NEXT_SESSION.md`. Each repo keeps one working document.

## When This Applies (Observable Predicates)

| Condition | Action |
|---|---|
| Session start, `WORKING-DOCUMENT.md` exists at the repo root | Read it **before** any other work. Follow its *How to resume* section as setup instructions. Treat its status as a claim and re-verify it before acting on it. |
| Session start or end, a legacy `NEXT_SESSION.md` exists | Migrate it (see *Migrating a legacy NEXT_SESSION.md*). After that, maintain only `WORKING-DOCUMENT.md`. |
| Session end, the session changed state (files, findings, decisions, external systems) | Update `WORKING-DOCUMENT.md` **before** your completion claim (`skills/verification-before-completion`). |
| Session end, nothing changed state | Leave the file alone. |
| Workspace repo (operations, research, evidence, docs, data; no application to build/ship) and `WORKING-DOCUMENT.md` is missing | Create it from the template below at session end. |
| Code repo (an application, library, or service) | Create or update it **only** if that repo's `AGENTS.md` asks for it. |
| You are running as a subagent | Update it only when your task changed state **and** the parent did not say it owns the update. Report the update under `Deliverables / Artifacts`. |

## Template

Copy the structure exactly. Replace every `<...>` with real content. Write `none` instead of deleting a required section.

````markdown
# <Project> — Working Document

## Status & next steps

_Last updated: <YYYY-MM-DD> (session <N>) — <one-line current state>_

### Where things stand

<Current state in a few lines or a small table. Facts cite evidence; unverified items are labelled.>

### Next steps

| # | Step | Owner | Depends on |
|---|---|---|---|
| 1 | <action> | <named person or agent> | <step # or "none"> |

### Pending decisions (not blocked — a call needs to be made)

#### <Decision topic>

- **Question:** <the exact call to make>
- **Options:** <A / B / C with tradeoffs>
- **Recommendation:** <option + why, labelled as a recommendation>
- **Decider:** <named owner>

### Blocked — and what unblocks it

#### <Item>

- **Blocked on:** <exact dependency>
- **Unblocks when:** <observable condition>
- **Last checked:** <YYYY-MM-DD (session N)>

---

## <Working content — name the sections for the project>

<EITHER the deliverable body itself (findings, analysis, drafts),
OR, when the real deliverable is another artifact, a "Deliverables" section that
points to each one by path (e.g. `tracker.xlsx`, `artifacts/<name>.md`) and says
what it is, plus any working analysis that supports it.>

---

## Session log

### Session <N> summary (<YYYY-MM-DD>)

**Ask:** <what was requested this session, with a link to the request/input file>

- **Done:** <what was completed, linking artifacts by path>
- **Changed:** <files, statuses, or counts that moved — before → after>
- **Open for a human:**
  1. **<Owner name>:** <specific action> — <why it matters>

<Side-effects statement — either "Nothing was mutated in any external system this session." or a list of every external mutation: system, what changed, by whom, when.>

### Session <N-1> summary (<YYYY-MM-DD>)

<older summaries stay below, newest first>

## How to resume in a new session

- **Read first:** `README.md`, then this file's *Status & next steps*.
- **Cached / generated state:** <paths and what each holds>
- **Scripts & rebuild/verify commands:** <paths, what each does, the order to re-run them, the verify command>
- **Environment setup:** <runtime/version, exact recreate and activate commands>
- **Tool / MCP access quirks:** <accounts and profiles available, known auth gaps, fallbacks>
````

## Export Blocks (Content That Leaves the Repo)

If part of the working content is sent out of the repo (a customer-facing section, a reply draft, a questionnaire answer), put it between marker comments, so it can be extracted verbatim and the internal notes never leak:

```markdown
<!-- BEGIN EXPORT: <export-name> -->
<content exactly as it will be sent — no internal notes, owners, or assumptions>
<!-- END EXPORT: <export-name> -->
```

- Give each block a unique `<export-name>`. Keep internal commentary outside the markers.
- Sending, uploading, or publishing an export block is an external side effect. It needs explicit user authorization and must be recorded in the session's side-effects statement.

## Migrating a Legacy NEXT_SESSION.md

1. Create `WORKING-DOCUMENT.md` from the template, or open the existing one.
2. Move the `_Last updated_` line and the standing state (where things stand, pending decisions, blocked items, next steps) into **Status & next steps**. Rewrite them so they describe the present state.
3. Move every session summary into **Session log**, newest first. Keep their wording.
4. Move the resume instructions into **How to resume in a new session**.
5. Do not copy content that duplicates a deliverable. Link to the deliverable instead.
6. Delete `NEXT_SESSION.md`, and update any `README.md` (or other) references to point to `WORKING-DOCUMENT.md`. Record the migration in the new session summary.

## Rules

<HARD-GATE>
Before your completion claim in a session that changed state, `WORKING-DOCUMENT.md` must be updated so that: the `_Last updated_` line names today's date and session number; a new session summary is at the **top** of the Session log; and that summary ends with a side-effects statement. The statement is either "Nothing was mutated in any external system this session." or an explicit list of every external mutation.
</HARD-GATE>

1. **Newest first.** Add the new `### Session N summary` directly under `## Session log`. Increment `N` from the previous top summary. Start at 1 for a new file.
2. **Rewrite the status; keep the log.** *Status & next steps* and *How to resume* must describe the state **now**. Remove items that were resolved, and note each resolution in the session summary. Past session summaries are history, so do not edit them.
3. **Label facts and assumptions.** A fact cites its evidence (file path, command output, URL, ticket ID, screenshot path). Mark anything you did not verify this session as `Assumption:` or `Unverified (last checked <date>):`.
4. **Name owners.** Every next step, open human item, and pending decision has a named person or agent. "Someone", "the team", and "TBD" are not owners. If the owner is unknown, write `Owner: unknown — <who could assign it>` and add it as an open item for a human.
5. **Sequence the next steps.** Number them, and fill the *Depends on* column.
6. **Record side effects.** List every mutation outside this repo (cloud resources, tickets, emails, messages, published files, external uploads), or state that none happened. Never omit the statement.
7. **No secrets.** Never write tokens, passwords, keys, session cookies, or credential values. Reference where they live instead (e.g. "`~/.aws/config` profile `<name>`").
8. **One working document.** Never maintain `NEXT_SESSION.md` alongside it. Deliverables stored elsewhere are linked from the working content, not copied.
9. **Self-contained.** Write for a reader with zero conversation history. Make every path repo-relative and every command copy-pasteable.

## Common Rationalizations

| Excuse | Reality |
|---|---|
| "I'll keep NEXT_SESSION.md too, it's what the last session used" | Two status files drift apart. Migrate it into the working document and delete it. |
| "I'll append today's summary at the end of the log" | Readers stop at the top. Newest first. |
| "No side effects, so there's no need to say so" | Without the explicit statement, the next reader can't tell "none" apart from "forgot". Always write it. |
| "The owner is obvious" | It isn't obvious to a fresh session. Name them. |
| "The status from last session is probably still right" | Re-verify it, or label it `Unverified (last checked <date>)`. |
| "I'll paste the tracker's rows in so everything is in one place" | When the deliverable is another artifact, link it. Copies go stale. |
| "This was a small session, so I'll skip the update" | If state changed, update the file. If nothing changed, leave it alone. That is the only exemption. |

## Key Principles

- One root `WORKING-DOCUMENT.md` per workspace repo; `README.md` stays stable
- Read it first at session start, update it last before the completion claim
- Status on top, working content in the middle, session log and resume steps at the bottom
- Every item has an owner, evidence or an `Assumption` label, and an order
- Every session states its side effects, or states that there were none
- Content leaving the repo lives in marker-delimited export blocks
