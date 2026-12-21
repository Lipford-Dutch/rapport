# rapport: Design

How rapport looks and talks. Status: the v0.2.1 visual foundation (M9:
Architectural Mineral surfaces, Prussian Ink accents, a five-layer elevation
scale), with the patterns of the 2026-12-21 build run, updated 2026-12-21.
`app/assets/stylesheets/tokens.css` is the source of truth for values; this
doc keeps the names, rules and patterns. The raw assets the app copied from
(font, Lucide icons, logos, app icons) stay in `docs/design/`.

## 1. Principles

- **The core has no trade in it, and neither does the design.** No color,
  icon, label or layout may assume a line of work. A pack changes stage
  names, field labels, field groups and views, never a style.
- **One color to act on.** `brand` (Deep Prussian Blue) marks the one primary
  button on a page, links, the current nav item and view tab, the current
  stage, and focus.
- **A stage is a position, not a color.** A pack can define any number of
  stages, so neutral stages render as plain text, with no dot (a dot of the
  same grey on every stage carries nothing). Only the two endings have a
  color: `won` and `danger` (lost).
- **Attention is amber, overdue is red, and both carry words.** Never a
  colored dot alone.
- **Restrain chips and pills.** Reserve bordered/capsule chips for
  **interactive controls** (removable filter chips, tag inputs) and
  **semantic exception states** (`Won`, `Lost`, `Overdue`, `Due today`).
  Neutral stages render as plain text; tags render as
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
  horizontal dividers — no outer rounded box around tables or task lists, and
  no card-in-card nesting. Shadows follow the elevation table in §5: a
  hairline `shadow-xs` on controls, `shadow-md`/`shadow-lg` only on layers
  that float above the page (menus, dialogs, the sign-in card).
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
- **Dates are human-scannable and absolute** in the web UI, always with the
  year, in the app's time zone (`RAPPORT_TIME_ZONE`): `Dec 3, 2026` for dates
  and `Dec 3, 2026 · 2:02 PM` (12-hour clock) in timelines (M10). A time with
  the clock carries the `local-time` controller, which rewrites it in the
  browser's zone. The `<time>` holds ISO 8601 in `datetime` and a readable
  `Dec 3, 2026 at 2:02 PM EST` in `title`; CLI output and JSON stay ISO 8601
  UTC.
  Pair task due dates with explicit status text (`Overdue · 2d`, `Today`)
  rather than vague relative timestamps like "2 days ago".
- Amounts carry their currency, use tabular figures and align right:
  `$4,200.00`. The workspace currency (Settings > General) sets the symbol,
  separators and decimals (`4.200,00 €`); views write amounts through
  `number_to_currency` or `money`, never a literal `$`.
