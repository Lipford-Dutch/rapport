# rapport: Design

How rapport looks and talks. Status: **ready for M0**, updated 2026-12-03 before
any UI code exists. Once `app/assets/stylesheets/tokens.css` exists, that file
is the source of truth for values; keep this doc for the names, rules, and
patterns. Staged raw assets (font, Lucide icons, logos, app icons, starter
component CSS) live in `docs/design/` until M0 installs them.

## 1. Principles

- **The core has no trade in it, and neither does the design.** No color,
  icon, label or layout may assume a line of work. A pack changes stage
  names, field labels, field groups and views, never a style.
- **One color to act on.** `brand` (Deep Prussian Blue) marks the one primary
  button on a page, links, the current nav item and view tab, the current
  stage, and focus.
- **A stage is a position, not a color.** A pack can define any number of
  stages, so neutral stages render as plain text (or a subtle neutral dot +
  text). Only the two endings have a color: `won` and `danger` (lost).
- **Attention is amber, overdue is red, and both carry words.** Never a
  colored dot alone.
- **Restrain chips and pills.** Reserve bordered/capsule chips for
  **interactive controls** (removable filter chips, tag inputs) and
  **semantic exception states** (`Won`, `Lost`, `Overdue`, `Due today`).
  Neutral stages render as plain text (or subtle dot + text); tags render as
  quiet `#tag` inline text on cards and tables; agent attribution renders as
  quiet typographic metadata (`bot` icon in `agent` color + text), not a
  tinted pill on every timeline entry.
- **Custom fields look like any other field.** Pack attribution appears once
  at the group or section level (or via a subtle tooltip) rather than
  repeating a package icon on every field.
- **Agents are members' tools, marked by one color.** Anything an agent wrote
  through the CLI or MCP carries `<Agent> · <Member>` (for example,
  `Agent · Keith` or the MCP client's name) in `agent` (calm indigo-slate,
  distinct from Prussian Blue). Timeline entries use quiet typographic
  metadata (`bot` icon + text); agent avatars use `agent` on `agent-tint`.
- **Hairline-first, one surface per thing.** Tables and task lists run
  edge-to-edge on `surface-100` separated by `1px solid var(--line)`
  horizontal dividers — no outer rounded box around tables or task lists, no
  drop shadows, and no card-in-card nesting.
- **Brisk, explicit motion.** Interactive state changes use
  `150ms cubic-bezier(0.22, 1, 0.36, 1)` on explicit properties
  (`background-color`, `border-color`, `color`, `transform`, `opacity` —
  never `transition: all`). Use explicit hover tokens (`--brand-hover`,
  `--danger-hover`, `--surface-hover`) instead of `filter: brightness()`, and
  honor `@media (prefers-reduced-motion: reduce)`.
- **Light and dark from day one.** Every color is a token with both values.

## 2. Words

- Core words: contact, company, deal, pipeline, stage, activity (call, note,
  meeting, message), task, tag, custom field, saved view, pack, owner, member.
- **No trade words in `app/` or `lib/`, so none in the core UI.** Any
  industry-specific noun appears only when the installed pack supplied that
  label. Show pack-supplied names exactly as written.
- A deal ends as **won** or **lost**. Not "closed".
- Records are **archived**, not deleted.
- Sentence case, short, plain: "Add a contact", "Advance to Proposal", "Mark
  as won".
- **Dates are human-scannable and absolute** in the web UI: `Dec 3` for dates
  in the current year, `Dec 3, 14:02` in timelines, and `Dec 3, 2025` when
  not in the current year. Always put the full ISO timestamp
  (`2026-12-03 14:02`) in the HTML `title` attribute, CLI output, and JSON.
  Pair task due dates with explicit status text (`Overdue · 2d`, `Today`)
  rather than vague relative timestamps like "2 days ago".
- Amounts carry their currency, use tabular figures and align right:
  `$4,200.00`.
