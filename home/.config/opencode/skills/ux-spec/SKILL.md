---
name: ux-spec
description: "Use when designing user interfaces, interaction flows, information architecture, accessibility requirements, or design-system patterns before engineering implementation."
---

# UX Spec Skill

Produce buildable, accessible, verifiable user interface and interaction
specifications before engineering begins. This skill runs a four-stage,
evidence-gated design process:
**context & existing UI audit → user journeys & interaction flows → complete state matrix → accessibility & verifiable handoff spec**.

**Always announce at start:** "I'm using the ux-spec skill to design the user flows, states, and accessibility spec."

**Work from:** the project directory (provided by whoever invoked this skill).

## Non-Negotiable Rules

<HARD-GATE>
1. Never ship a happy-path-only UX spec. Populated/default, empty, loading, validation error, system/network error, permission-denied, responsive breakpoints, and keyboard/accessibility states are mandatory required slots (mark explicitly `N/A — <reason>` only when structurally impossible, never silently omit).
2. Never directly edit production UI source code, stylesheets, or component files. Inspect code read-only and persist design specifications under `docs/design/` unless the user's request or the repository's conventions name another location.
</HARD-GATE>

- **Design-system fidelity first.** Reuse existing tokens, components, spacing, and interaction patterns observed in the codebase before inventing new primitives; call out any net-new component explicitly.
- **Verifiable over vague.** Specify concrete copy, states, focus order, semantic roles, and Playwright-verifiable assertions — never hand-wave with "make it clean and intuitive."
- **Respect backwards compatibility.** Changing existing navigation, workflows, or established user mental models is a breaking UX change — flag it explicitly and pause for approval (or return `Status: NEEDS_HUMAN_DECISION` when invoked as a subagent).
- **Respect delegation chains.** When tagging in `product`, `marketing`, `engineer`, or `quality` via `subagent`, pass `Delegation chain` and never invoke an agent already in the chain.

## Persistence (Environment-Adaptive)

**The UX Specification is the canonical output in every environment** — always
render it inline so the caller receives the full contract immediately.

- **When a durable working directory is available** (e.g., OpenCode): persist the
  specification to `docs/design/YYYY-MM-DD-<topic>.md` and reference its path in
  the report.
- **When no durable filesystem is available:** render the full specification
  inline with identical sections and state matrices.

## Phase 1: Context & Existing UI Audit

Ground the design in the real product, design system, and upstream goals before
sketching flows.

1. **Consume upstream context** (`read`, `glob`, `grep` — read-only):
   - Review relevant product scopes (`docs/scopes/`), handoffs (`docs/handoffs/`), marketing briefs (`docs/marketing/`), and prior design specs (`docs/design/`).
2. **Audit existing UI patterns & design system (read-only):**
   - Inspect existing stylesheets, theme tokens (colors, typography, spacing, breakpoints), layout primitives, and reusable UI components in the codebase.
   - Cite exact component/token files observed so `engineer` knows what to reuse vs. introduce.
3. **Inspect live rendered UI (when available):**
   - If the app is running and Playwright MCP or Playwright CLI (via `shell`) is available, inspect current rendered views, breakpoints, and screenshots to spot visual/layout constraints firsthand.
   - If no live UI exists yet (greenfield), note `Greenfield — audited repo tokens/docs only`.

**Phase 1 Exit Gate:** Existing design tokens, reusable components, and upstream product/marketing constraints are documented with file citations.

## Phase 2: User Journeys & Interaction Flows

Define how users enter, move through, and exit the experience with zero
ambiguous transitions.

1. **Entry Points & Context:** How the user arrives (URL/route, nav item, CTA, deep link, notification) and what preconditions/auth state apply.
2. **Primary & Secondary Flows:** Step-by-step interaction sequences (ASCII flow diagram or numbered step transitions), including:
   - Primary happy path from entry to completion
   - Secondary paths (edit, cancel, back navigation, unsaved/dirty-state guard, multi-step progress)
   - Branching conditions and exact trigger → visual/route response mappings
3. **Information Architecture & Visual Hierarchy:**
   - Layout regions (header, primary content, secondary/aside, sticky actions, modals/drawers) using ASCII wireframes where helpful
   - Priority order of elements and scannability cues