- An empty value says "None" beside its label (detail pages, the rail); an
  empty cell in a list or table is blank. An empty list is one plain sentence plus a
  clear primary action (for example, "No deals in this stage." or "No
  contacts yet." with "Add a contact").
- Errors name what to fix. From a pack: file, line and what to change, the
  same words `bin/rapport` prints.
- Wherever the auto-dealer pack is described, say it was built from public
  research, not by a dealer.
- Never make a field, a label or a placeholder for a credit application, a
  Social Security number or an ID scan.

## 3. Color

Architectural Mineral surfaces (cool, quiet greys with a gallery-white
`surface-100`) paired with Prussian Ink for primary actions, and a calm
indigo `agent` accent kept clearly distinct from `brand`.

Contrast verified 2026-12-08 (WCAG 2.1 AA, computed from the token values):
every text and status foreground (`ink`, `ink-secondary`, `ink-muted`,
`brand`, `agent`, `attention`, `won`, `danger`) passes `>= 4.5:1` on
`surface-canvas`, `surface-100`, `surface-200`, `surface-300`,
`surface-hover`, and `brand-tint` in both themes (lowest: `ink-muted` on
`surface-300`, 4.72:1 light, 5.13:1 dark); every status color passes
`>= 4.5:1` on its own tint and `brand` on `brand-tint-strong`; `on-brand`,
`on-won`, and `on-danger` pass `>= 4.5:1` on their fills and hover fills;
`line-strong` passes `>= 3.0:1` on `surface-100`, `surface-200`, and
`surface-canvas` (lowest 3.31:1). `line-control` is a soft edge (about
1.5:1) for inputs, secondary buttons and the search trigger: those controls
are identified by their label, shadow and fill, and hover to `line-strong`
and focus to `brand` plus `focus-ring`. Native checkboxes and radios take
`accent-color: var(--brand)`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `surface-canvas` | `#f5f6f8` | `#0f1115` | Behind elevated sheets: sign-in and first-run setup |
| `surface-100` | `#ffffff` | `#15181e` | Page, tables, task lists, cards, inputs, menus, dialogs |
| `surface-200` | `#f1f3f6` | `#1c2028` | Sidebar, table headers, board columns, segmented track |
| `surface-300` | `#e5e8ee` | `#252b36` | Neutral chips, sidebar hover, stages not reached, company avatars |
| `surface-hover` | `#eef1f5` | `#212630` | Row hover, menu item hover, secondary and quiet button hover |
| `surface-logo` | `#ffffff` | `#f5f6f8` | A light tile behind uploaded logos, in both themes |
| `line` | `#e2e6ed` | `#282e3a` | Hairline dividers, card and menu edges, active segment edge. Decorative only |
| `line-control` | `#c8cfd9` | `#3a4252` | Resting edge of inputs, secondary buttons, search trigger |
| `line-strong` | `#7c8696` | `#6f798c` | Hovered control edges, task checkboxes (`>= 3:1`) |
| `ink` | `#14181f` | `#eef1f6` | Primary text |
| `ink-secondary` | `#434c5c` | `#c3cbd8` | Supporting text that is more than metadata |
| `ink-muted` | `#5c6678` | `#929cad` | Field names, timestamps, counts, `#tag` text, hints, the app version |
| `brand` | `#164e7d` | `#73b5f4` | Primary button, links, current nav and tab, current stage, focus |
| `brand-hover` | `#103c61` | `#92c7f8` | Primary button hover, link hover |
| `brand-mid` | `#5b98d1` | `#376899` | Non-text accents between `brand` and its tints (progress, charts) |
| `on-brand` | `#ffffff` | `#0a1929` | Text and icons on a `brand` or `brand-hover` fill |
| `brand-tint` | `#e7f0f9` | `#17293d` | Current nav item, selected row, stages passed, person avatars |
| `brand-tint-strong` | `#d2e4f5` | `#203b58` | A stronger selected or pressed tint |
| `agent` | `#4b4fa3` | `#a6aaf5` | Agent metadata text, `bot` icon, agent avatar |
| `agent-tint` | `#ececfb` | `#212442` | Agent avatar background |
| `attention` | `#8a4f00` | `#f0b748` | Due today, needs attention |
| `attention-tint` | `#fef3dc` | `#33260f` | Due-today chip, a research-built pack's source note |
| `won` | `#17693a` | `#5fd18b` | A won deal, success icon, positive fill |
| `won-hover` | `#11532d` | `#7ee0a3` | Won button hover |
| `on-won` | `#ffffff` | `#092113` | Text and icons on a `won` or `won-hover` fill |
| `won-tint` | `#e3f5ea` | `#152d1f` | Won exception chip, success notice |
| `danger` | `#b8231a` | `#f67870` | A lost deal, overdue, errors, destructive buttons |
| `danger-hover` | `#951b14` | `#fa968f` | Destructive button hover |
| `on-danger` | `#ffffff` | `#290907` | Text and icons on a `danger` or `danger-hover` fill |
| `danger-tint` | `#fde9e7` | `#381b1a` | Lost and overdue exception chips, alert notice |

Semantic chips add a tinted `1px` edge mixed from their own color, never a
new literal: `border: 1px solid color-mix(in srgb, var(--won) 28%,
transparent)`. Neutral chips mix `ink` at 8%.

## 4. Type

Hanken Grotesk (SIL Open Font License), self-hosted as one variable woff2
file (`HankenGrotesk-Variable.woff2`) in `app/assets/fonts/` so nothing
depends on a hosted font service.

Strict 4-step dense-app scale (exempting the sidebar wordmark, `700 17/20px`).
`body` is rendered with `-webkit-font-smoothing: antialiased`. **No text
smaller than `13px` anywhere in the UI.** Differentiate buttons, subheadings,
nav items, and table links through weight (`500` / `600`) and color rather
than inventing extra font sizes.

| Style | Size / line | Weight | Tracking | Use |
|---|---|---|---|---|
| `page-title` (`<h1>`) | 26 / 32px | 700 | `-0.03em` | A record's name, a list's title |
| `heading` | 16 / 22px | 600 | `-0.015em` | Sections, panels, board columns, dialog titles, a pack's name |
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
| `radius-lg` | 10px | Menus and popovers, panels, board columns, pack cards |
| (literal) | 12px / 14px | The search dialog / the sign-in and setup card |
| `radius-full` | 999px | Person and agent avatars, interactive filter chips, semantic exception pills |
| `duration-fast` | 150ms | Hover, focus, disclosure, and tab transitions |
| `ease-out` | `cubic-bezier(0.22, 1, 0.36, 1)` | Deceleration curve for interactive transitions |

### Elevation

Five layers. Shadows are tokens with a light and a dark value (dark shadows
are deeper and add a faint light ring so edges read on dark surfaces).

| Layer | Token | Use |
|---|---|---|
| 0 Flat | none | Page, tables, task lists, the sidebar, detail rail |
| 1 Control | `shadow-xs` | Secondary and primary buttons, inputs and selects, the search trigger, the active segment |
| 2 Raised | `shadow-sm` | Cards that lift on the page (reserved; deal cards adopt it in M13) |
| 3 Floating | `shadow-md` | Menus and popovers (`.menu__list`, `.menu__panel`), the sign-in and setup card |
| 4 Overlay | `shadow-lg` + `backdrop` | The search dialog over a `4px` blurred backdrop; the mobile drawer backdrop |

Focus on inputs is `border-color: var(--brand)` plus `box-shadow:
var(--shadow-xs), var(--focus-ring)`, with a transparent outline kept for
forced-colors mode; every other control keeps the `2px` `brand` outline.

Only transition explicit properties (`background-color`, `border-color`,
`box-shadow`, `color`, `transform`, `opacity`). Under `@media (prefers-reduced-motion: reduce)`,
set `--duration-fast: 0ms`.

## 6. Patterns

Concrete specifications for every M1–M5 surface so milestones stay aligned.

- **App shell (M1, M9):** a `240px` sidebar on `surface-200` separated by a
  `1px solid var(--line)` right edge. It is sticky and exactly one viewport
  tall (`position: sticky; top: 0; height: 100dvh; overflow: hidden`): the
  brand stays pinned at the top, the footer at the bottom, and only the
  middle `.sidebar__scroll` scrolls. The main area pads `28px 32px` on
  desktop, `24px` below `960px` and `16px` below `640px`.
  - Header: `rapport-mark.svg` (28px, `fill: var(--brand)`) + bold
    `17/20px` wordmark, with the app version (`v` plus
    `Rapport::VERSION`) directly beneath it in `.sidebar__version` (`meta`,
    `ink-muted`, tabular numbers).
  - Top of nav: global search trigger (`surface-100`, `line-control`,
    `shadow-xs`) showing the `/` hint.
  - Primary nav in fixed order with tabular counts: **Today**,
    **Contacts**, **Companies**, **Deals**, **Tasks**. Current item is `brand`
    on `brand-tint`.
  - **Saved views** section below primary nav.
  - Then **Reports**, **Templates**, **Schedules** and one **Settings** entry
    (`settings` icon), current on the Settings page and on every page of its
    sections. Nothing else: with saved views folded the sidebar does not
    scroll at `1366×768`.
  - Footer: the signed-in member (a link to their account page) and sign
    out. The light / dark / system theme switch lives on the account page,
    the installed packs on Settings → Packs.
  - **Keyboard shortcuts** (inactive while typing in an input): `/` or `⌘K`
    focus global search; `c` create on the current view; `g a` Today,
    `g c` Contacts, `g o` Companies, `g d` Deals, `g t` Tasks;
    `?` opens a small dialog (the search dialog's look, `heading` title, a
    two-column list of `kbd` keys and what they do) listing the shortcuts the
    page has. The search dialog's footer (`meta`, `ink-muted`, a hairline
    above) mentions `?`.
