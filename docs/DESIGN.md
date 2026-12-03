# rapport: Design

How rapport looks and talks. Status: **starter**, written 2026-12-03 before any
UI code exists. Every value here is a proposal. Once
`app/assets/stylesheets/tokens.css` exists, that file is the source of truth
for values; keep this doc for the names and the rules.

## 1. Principles

- **The core has no trade in it, and neither does the design.** No color,
  icon, label or layout may assume a line of work. A pack changes stage
  names, field labels and views, never a style.
- **One color to act on.** `brand` (indigo) marks the one primary button on a
  page, links, the current nav item and view tab, the current stage and focus.
- **A stage is a position, not a color.** A pack can define any number of
  stages, so stage chips are neutral. Only the two endings have a color:
  `won` and `danger` (lost).
- **Attention is amber, overdue is red, and both carry words.** Never a
  colored dot alone.
- **Custom fields look like any other field.** A small pack mark beside the
  label says where a field came from; nothing else is different.
- **Agents are members' tools, marked by one color.** Anything an agent wrote
  through the CLI or MCP carries "Claude · Keith" in `agent` on `agent-tint`,
  the same slate blue as techat and Cairn.
- **One surface per thing.** Borders, not shadows; no box inside a box.
- **Light and dark from day one.** Every color is a token with both values.

## 2. Words

- Core words: contact, company, deal, pipeline, stage, activity (call, note,
  meeting, message), task, tag, custom field, saved view, pack, owner, member.
- **No trade words in `app/` or `lib/`, so none in the core UI.** "Vehicle",
  "listing", "job" appear only when the installed pack supplied that label.
  Show pack-supplied names exactly as written.
- A deal ends as **won** or **lost**. Not "closed".
- Records are **archived**, not deleted.
- Sentence case, short, plain: "Add a contact", "Move to Proposal", "Mark as
  won".
- Dates are absolute: `2026-12-03` for due dates, `2026-12-03 14:02` in a
  timeline. Never "2 days ago".
- Amounts carry their currency, use tabular figures and align right:
  `$4,200.00`.
- An empty value says "None". An empty list is one sentence: "No deals in
  this stage."
- Errors name what to fix. From a pack: file, line and what to change, the
  same words `bin/rapport` prints.
- Wherever the auto-dealer pack is described, say it was built from public
  research, not by a dealer.
- Never make a field, a label or a placeholder for a credit application, a
  Social Security number or an ID scan.

## 3. Color

Contrast checked 2026-12-03: every text color passes 4.5:1 on `surface-100`,
`surface-200`, `surface-300` and `brand-tint` in both themes; each status
color passes 4.5:1 on its own tint; `line-strong` passes 3:1 on `surface-100`
and `surface-200`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `surface-100` | `#f8f8fa` | `#15151a` | Page, tables, cards, inputs |
| `surface-200` | `#efeff3` | `#1d1d24` | Sidebar, table headers, board columns, row hover |
| `surface-300` | `#e3e3ea` | `#282831` | Neutral chips and tags, sidebar hover, stages not reached |
| `line` | `#dcdce4` | `#32323d` | Dividers, card edges. Decorative only |
| `line-strong` | `#82829a` | `#6d6d80` | Input, button, checkbox borders |
| `ink` | `#1b1b22` | `#ececf1` | Primary text |
| `ink-muted` | `#5a5a69` | `#a3a3b3` | Field names, timestamps, counts |
| `brand` | `#4a3fb5` | `#a9a3f7` | Primary button, links, current nav and tab, current stage, focus |
| `on-brand` | `#ffffff` | `#14122b` | Text on a brand fill |
| `brand-tint` | `#e8e6fa` | `#2a2752` | Current nav item, selected row, stages passed, person avatars |
| `agent` | `#3a5f8f` | `#8fb3e6` | Agent chip text and avatar |
| `agent-tint` | `#e3ebf5` | `#1f2b3b` | Agent chip and avatar background |
| `attention` | `#855600` | `#e8b34a` | Due today, needs attention |
| `attention-tint` | `#fbf0d9` | `#3a2d10` | Attention chip, a pack's source note |
| `won` | `#2a6936` | `#6fcf87` | A won deal, a success notice's icon |
| `won-tint` | `#dcefdd` | `#1c3324` | Won chip, Won column, success notice |
| `danger` | `#b42318` | `#f97066` | A lost deal, overdue, errors, destructive buttons |
| `on-danger` | `#ffffff` | `#2a0b08` | Text on a danger fill |
| `danger-tint` | `#fbe4e1` | `#3d1f1b` | Lost and overdue chips, Lost column, alert notice |