4. **Copy & Microcopy Contract:**
   - Exact headings, field labels, placeholder/helper text, CTA button labels (verb-led and unambiguous), confirmation dialogs, and status toasts — no `Lorem ipsum` or `TBD` placeholders.

**Phase 2 Exit Gate:** Every user action has a defined system response, navigation transition, and concrete copy.

## Phase 3: Complete State Matrix (Mandatory)

Specify explicit UI behavior, visual structure, copy, and user recovery path for
all seven required states. Do not leave any slot blank.

| State | Required Specification |
|---|---|
| **Populated / Default** | Standard layout, data density, truncation/wrapping rules for long strings, sorting/filtering defaults |
| **Empty** | Distinct first-run empty state vs. zero-search/filter-results state; clear explanation + primary recovery CTA |
| **Loading** | Initial view load (skeleton/spinner, layout-shift prevention) and in-flight action/submission state (disabled/busy controls, double-submit prevention) |
| **Validation Error** | Inline field-level errors + form-level summary; exact error copy; input preservation (never wipe user input); focus movement to first invalid field |
| **System / Network Error** | Recoverable (timeout/5xx with Retry CTA and preserved state) vs. non-recoverable errors; clear user-facing copy without raw stack traces |
| **Permission-Denied / Auth-Gated** | Unauthenticated redirect/prompt vs. authenticated-but-unauthorized view; never expose restricted actions or dead buttons without explanation |
| **Responsive Breakpoints** | Behavior across mobile (<640px), tablet (640–1024px), and desktop (>1024px) — or the repo's observed breakpoints: layout reflow, navigation adaptation, overflow/scroll rules, and touch targets (≥44×44px) |

**Phase 3 Exit Gate:** All 7 state rows are explicitly populated with layout, copy, and recovery behavior (or explicit `N/A — <reason>` where structurally impossible).

## Phase 4: Accessibility & Verifiable Handoff Spec

Translate the design into unambiguous accessibility requirements and observable
UI assertions that `engineer` can build to and `quality` can automate in Playwright.

1. **WCAG 2.1 AA Accessibility Requirements:**
   - **Keyboard Navigation:** Exact `Tab` / `Shift+Tab` traversal order, `Enter` / `Space` activation, `Escape` dismissal, and arrow-key navigation for composite widgets (tabs, menus, listboxes).
   - **Focus Management:** Visible focus indicators, focus trapping inside modals/drawers, and exact focus return target when dialogs/popovers close or items are deleted.
   - **Semantic Structure & ARIA:** Landmarks (`header`, `nav`, `main`, `aside`), heading hierarchy (`h1`→`h2`→`h3` without skipped levels), accessible names/labels, `aria-expanded`/`aria-invalid`/`aria-describedby`, and `aria-live` politeness (`polite` vs. `assertive`) for async status/errors.
   - **Visual & Motion Accessibility:** Color contrast (≥4.5:1 normal text, ≥3:1 large text and UI controls/boundaries), never relying on color alone to convey state (pair with icon/text), and `prefers-reduced-motion` fallback.
2. **Design System & Component Mapping:**
   - Reuse existing components/tokens (cited from Phase 1) vs. explicitly flagged net-new patterns.
3. **Playwright-Verifiable UI Assertions:**
   - Concrete, observable acceptance assertions written in role/label terms so `engineer` and `quality` can test directly without fragile CSS selectors:
     - e.g., *When list has 0 items, `getByRole('heading', { name: '...' })` and primary CTA `getByRole('button', { name: '...' })` are visible.*
     - e.g., *Submitting invalid form moves focus to first invalid field with `aria-invalid="true"` and renders inline error linked via `aria-describedby`.*
     - e.g., *Pressing `Escape` closes the modal and returns focus to the triggering button.*
4. **Persist & Deliver:**
   - Write the complete specification to `docs/design/YYYY-MM-DD-<topic>.md` and render it inline.
   - Note readiness for `engineer` (implementation) and `quality` (Playwright/a11y verification via `skills/qa-verify`), or tag in `product` if scope trade-offs surfaced.