- **Settings:** one page (`/settings`) lists the sections a member may open
  as hairline rows (icon, name in `body` 600, one line in `meta`
  `ink-muted`, a chevron); members see only theirs. Every section page keeps
  its own address and sits beside a `200px` list of the sections (current
  one `brand` on `brand-tint`, like the sidebar), which becomes one row of
  underlined tabs below `960px`; its breadcrumb starts at **Settings**. The
  sections come from one list in `SettingsHelper`; a new settings page adds
  an entry there. A section page has one shape: the page heading with a
  one-line subtitle and one primary **Add …** button that jumps to the add
  form, then the list of what exists (a hairline table or rows), then the
  add form in its own section at the end. Webhooks has Outbound and Inbound
  as two tabs over two pages. Rarely needed options sit under a quiet
  **Advanced** disclosure, one plain sentence each.
- **Owners-only and not-found pages:** inside the app shell, a `circle-alert`
  in `attention`, a `page-title` heading ("Only owners can open this", or
  "That page is not here"), one or two sentences in `ink-secondary` (the
  owners by name, when refused) and a primary **Go to Today**. The status
  stays 403 or 404; JSON and Turbo Stream requests get a bare status. The
  static `public/*.html` pages (400, 404, 422, 500, unsupported browser) are
  the sign-in card on `surface-canvas` with the mark and the wordmark, a
  sentence and **Go to rapport**, in both colour schemes from the token
  values, with no external asset.