## 4. Type

Hanken Grotesk (SIL Open Font License), self-hosted as one variable woff2
file in `app/assets/fonts` so nothing depends on a hosted font service.

| Style | Size / line | Weight | Use |
|---|---|---|---|
| `display` | 28 / 34px | 600 | A record's name, a list's title |
| `title` | 20 / 26px | 600 | Sections, dialog titles |
| `heading` | 15 / 22px | 600 | Board columns, panel titles, a pack's name |
| `body` | 14 / 20px | 400 | Cells, field values, activity text, inputs |
| `label` | 12 / 16px | 500 | Field names, table headers, chips, timestamps |

Use a style whole: `font: var(--type-body)`. Amounts, counts and dates take
`font-variant-numeric: tabular-nums`.

## 5. Space and shape

4px base. Use only these steps.

| Token | Value | Use |
|---|---|---|
| `space-1` | 4px | Inside chips; icon to label |
| `space-2` | 8px | Cell padding (vertical); between cards |
| `space-3` | 12px | Cell padding (horizontal); inside a deal card |
| `space-4` | 16px | Panel padding; between form fields |
| `space-6` | 24px | Page margins; between sections |
| `radius-sm` | 4px | Stage chips, checkboxes |
| `radius-md` | 6px | Buttons, inputs, deal cards, nav items, company avatars |
| `radius-lg` | 10px | Tables, panels, board columns |
| `radius-full` | 999px | Person avatars, tags, ends of the stage bar |

## 6. Patterns (firm up as each milestone builds them)

- **App shell (M1):** a 224px sidebar on `surface-200`: wordmark, then
  Needs attention, Contacts, Companies, Deals, Tasks in that fixed order with
  counts, then saved views, then the installed pack's name and version and
  the signed-in member. The current item is `brand` on `brand-tint`. Below
  960px it is a drawer.
- **Page heading (M1):** breadcrumb, the name in `display`, one line about
  it, then one primary button, at most one other, and a More menu. Archive
  lives in the menu.
- **Record table (M1, views in M4):** saved views as tabs, filters as
  removable chips that read as a phrase ("Tag is wholesale"), Sort, Columns
  and "Save view" at the right. Header on `surface-200` in `label`; the name
  is the link; a selected row is `brand-tint`. Say how many are showing.
- **Deal board (M2):** one column per stage on `surface-200`, cards on
  `surface-100`. The column head shows name, count and total. Won and Lost
  columns take their tints. Dragging moves a deal; the same move is in the
  card's menu for keyboards and phones.
- **Stage bar (M2):** on a deal's page. Passed stages `brand-tint`, the
  current one `brand`, the rest neutral. Won ends in `won`; lost stops where
  it was lost, in `danger`, with the reason and date.
- **Timeline (M2):** activities newest first, each with its kind's icon, who,
  when (absolute) and text. On the page background with a hairline joining
  entries; not boxed.
- **Tasks (M2):** checkbox, title, the record it is about, due date, owner.
  Overdue is `danger` with the date, due today is `attention`. "Needs
  attention" is this list filtered, plus deals with no next task.
- **Custom fields (M3):** rendered by the same field and detail components
  as built-in fields, with the pack mark after the label.