- An empty value says "None". An empty list is one plain sentence plus a
  clear primary action (for example, "No deals in this stage." or "No
  contacts yet." with "Add a contact").
- Errors name what to fix. From a pack: file, line and what to change, the
  same words `bin/rapport` prints.
- Wherever the auto-dealer pack is described, say it was built from public
  research, not by a dealer.
- Never make a field, a label or a placeholder for a credit application, a
  Social Security number or an ID scan.

## 3. Color

Warm Architectural Stone surfaces paired with Deep Prussian Blue for primary
actions, and a calm indigo-slate `agent` accent kept clearly distinct from
`brand`.

Contrast verified 2026-12-03 (WCAG 2.1 AA): every text and status foreground
passes `>= 4.5:1` on `surface-100`, `surface-200`, `surface-300`,
`surface-hover`, and `brand-tint` in both themes; every status color passes
`>= 4.5:1` on its own tint; `on-brand`, `on-won`, and `on-danger` pass
`>= 4.5:1` on their fills and hover fills; `line-strong` passes `>= 3.0:1` on
`surface-100` and `surface-200`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `surface-100` | `#fafaf8` | `#141413` | Page, tables, task lists, cards, inputs |
| `surface-200` | `#f2f1ed` | `#1c1c1a` | Sidebar, table headers, board columns, subtle panels |
| `surface-300` | `#e6e4de` | `#262623` | Neutral interactive controls, sidebar hover, stages not reached, company avatars |
| `surface-hover` | `#eceae4` | `#232320` | Row hover, menu item hover, secondary button hover |
| `line` | `#dfddd6` | `#32312d` | Hairline dividers, card edges, detail rail border. Decorative only |
| `line-strong` | `#827f77` | `#6f6d66` | Input, button, and checkbox borders (`>= 3:1` on `surface-100`/`200`) |
| `ink` | `#1c1b18` | `#eeede8` | Primary text |
| `ink-muted` | `#5c5a54` | `#a3a199` | Field names, timestamps, counts, `#tag` text, hints |
| `brand` | `#1b4d7a` | `#7cb4e8` | Primary button, links, current nav and tab, current stage, focus ring |
| `brand-hover` | `#143b5e` | `#96c4ee` | Primary button hover, link hover |
| `on-brand` | `#ffffff` | `#0d1b2a` | Text and icons on a `brand` or `brand-hover` fill |
| `brand-tint` | `#e5eef6` | `#1a2b3c` | Current nav item, selected row, stages passed, person avatars |
| `agent` | `#4c518f` | `#a6aaf0` | Agent metadata text, `bot` icon, agent avatar |
| `agent-tint` | `#ebecf7` | `#23253e` | Agent avatar background |
| `attention` | `#855200` | `#e8b34a` | Due today, needs attention |
| `attention-tint` | `#fbf0d8` | `#362a10` | Due-today chip, a research-built pack's source note |
| `won` | `#1f683a` | `#68cc8a` | A won deal, success icon, positive fill |
| `on-won` | `#ffffff` | `#0c2314` | Text and icons on a `won` fill |
| `won-tint` | `#dff1e5` | `#182e20` | Won exception chip, success notice |
| `danger` | `#b42318` | `#f4746a` | A lost deal, overdue, errors, destructive buttons |
| `danger-hover` | `#911b12` | `#f89088` | Destructive button hover |
| `on-danger` | `#ffffff` | `#2b0b08` | Text and icons on a `danger` or `danger-hover` fill |
| `danger-tint` | `#fbe5e3` | `#3a1d1a` | Lost and overdue exception chips, alert notice |

## 4. Type

Hanken Grotesk (SIL Open Font License), self-hosted as one variable woff2
file (`HankenGrotesk-Variable.woff2`) in `app/assets/fonts/` so nothing
depends on a hosted font service.

Strict 4-step dense-app scale (exempting the sidebar wordmark). **No text
smaller than `13px` anywhere in the UI.** Differentiate buttons, subheadings,
nav items, and table links through weight (`500` / `600`) and color rather
than inventing extra font sizes.

| Style | Size / line | Weight | Tracking | Use |
|---|---|---|---|---|
| `page-title` (`<h1>`) | 24 / 30px | 600 | `-0.025em` | A record's name, a list's title |
| `heading` | 15 / 22px | 600 | `-0.01em` | Sections, panels, board columns, dialog titles, a pack's name |
| `body` | 14 / 20px | 400 (500/600 emphasis) | `0` | Cells, field values, activity text, inputs, buttons, nav items, table links |
| `meta` | 13 / 18px | 500 | `0` | Table headers, field labels, timestamps, counts, hints, breadcrumbs, exception chips |

Use a style whole: `font: var(--type-body)`. Amounts, counts and dates take
`font-variant-numeric: tabular-nums`. Monospace is omitted from general UI
tokens; fall back to `ui-monospace, monospace` only where raw syntax is
strictly required (pack YAML validation snippets or raw external IDs).

## 5. Space, shape, and motion

4px base. Use only these steps.

| Token | Value | Use |
|---|---|---|
| `space-1` | 4px | Inside chips; icon to label |
| `space-2` | 8px | Cell padding (vertical); between cards |
| `space-3` | 12px | Cell padding (horizontal); inside a deal card |
| `space-4` | 16px | Panel padding; between form fields |
| `space-6` | 24px | Page margins; between sections |
| `radius-sm` | 4px | Checkboxes, progress track segments |
| `radius-md` | 6px | Buttons, inputs, deal cards, nav items, company avatars |
| `radius-lg` | 10px | Dialogs, panels, board columns, pack cards |
| `radius-full` | 999px | Person and agent avatars, interactive filter chips, semantic exception pills |
| `duration-fast` | 150ms | Hover, focus, disclosure, and tab transitions |
| `ease-out` | `cubic-bezier(0.22, 1, 0.36, 1)` | Deceleration curve for interactive transitions |

Only transition explicit properties (`background-color`, `border-color`,
`color`, `transform`, `opacity`). Under `@media (prefers-reduced-motion: reduce)`,
set `--duration-fast: 0ms`.

## 6. Patterns

Concrete specifications for every M1–M5 surface so milestones stay aligned.

- **App shell (M1):** a `224px` fixed sidebar on `surface-200` separated by a
  `1px solid var(--line)` right edge:
  - Header: `rapport-mark.svg` (24px, `fill: var(--brand)`) + wordmark.
  - Top of nav: global search trigger button showing `⌘K` / `/` hint.
  - Primary nav in fixed order with tabular counts: **Needs attention**,
    **Contacts**, **Companies**, **Deals**, **Tasks**. Current item is `brand`
    on `brand-tint`.
  - **Saved views** section below primary nav.
  - Footer: installed pack name and version, light / dark / system theme
    switcher, and the signed-in member.
  - **Keyboard shortcuts** (inactive while typing in an input): `/` or `⌘K`
    focus global search; `c` create on the current view; `g a` Needs
    attention, `g c` Contacts, `g o` Companies, `g d` Deals, `g t` Tasks.
- **Sign-in & first-run owner setup (M1):** calm centered layout on
  `surface-100` with `rapport-logo.svg` (`rapport-logo-on-dark.svg` in dark
  theme), zero marketing chrome. On first run (no users yet), the same
  centered screen creates the owner account and offers optional starter pack
  selection (defaulting to the general pack once M4 ships).
- **Page heading (M1):** breadcrumb in `meta`, the name in `page-title`, one
  short line of context if needed, then one primary button (`brand`), at most
  one secondary action, and a More menu. Archive lives in the More menu.
- **Record table (M1, views in M4):** edge-to-edge hairline rows on
  `surface-100` separated by `1px solid var(--line)` horizontal dividers — no
  outer rounded box. Above the table: saved views as tabs, active filters as
  removable interactive chips that read as a phrase (`Tag is wholesale`), and
  Sort, Columns, and `Save view` controls at the right, plus a tabular count
  summary (`42 contacts`). Column headers sit on `surface-200` in `meta`; the
  record name is the link; row hover uses `surface-hover`; selected rows use
  `brand-tint`. Neutral stages render as plain text (or subtle dot + text);
  tags render as quiet `#tag` inline text in `ink-muted`. Empty states show
  one plain sentence and a clear primary action (`Add a contact`, `Import CSV`,
  or `Load pack sample data`).
- **2-column record detail & inline edit (M1–M3):** a sticky `320px` left
  metadata rail separated from the main area by a single `1px solid var(--line)`
  vertical hairline (no boxed card around the rail). The rail holds core
  fields and grouped custom fields, each click-to-edit inline via Turbo
  Frame. The fluid right workspace holds the stage bar (on Deals), the pinned
  activity composer, the timeline, and linked records (Company, Deals, open
  Tasks).
- **Pinned activity composer & timeline (M2):** an inline composer pinned
  directly above the timeline with a segmented kind switcher
  (`Note | Call | Meeting | Message`), never hidden behind a modal. Below it,
  activities list newest-first on `surface-100` joined by a subtle vertical
  `1px solid var(--line)` hairline (not boxed). Each entry shows its kind
  icon, who wrote it, human-scannable absolute date (full ISO in `title`),
  and body text. Agent-authored entries show quiet typographic metadata
  (`bot` icon in `agent` color + `<Agent> · <Member>`), not a tinted pill.
- **Scalable stage bar (M2, tested against 10+ stages in M6):** never cram 10
  equal-width pills into one line. Use a compact segmented progress track
  (passed stages `brand-tint`, current stage `brand`, remaining stages
  `surface-300`) paired with a prominent current-stage selector dropdown and
  a one-click `Advance to [Next Stage]` primary action. Explicit `Mark as won`
  and `Mark as lost` actions sit alongside; marking lost captures the reason
  and date. Won and lost deals display their semantic exception state (`won`
  on `won-tint`, or `danger` on `danger-tint` with reason and date).
- **Open-stage deal board (M2):** columns on `surface-200` for **open stages
  only** — Won and Lost live in view tabs (and an optional drag-to-close drop
  bar shown while dragging), never bloating the live board. Each column has a
  sticky header showing stage name in `heading`, deal count, and tabular
  currency total; empty columns can collapse to a slim rail. Cards sit on
  `surface-100` with `1px solid var(--line)` edges. Dragging moves a deal
  between stages; the same move action is in the card menu for keyboards and
  touch devices.
- **Tasks & Needs attention (M2):** edge-to-edge hairline rows on
  `surface-100` (no outer box): checkbox, title, linked record, due date,
  owner. Overdue tasks carry a `danger` on `danger-tint` exception chip
  (`Overdue · 2d`); tasks due today carry `attention` on `attention-tint`
  (`Today`). "Needs attention" combines overdue and due-today tasks with open
  deals that have no next task.
- **Grouped custom fields (M3, M4):** rendered by the same field and detail
  components as built-in fields. An optional `group:` key on field
  definitions in `fields.yml` renders collapsible or hairline-divided
  sections in the detail rail and 2-column form grids so packs with 25+
  fields stay scannable. Pack attribution appears once at the group or
  section level (or via a subtle tooltip) instead of repeating a package icon
  on every field.
- **Pack card & pre-install preview (M4):** each pack card shows name,
  version, description, and counts of what it adds (pipelines/stages, fields,
  views, templates, sample records), with an expandable pre-install preview
  listing the stages, grouped fields, message templates, and sample rows
  before install. A research-built pack shows its source note on
  `attention-tint`.
- **CSV import stepper (M5):** a 3-step flow:
  1. **Upload:** choose CSV file and record type.
  2. **Column mapping:** map CSV columns to core or custom fields with a live
     sample-row preview and a clear indicator of which column maps to the
     `external_id` duplicate key.
  3. **Dry-run & import:** show exact counts (to create, to update, skipped
     with row-level error messages) before confirming the import.
- **Responsive & phone layouts (`< 960px` / `< 640px`):**
  - Below `960px`: the sidebar collapses into a slide-over drawer behind a
    sticky mobile top bar (menu button, page title, search trigger, primary
    `+` action). The 2-column record detail stacks vertically with a
    collapsible metadata summary above the workspace.
  - Below `640px`: record tables switch to scannable single-column hairline
    cards; the Deal Board switches to a stage-picker dropdown + single-column
    list on touch devices; all interactive controls meet a `44px` minimum
    touch target.
- **Avatars:** a person is a circle with initials on `brand-tint`; a company
  is a rounded square on `surface-300`; an agent is a circle on `agent-tint`.
- **Focus:** a `2px` `brand` ring (`outline-offset: 2px`) on every focusable
  control, never removed.
- **Icons:** Lucide (ISC), vendored as SVG files in `app/assets/images/icons/`
  and rendered inline so they take `currentColor`. Fixed meanings: `users`
  contacts, `building-2` companies, `handshake` deals, `list-checks` tasks,
  `circle-alert` needs attention, `package` a pack, `bookmark` a saved view,
  `bot` an agent. A pack ships no icons.

## 7. Starting tokens.css

Drop this in as `app/assets/stylesheets/tokens.css` at M0 and treat it as the
source of truth. Consider a test that fails if any other stylesheet contains
a hex color.

```css
:root, [data-theme="light"] {
  color-scheme: light;
  --surface-100: #fafaf8;
  --surface-200: #f2f1ed;
  --surface-300: #e6e4de;
  --surface-hover: #eceae4;
  --line: #dfddd6;
  --line-strong: #827f77;
  --ink: #1c1b18;
  --ink-muted: #5c5a54;
  --brand: #1b4d7a;
  --brand-hover: #143b5e;
  --on-brand: #ffffff;
  --brand-tint: #e5eef6;
  --agent: #4c518f;
  --agent-tint: #ebecf7;
  --attention: #855200;
  --attention-tint: #fbf0d8;
  --won: #1f683a;
  --on-won: #ffffff;
  --won-tint: #dff1e5;
  --danger: #b42318;
  --danger-hover: #911b12;
  --on-danger: #ffffff;
  --danger-tint: #fbe5e3;
}
[data-theme="dark"] {
  color-scheme: dark;
  --surface-100: #141413;
  --surface-200: #1c1c1a;
  --surface-300: #262623;
  --surface-hover: #232320;
  --line: #32312d;
  --line-strong: #6f6d66;
  --ink: #eeede8;
  --ink-muted: #a3a199;
  --brand: #7cb4e8;
  --brand-hover: #96c4ee;
  --on-brand: #0d1b2a;
  --brand-tint: #1a2b3c;
  --agent: #a6aaf0;
  --agent-tint: #23253e;
  --attention: #e8b34a;
  --attention-tint: #362a10;
  --won: #68cc8a;
  --on-won: #0c2314;
  --won-tint: #182e20;
  --danger: #f4746a;
  --danger-hover: #f89088;
  --on-danger: #2b0b08;
  --danger-tint: #3a1d1a;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --surface-100: #141413;
    --surface-200: #1c1c1a;
    --surface-300: #262623;
    --surface-hover: #232320;
    --line: #32312d;
    --line-strong: #6f6d66;
    --ink: #eeede8;
    --ink-muted: #a3a199;
    --brand: #7cb4e8;
    --brand-hover: #96c4ee;
    --on-brand: #0d1b2a;
    --brand-tint: #1a2b3c;
    --agent: #a6aaf0;
    --agent-tint: #23253e;
    --attention: #e8b34a;
    --attention-tint: #362a10;
    --won: #68cc8a;
    --on-won: #0c2314;
    --won-tint: #182e20;
    --danger: #f4746a;
    --danger-hover: #f89088;
    --on-danger: #2b0b08;
    --danger-tint: #3a1d1a;
  }
}
@font-face {
  font-family: "Hanken Grotesk";
  src: url("HankenGrotesk-Variable.woff2") format("woff2");
  font-weight: 100 900;
  font-style: normal;
  font-display: swap;
}
:root {
  --font-sans: "Hanken Grotesk", system-ui, sans-serif;

  --type-page-title: 600 24px/30px var(--font-sans);
  --type-heading: 600 15px/22px var(--font-sans);
  --type-body: 400 14px/20px var(--font-sans);
  --type-meta: 500 13px/18px var(--font-sans);
  --tracking-page-title: -0.025em;
  --tracking-heading: -0.01em;

  --space-1: 4px;
  --space-2: 8px;
  --space-3: 12px;
  --space-4: 16px;
  --space-6: 24px;
  --radius-sm: 4px;
  --radius-md: 6px;
  --radius-lg: 10px;
  --radius-full: 999px;

  --duration-fast: 150ms;
  --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
}
@media (prefers-reduced-motion: reduce) {
  :root {
    --duration-fast: 0ms;
  }
}
```

## 8. Still open

All v1 design questions are resolved (accent decided as Deep Prussian Blue on
Warm Architectural Stone; pack pre-install preview, CSV import stepper, and
responsive/phone layouts specified in §6). Genuine post-v1 questions remain:

- Navigation and detail patterns for pack-defined custom record types (v2,
  `docs/PLAN.md` §3 row 20).
- Chart and report color tokens if dashboards land after v1 (§3 row 19).