- **Sign-in & first-run owner setup (M1, M9):** a calm centered card
  (`surface-100`, `1px solid var(--line)`, `14px` radius, `32px` padding,
  `shadow-md`) on `surface-canvas` with `rapport-logo.svg` (`rapport-logo-on-dark.svg` in dark
  theme), zero marketing chrome. On first run (no users yet), the same
  centered screen creates the owner account and offers optional starter pack
  selection (defaulting to the general pack once M4 ships).
- **Page heading (M1):** breadcrumb in `meta`, the name in `page-title`, one
  short line of context if needed, then one primary button (`brand`), at most
  one secondary action, and a More menu. Archive lives in the More menu.
- **Buttons (M9):** four tiers. Primary (`.button--primary`, `brand` fill,
  `shadow-xs`), secondary (`.button`, `surface-100`, `line-control` edge,
  `shadow-xs`), quiet (`.button--quiet`, transparent, `surface-hover` on
  hover, for toolbars and utility icons), and danger (`.button--danger`
  outlined, `.button--danger-solid` filled).
- **Menus and popovers (M9):** `<details class="menu">` with a `.menu__list`
  or `.menu__panel` on `surface-100`, `line` edge, `radius-lg`, `shadow-md`.
  The `menu` Stimulus controller on `<body>` closes an open menu on a click
  outside it, on `Esc` (returning focus to its summary), and when another
  menu opens. Inside anything that scrolls (a table, the board) use a native
  `popover` (`.popover`, `popover` controller) instead: the top layer is never
  clipped.
- **Search dialog (M9):** `12px` radius, `shadow-lg`, a `48px` input row,
  over a `backdrop` with `backdrop-filter: blur(4px)`.
- **Record table (M1, views in M4):** edge-to-edge hairline rows on
  `surface-100` separated by `1px solid var(--line)` horizontal dividers — no
  outer rounded box. Above the table: the built-in tabs, then a **Views**
  menu holding the saved views (My views, Team views, New view; the open view
  also shows as a tab with a `bookmark`), active filters as
  removable interactive chips that read as a phrase (`Tag is wholesale`), and
  quiet Filter, Tag, Columns, and `Save view` controls at the right (active
  ones in `brand-tint` / `brand`), with Import CSV and Export CSV behind a `⋯`
  More menu, plus a tabular count summary (`42 contacts`). Column headers sit
  on `surface-canvas` in `meta`; cells are `10px 14px` with rows at least
  `44px`. The whole row opens the record (M10, `row-link` controller; text
  selection, Ctrl/Cmd-click and inner links are respected) while the record
  name stays a real link in `ink`, weight 600, turning `brand` on row hover.
  Secondary links in a row (`.table__link`: a contact, a company, a website
  shown without `https://`) are `ink-secondary`, weight 500, and underline in
  `brand` only when hovered themselves. Row hover uses `surface-hover`;
  selected rows use `brand-tint`. Neutral stages render as plain text;
  tags render as quiet `#tag` inline text in `ink-muted`. Empty states show
  one plain sentence and a clear primary action (`Add a contact`, `Import CSV`,
  or `Load pack sample data`).
  - **Fit a laptop (`.table--fit`):** the default columns of Contacts,
    Companies and Deals fit at `1280px` without sideways scrolling. Columns
    size to what they hold (cells `10px` each side here, headers may wrap). A
    long cell asks for its whole text but gives way, down to a floor, when the
    columns do not fit: company, title, a deal's contact and tags first (floor
    `2.5rem`), then a phone or an owner (`7rem`), an email (`17rem`) and the
    record name (`16rem`, `19rem` on deals) last. A cut cell ends in an
    ellipsis with its full value in a `title`. Values, dates and stages are
    never cut. More columns than can give way scroll sideways under a soft edge
    shadow (a scroll-driven animation on the wrapper's `::before`/`::after`,
    from `backdrop`) at the side with more. Updated is not a default column;
    it shows when sorted by or chosen.
  - **Phones:** a row with no figure beside the name gives the name the row's
    whole width; a name too long for it ends in an ellipsis at the row's edge.
  - **Sortable headers** carry an `arrow-up-down` icon: hidden until the
    heading is hovered or focused (`opacity: 0.45`), solid on the sorted
    column, which also carries `aria-sort`. In a `.table--fit` list it sits in
    the cell's padding, so it costs no width.
  - **The bulk bar** lies over the toolbar above the table in a slot of no
    height, and sticks to the top of the window once the table scrolls up:
    ticking a row never moves the rows.
  - **A filter that cannot work** (text on a number, a date that is not a
    date) matches nothing, and a one-line note on `attention-tint` with
    `circle-alert` above the table says which filter and why.