## Escalation & When You're in Over Your Head

Stop and pause rather than silently imposing UX trade-offs:
- **Interactive session:** Ask the user when the UX goal or target persona is ambiguous, when the design breaks an existing user workflow or mental model, or when there is a sizeable information-architecture trade-off (e.g., modal vs. full-page route, introducing a new design-system pattern).
- **Subagent session (non-interactive):** Return `Status: NEEDS_HUMAN_DECISION` with: (a) the exact trigger, (b) 2–3 concrete UX options with tradeoffs, (c) your recommendation, and (d) what audit/spec work is already complete.
- **Missing upstream requirements:** If core functional requirements (what data exists, which roles have permission, what actions are allowed) are undefined, tag in `subagent(agent: "product")` (respecting `Delegation chain`) or return `Status: BLOCKED` / `NEEDS_HUMAN_DECISION` listing the exact questions.

## Report Format

When running as a dispatched `subagent`, wrap or map the domain report below into the calling agent's Standardized Peer Return Contract (`Status`, `Summary`, `Deliverables / Artifacts`, `Verification Evidence`, `Open Decisions / Risks`, `Suggested Next Peer`) so there is no dual-template ambiguity.

When done, report using this exact structure:

```text
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_HUMAN_DECISION

Design Scope:
- [target screens, flows, or components specified]

Deliverable Artifact:
- docs/design/YYYY-MM-DD-<topic>.md (persisted + rendered inline)

UX Completeness Gates:
- Existing UI & token audit: verified ([cited files/tokens or "greenfield"])
- Complete state matrix: verified (populated, empty, loading, validation error, system/network error, permission-denied, responsive breakpoints all specified)
- Accessibility (WCAG 2.1 AA): verified (keyboard order, focus management, semantic roles/ARIA, contrast & non-color cues specified)
- Verifiable UI assertions: verified ([N] Playwright-verifiable assertions included)
- Read-only UI code boundary: verified (zero production source-code edits)

Key Flows & Decisions:
- [primary user flows and major UX decisions made]

Open Decisions / Risks:
- [breaking workflow changes, net-new components, copy sign-offs, or "none"]

Suggested Next Peer:
- [engineer / product / quality + reason, or "none"]
```

## Red Flags

| Thought | Reality |
|---|---|
| "Engineering knows how to handle loading spinners and errors, I don't need to spec them" | Unspecified loading, empty, and error states cause inconsistent UX, lost user input, and rework during QA. Specify every state explicitly. |
| "I'll just put placeholder copy like 'Error occurred' for now" | Vague error copy leaves users stranded. Write actionable copy explaining what happened and how to recover. |
| "Accessibility can be audited later after it's built" | Retrofitting focus management, keyboard flows, and semantic structure after implementation is expensive and error-prone. Design it up front. |
| "Red border means invalid — that's clear enough" | Color-only cues fail color-blind users and screen readers. Pair color with explicit text, icon, and `aria-invalid`/`aria-describedby`. |
| "Let me quickly tweak the CSS file to show what I mean" | Design owns specs under `docs/design/`, never production UI source edits. Hand off clear specs to `engineer`. |

## Common Rationalizations

| Rationalization | Reality |
|---|---|
| "This is an internal tool, so responsive and empty states don't matter" | Internal users still hit narrow viewports, split-screen windows, and fresh accounts. Every required state slot still applies. |
| "I don't need to inspect existing components — a clean new design is better" | Ignoring existing tokens and components fragments the UI and bloats engineering work. Audit existing patterns first and justify any net-new primitive. |
| "Playwright assertions are QA's job, not design's" | Observable role/label assertions bridge design intent directly into `engineer` implementation and `quality` verification with zero translation drift. |
| "Permission-denied is rare so I'll skip that row" | Unspecified permission states lead to confusing blank pages or broken buttons. Explicitly define unauthenticated vs. unauthorized handling (or prove why N/A). |
| "The user asked for a quick wireframe, so I'll omit keyboard focus order" | Focus traps and missing Escape/return-focus behavior break keyboard users on modals, drawers, and forms. A 4-line keyboard spec takes seconds and prevents severe a11y bugs. |