- **Pack card (M4):** name, version, description and what it adds in counts.
  A research-built pack shows its source note on `attention-tint`.
- **Avatars:** a person is a circle with initials on `brand-tint`; a company
  is a rounded square on `surface-300`; an agent is a circle on `agent-tint`.
- **Focus:** a 2px `brand` ring on every focusable control, never removed.
- **Icons:** Lucide (ISC), vendored as SVG files and rendered inline so they
  take the text color. Fixed meanings: `users` contacts, `building-2`
  companies, `handshake` deals, `list-checks` tasks, `circle-alert` needs
  attention, `package` a pack, `bookmark` a saved view, `bot` an agent.
  A pack ships no icons.

## 7. Starting tokens.css

Drop this in as `app/assets/stylesheets/tokens.css` at M0 and treat it as the
source of truth. Consider a test that fails if any other stylesheet contains
a hex color.

```css
:root, [data-theme="light"] {
  color-scheme: light;
  --surface-100: #f8f8fa; --surface-200: #efeff3; --surface-300: #e3e3ea;
  --line: #dcdce4; --line-strong: #82829a;
  --ink: #1b1b22; --ink-muted: #5a5a69;
  --brand: #4a3fb5; --on-brand: #ffffff; --brand-tint: #e8e6fa;
  --agent: #3a5f8f; --agent-tint: #e3ebf5;
  --attention: #855600; --attention-tint: #fbf0d9;
  --won: #2a6936; --won-tint: #dcefdd;
  --danger: #b42318; --on-danger: #ffffff; --danger-tint: #fbe4e1;
}
[data-theme="dark"] {
  color-scheme: dark;
  --surface-100: #15151a; --surface-200: #1d1d24; --surface-300: #282831;
  --line: #32323d; --line-strong: #6d6d80;
  --ink: #ececf1; --ink-muted: #a3a3b3;
  --brand: #a9a3f7; --on-brand: #14122b; --brand-tint: #2a2752;
  --agent: #8fb3e6; --agent-tint: #1f2b3b;
  --attention: #e8b34a; --attention-tint: #3a2d10;
  --won: #6fcf87; --won-tint: #1c3324;
  --danger: #f97066; --on-danger: #2a0b08; --danger-tint: #3d1f1b;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --surface-100: #15151a; --surface-200: #1d1d24; --surface-300: #282831;
    --line: #32323d; --line-strong: #6d6d80;
    --ink: #ececf1; --ink-muted: #a3a3b3;
    --brand: #a9a3f7; --on-brand: #14122b; --brand-tint: #2a2752;
    --agent: #8fb3e6; --agent-tint: #1f2b3b;
    --attention: #e8b34a; --attention-tint: #3a2d10;
    --won: #6fcf87; --won-tint: #1c3324;
    --danger: #f97066; --on-danger: #2a0b08; --danger-tint: #3d1f1b;
  }
}
@font-face {
  font-family: "Hanken Grotesk";
  src: url("HankenGrotesk-Variable.woff2") format("woff2");
  font-weight: 100 900; font-style: normal; font-display: swap;
}
:root {
  --font-sans: "Hanken Grotesk", system-ui, sans-serif;
  --font-mono: ui-monospace, "SF Mono", Menlo, Consolas, monospace;

  --type-display: 600 28px/34px var(--font-sans);
  --type-title: 600 20px/26px var(--font-sans);
  --type-heading: 600 15px/22px var(--font-sans);
  --type-body: 400 14px/20px var(--font-sans);
  --type-label: 500 12px/16px var(--font-sans);

  --space-1: 4px; --space-2: 8px; --space-3: 12px; --space-4: 16px; --space-6: 24px;
  --radius-sm: 4px; --radius-md: 6px; --radius-lg: 10px; --radius-full: 999px;
}
```

## 8. Still open

- Whether indigo is the accent for good.
- How a pack's templates and sample data are shown before install.
- The CSV import screen (column mapping and preview, M5).
- Phone layouts beyond the sidebar drawer.