- **Typed filter controls:** the Filter menu (`280px`) and each row of the
  saved-view form show Field, Condition and Value; Condition and Value follow
  the field's kind: a date input with a select of relative days beside it
  (`@today`, `@today-7`, `@today+7` …), a number input for numbers and money,
  a select for stages, owners (Me first), pipelines, statuses, tags and select
  options, Yes/No for a checkbox, text otherwise. Without JavaScript the
  value is a plain text input. A value that cannot fit its field is refused
  beside the field, as any form error. Chips read as a phrase in the field's
  own terms ("Expected close is before Jan 5, 2027", "Owner is me").
- **Column chooser:** the Columns menu (`240px`) lists every built-in and
  custom column as checkboxes in a scrolling list (at most `320px` or 55% of
  the window), Name ticked and `ink-muted` because it cannot be removed, then
  Apply and a quiet Reset to default. The saved-view form shows the same
  choice as a grid of checkboxes (`175px` columns, two on a phone) under
  meta headings, beside a three-up row of Sort by, Direction and Group rows by.
- **Duplicates page:** a hairline list of pairs, strongest first; each pair
  has a header (what matched, in `meta` `ink-muted`; **Merge…** and a quiet
  **Not duplicates**) above the two records side by side (avatar and name in
  `brand`, 600, then their facts as `meta` term and value, cut with an
  ellipsis). The records stack on a phone, where the buttons are 44px tall.
- **Search results:** each result is the record's name and a one-line
  summary of the fields a reader expects for its kind; when the match came
  from elsewhere (a custom field, a tag, notes, an address) a second line in
  `meta` `ink-secondary` names that field ("*Field*:", label `ink-muted`,
  600) before the matching text, at most two lines. Raw index text and external
  IDs never show. An empty search shows a short hint and the shortcuts.
- **Reports:** the Pipeline select in the heading; Period as quiet tabs and a
  **Deals of** owner select side by side above the tiles. Each section's
  heading carries a quiet **CSV** download. Every table row is a link to the
  deals behind it (inherits the cell colour, `brand` and underlined on hover
  and focus; 44px tall on a phone).
- **Pipeline select (deals list, board, new-deal form, Reports):** with more than one
  pipeline, a select at the right of the page heading, before the page's
  buttons; the same control on a phone. Choosing opens the pipeline. One row
  of tabs remains under the heading (Open, Won, Lost, Archived, Views).
- **2-column record detail & inline edit (M1–M3):** a sticky `320px` left
  metadata rail separated from the main area by a single `1px solid var(--line)`
  vertical hairline (no boxed card around the rail). The rail holds core
  fields and grouped custom fields, each click-to-edit inline via Turbo
  Frame. Taller than the window, the rail scrolls by itself; empty custom
  fields fold behind "Show N empty fields". The fluid right workspace runs
  stage bar (on Deals), activity composer, open tasks, linked records,
  timeline, then files.
- **Pinned activity composer & timeline (M2):** an inline composer at the top
  of the workspace with a segmented kind switcher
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
  (suggesting the pipeline's reasons already used, most used first) and date. Won and lost deals display their semantic exception state (`won`
  on `won-tint`, or `danger` on `danger-tint` with reason and date).
- **Open-stage deal board (M2):** columns on `surface-200` for **open stages
  only** — Won and Lost live in view tabs, never bloating the live board.
  While a card is dragged, a drop bar at the foot of the window offers a
  dashed **Won** (`won`) and **Lost** (`danger`) zone, tinted when a card is
  over it; Lost asks for the reason in a dialog before it closes the deal. Each
  column has a sticky header showing stage name in `heading`, deal count, and
  tabular currency total; empty columns collapse to a slim rail, except on a
  board with no deals at all, where every column stays open with "No deals
  yet" and the first offers Add a deal. Cards sit on `surface-100` with
  `1px solid var(--line)` edges; the owner is the `xs` avatar alone (the name
  in its `title` and for screen readers); the footer's badges sit beside it
  and wrap to a second line rather than overlap, with the menu at the right.
  The board scrolls sideways inside itself; the page never does. Dragging moves a deal between
  stages; the card menu offers the same move, Mark as won and Mark as lost for
  keyboards and touch devices. After a move the card takes focus and a polite
  live region says "Moved *deal* to *stage*". An Owner select (Everyone, Mine,
  each member) sits beside the pipeline select and narrows cards, counts and
  totals.
- **Tasks & Needs attention (M2):** edge-to-edge hairline rows on
  `surface-100` (no outer box): checkbox, title, linked record, due date,
  owner. Overdue tasks carry a `danger` on `danger-tint` exception chip
  (`Overdue · 2d`); tasks due today carry `attention` on `attention-tint`
  (`Today`). The Today page (`/attention`, M15; "Needs attention" before)
  leads with four `report-metric` tiles (a tile with work waiting takes
  `attention-tint`; on a phone the tiles become one summary line on
  `surface-200`), then the Get started panel on a new install, overdue and
  due-today tasks, Coming up (the next seven days under `meta` day headings),
  rotting deals, open deals that have no next task (ten, then a link), and
  the last ten member-written activities. Today and Tasks open on `Mine`,
  with a `Mine | Team` segmented filter; the sidebar badge counts only the
  member's own due tasks and rotting deals.
  - A task row keeps the record it is about beside the title (`meta`,
    `ink-muted`), then a quiet note icon that opens the task's notes in a
    floating panel, then one date column (a chip for overdue and today, a
    plain date otherwise, and the time in `ink-secondary` when set), the
    owner, and the quiet Tomorrow, Next week and pencil buttons. On a phone
    and on any coarse pointer the checkbox, snoozes, pencil and note icon are
    44px targets.
  - The Tasks page groups open tasks under Overdue, Today, This week and
    Later, with one inline form (Task, About picker, Due, Time, Owner) above
    the Open and Done tabs.
  - **Get started panel:** a `surface-100` card (`line` edge, `radius-lg`,
    `shadow-xs`) with a `heading` title, "*n* of 4 done" and a quiet Dismiss;
    each step is a hairline row with a 20px round check (filled `won` when
    done, the label then `ink-muted` and struck through) and its links at the
    right.
- **Stage editor (Pipelines page):** one hairline table per pipeline whose
  cells are inputs, saved by one button; Up, Down and Hide are quiet buttons of
  the same form, so nothing typed is lost. A hidden stage's inputs are
  `ink-muted` beside a neutral `Hidden` chip.
- **Duplicate note:** one line on `attention-tint` with a `circle-alert` icon
  and links to the records that look the same. It informs and never blocks.
- **Unfilled template note:** the same `attention-tint` note with a
  `circle-alert` icon, between a filled-in template and its send buttons,
  listing each blank as `code` with why it is there ("has no value here",
  "is for you to write"). The buttons point to it with `aria-describedby`. It
  informs and never blocks; **Log this message** stays hidden until Mail or
  Messages was opened.
- **Merge variable buttons (template form):** one quiet button per variable,
  label then `code` token in `ink-muted`, a neutral 8% `ink` edge, grouped
  under a meta label per record (Contact, Company, Deal, You, Business); 44px
  tall on phones. A click inserts the token at the cursor.
- **Rotting indicator (M15):** a deal idle past its stage's `rotting_days`
  carries an `attention` chip (`Idle · 6d`); at twice the limit or more it
  takes the `danger` chip (`Rotting · 20d`). Shown on the board card, the
  deals list's Stage cell and the deal page header, never on closed deals.
- **Grouped custom fields (M3, M4):** rendered by the same field and detail
  components as built-in fields. An optional `group:` key on field
  definitions in `fields.yml` renders collapsible or hairline-divided
  sections in the detail rail and 2-column form grids so packs with 25+
  fields stay scannable. Pack attribution appears once at the group or
  section level (or via a subtle tooltip) instead of repeating a package icon
  on every field. On a deal form, a group from a pack that does not own the
  deal's pipeline is a disclosure (chevron, group name, `meta` field count)
  that starts folded unless a field in it has a value, an error or is
  required.
- **Notes and Note:** a record's standing notes field is "About this
  contact" (company) on its page and form; "Note" is only the activity kind.
- **Form buttons:** the primary button says what it does in sentence case:
  "Add deal" / "Save deal", "Add contact", "Add company".
- **Pack card & pre-install preview (M4):** the Packs page lists each pack
  once, installed packs first (with the version installed and the date, and
  **Reinstall / update** on the card), then the ones not installed. Each
  pack card shows name, version, description, and counts of what it adds (pipelines/stages, fields,
  views, templates, sample records), with an expandable pre-install preview
  listing the stages, grouped fields, message templates, and sample rows
  before install. A research-built pack shows its source note on
  `attention-tint`.
- **Templates list:** a search box and a kind select above hairline rows
  (name in `body` 600, kind, pack and the first line, each cut with an
  ellipsis); a row is a disclosure that opens to the full text with Copy,
  Edit and Archive. The filter runs in the page; without JavaScript every
  row shows.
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
  - Below `640px`: record tables marked `.table--compact` become two-line
    rows (name and figure, then one quiet detail each side) under a sort
    control, other tables single-column hairline cards; the Deal Board switches to a stage-picker dropdown + single-column
    list on touch devices; all interactive controls meet a `44px` minimum
    touch target, there and on any coarse pointer.
- **Avatars:** a person is a circle with initials on `brand-tint`; a company
  is a rounded square on `surface-300`; an agent is a circle on `agent-tint`.
- **Focus:** a `2px` `brand` ring (`outline-offset: 2px`) on every focusable
  control, never removed.
- **Icons:** Lucide (ISC), vendored as SVG files in `app/assets/images/icons/`
  and rendered inline so they take `currentColor`. Fixed meanings: `users`
  contacts, `building-2` companies, `handshake` deals, `list-checks` tasks,
  `circle-alert` needs attention, `package` a pack, `bookmark` a saved view,
  `bot` an agent. A pack ships no icons.

## 7. tokens.css

`app/assets/stylesheets/tokens.css` is the source of truth and the only
stylesheet allowed a color literal; `test/lib/stylesheets_test.rb` fails if
any other stylesheet holds a hex color, uses `transition: all`, or declares a
font size under `13px`. As of M9 it reads:

```css
/* Architectural Mineral surfaces and Prussian Ink accents. The only stylesheet that may hold a color literal (docs/DESIGN.md §3, §7). */
:root, [data-theme="light"] {
  color-scheme: light;
  --surface-canvas: #f5f6f8;
  --surface-100: #ffffff;
  --surface-200: #f1f3f6;
  --surface-300: #e5e8ee;
  --surface-hover: #eef1f5;
  --surface-logo: #ffffff;
  --line: #e2e6ed;
  --line-control: #c8cfd9;
  --line-strong: #7c8696;
  --ink: #14181f;
  --ink-secondary: #434c5c;
  --ink-muted: #5c6678;
  --brand: #164e7d;
  --brand-hover: #103c61;
  --brand-mid: #5b98d1;
  --on-brand: #ffffff;
  --brand-tint: #e7f0f9;
  --brand-tint-strong: #d2e4f5;
  --agent: #4b4fa3;
  --agent-tint: #ececfb;
  --attention: #8a4f00;
  --attention-tint: #fef3dc;
  --won: #17693a;
  --won-hover: #11532d;
  --on-won: #ffffff;
  --won-tint: #e3f5ea;
  --danger: #b8231a;
  --danger-hover: #951b14;
  --on-danger: #ffffff;
  --danger-tint: #fde9e7;
  --shadow-xs: 0 1px 2px rgba(20, 24, 31, 0.05);
  --shadow-sm: 0 1px 3px rgba(20, 24, 31, 0.07), 0 1px 2px rgba(20, 24, 31, 0.04);
  --shadow-md: 0 8px 24px -4px rgba(20, 24, 31, 0.10), 0 2px 6px -1px rgba(20, 24, 31, 0.06);
  --shadow-lg: 0 20px 48px -12px rgba(20, 24, 31, 0.22), 0 4px 12px -2px rgba(20, 24, 31, 0.08);
  --backdrop: rgba(20, 24, 31, 0.36);
  --focus-ring: 0 0 0 3px rgba(22, 78, 125, 0.22);
}
[data-theme="dark"] {
  color-scheme: dark;
  --surface-canvas: #0f1115;
  --surface-100: #15181e;
  --surface-200: #1c2028;
  --surface-300: #252b36;
  --surface-hover: #212630;
  --surface-logo: #f5f6f8;
  --line: #282e3a;
  --line-control: #3a4252;
  --line-strong: #6f798c;
  --ink: #eef1f6;
  --ink-secondary: #c3cbd8;
  --ink-muted: #929cad;
  --brand: #73b5f4;
  --brand-hover: #92c7f8;
  --brand-mid: #376899;
  --on-brand: #0a1929;
  --brand-tint: #17293d;
  --brand-tint-strong: #203b58;
  --agent: #a6aaf5;
  --agent-tint: #212442;
  --attention: #f0b748;
  --attention-tint: #33260f;
  --won: #5fd18b;
  --won-hover: #7ee0a3;
  --on-won: #092113;
  --won-tint: #152d1f;
  --danger: #f67870;
  --danger-hover: #fa968f;
  --on-danger: #290907;
  --danger-tint: #381b1a;
  --shadow-xs: 0 1px 2px rgba(0, 0, 0, 0.28);
  --shadow-sm: 0 2px 6px rgba(0, 0, 0, 0.34), inset 0 1px 0 rgba(255, 255, 255, 0.04);
  --shadow-md: 0 10px 28px -4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(255, 255, 255, 0.05);
  --shadow-lg: 0 24px 56px -12px rgba(0, 0, 0, 0.65), 0 0 0 1px rgba(255, 255, 255, 0.06);
  --backdrop: rgba(5, 7, 10, 0.60);
  --focus-ring: 0 0 0 3px rgba(115, 181, 244, 0.28);
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --surface-canvas: #0f1115;
    --surface-100: #15181e;
    --surface-200: #1c2028;
    --surface-300: #252b36;
    --surface-hover: #212630;
    --surface-logo: #f5f6f8;
    --line: #282e3a;
    --line-control: #3a4252;
    --line-strong: #6f798c;
    --ink: #eef1f6;
    --ink-secondary: #c3cbd8;
    --ink-muted: #929cad;
    --brand: #73b5f4;
    --brand-hover: #92c7f8;
    --brand-mid: #376899;
    --on-brand: #0a1929;
    --brand-tint: #17293d;
    --brand-tint-strong: #203b58;
    --agent: #a6aaf5;
    --agent-tint: #212442;
    --attention: #f0b748;
    --attention-tint: #33260f;
    --won: #5fd18b;
    --won-hover: #7ee0a3;
    --on-won: #092113;
    --won-tint: #152d1f;
    --danger: #f67870;
    --danger-hover: #fa968f;
    --on-danger: #290907;
    --danger-tint: #381b1a;
    --shadow-xs: 0 1px 2px rgba(0, 0, 0, 0.28);
    --shadow-sm: 0 2px 6px rgba(0, 0, 0, 0.34), inset 0 1px 0 rgba(255, 255, 255, 0.04);
    --shadow-md: 0 10px 28px -4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(255, 255, 255, 0.05);
    --shadow-lg: 0 24px 56px -12px rgba(0, 0, 0, 0.65), 0 0 0 1px rgba(255, 255, 255, 0.06);
    --backdrop: rgba(5, 7, 10, 0.60);
    --focus-ring: 0 0 0 3px rgba(115, 181, 244, 0.28);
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

  --type-page-title: 700 26px/32px var(--font-sans);
  --type-heading: 600 16px/22px var(--font-sans);
  --type-body: 400 14px/20px var(--font-sans);
  --type-meta: 500 13px/18px var(--font-sans);
  --tracking-page-title: -0.03em;
  --tracking-heading: -0.015em;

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
Warm Architectural Stone, evolved in M9 to Prussian Ink on Architectural
Mineral; pack pre-install preview, CSV import stepper, and
responsive/phone layouts specified in §6). Genuine post-v1 questions remain:

- Navigation and detail patterns for pack-defined custom record types (v2,
  `docs/PLAN.md` §3 row 20).
- Chart and report color tokens if dashboards land after v1 (§3 row 19).
