# Cairn Design System (v2)

This is the authoritative design specification for Cairn. It defines the visual
direction, color and type tokens, spacing, motion, page archetypes, components,
and pre-ship verification rules for `app/assets/stylesheets/application.css` and
all views.

Cairn is its own design and its own code. Its tools have plain names:
**Boards**, **To-dos**, **Docs & Files**, **Message Board**, **Calendar**,
**Check-ins** and **Hill chart**. Other products use some of the same names;
Cairn keeps them because they say what each tool is (decided 2026-12-21,
`docs/PLAN.md` section 9). Every workspace screen opens directly into live
work without marketing banners, decorative chrome, or nested card cages.

## 1. Visual Direction & Brand Identity

**Aesthetic: Alpine Pine & Architectural Stone.** Cairn uses cool stone and
slate neutrals, crisp hairline borders, generous whitespace, and a
high-conviction Alpine Pine accent paired with Steel Cobalt reserved for coding
agents.

### Core Principles

- **One surface per thing.** Page titles, breadcrumbs, and section headings sit
  directly on `--color-bg`. A list, card, or form gets one `--color-surface`
  with a single `1px` `--color-border` and `--radius-lg`. Never nest bordered
  cards inside bordered cards.
- **One primary action per view.** Each screen has at most one filled
  `--color-accent` primary CTA. Supporting actions use secondary or quiet
  buttons; rare and destructive actions live in a `•••` `<details>` menu.
- **Immediate workspaces.** Every view opens directly into projects, boards,
  to-dos, messages, or search results. Never perch eyebrow kickers, tracked-out
  `ALL CAPS` labels, or decorative numbering (`01`, `02`) above headings.
- **Links look like links only in prose.** Item titles in lists and cards are
  plain `--color-text` (weight `500`) that underline on hover. Section headings
  are never links; `"All activity"` and `"Manage"` sit to the right of the
  heading in `--color-link`.
- **Agents look like members, marked by one color.** An agent always renders as
  `Claude · Owner` (agent name, middle dot, owner name) on `--color-agent-tint`.
  This matches `techat` so both apps speak the same visual language.
- **Light, dark, and system theme.** Both themes are first-class, driven by
  `@media (prefers-color-scheme: dark)` and explicit `[data-theme="light"]` /
  `[data-theme="dark"]` overrides. The theme is chosen in two places only: the
  top bar's one-click toggle (System, then Dark, then Light) and the
  `System | Light | Dark` segmented control in the account menu. It is kept in
  `localStorage` and restored before paint by a CSP-nonced inline `<head>`
  script. The profile has no theme setting.

### Brand Mark & Wordmark

- **Mark:** Three balanced, rounded cairn stones stacked narrowest-on-top,
  rendered in the primary Alpine Pine accent (`#166534` in light mode, `#5ce08e`
  in dark mode via `--color-link` for crisp contrast on dark surfaces).
- **Wordmark:** Lowercase `cairn`, `1.125rem` to `1.25rem` (`18px` to `20px`),
  weight `700`, tight letter-spacing `-0.02em`, rendered in `--color-text`.
- **Hierarchy:** The brand lockup carries noticeably stronger visual weight than
  the adjacent navigation links.

## 2. Color Tokens

All foreground/background text pairs meet WCAG AA (`>= 4.5:1`), and high-contrast
UI controls (`--color-border-strong`) meet or exceed `3:1` (`4.5:1` on white in
light mode). Extra status colors are reserved strictly for genuine semantic or
interactive state.

### Light Theme (`:root`)

| Token | Hex | Use |
|---|---|---|
| `--color-bg` | `#f6f7f9` | Page canvas |
| `--color-surface` | `#ffffff` | Header, lists, cards, inputs on canvas |
| `--color-surface-2` | `#eceff3` | Hover fill, active nav item, board columns, progress track |
| `--color-surface-3` | `#e2e6ed` | Elevated hover / tertiary surface |
| `--color-border` | `#dfe3ea` | Surface edges, hairline row dividers |
| `--color-border-highlight` | `transparent` | Subtle top/outer highlight on dark surfaces |
| `--color-border-input` | `#c5ccd6` | Idle text inputs (subtle at rest, accent on focus) |
| `--color-border-strong` | `#6f7785` | Checkboxes, active/high-contrast UI controls (`4.5:1` on white) |
| `--color-text` | `#111318` | Primary text |
| `--color-muted` | `#525866` | Descriptions, metadata, timestamps, counts |
| `--color-accent` | `#166534` | Alpine Pine: primary CTA fill, done checkbox, progress fill, active tab underline, light brand mark |
| `--color-accent-hover` | `#14532d` | Primary CTA hover |
| `--color-accent-text` | `#ffffff` | Text on accent fill (`7.13:1`) |
| `--color-link` | `#166534` | Prose links, "All activity", feed item links |
| `--color-accent-tint` | `#e8f5ec` | Person avatars, selected rows, mention highlight |
| `--color-focus` | `#166534` | Focus ring (`2px`, offset `2px`) |
| `--color-agent` | `#1d4ed8` | Steel Cobalt: agent badge text, agent avatar |
| `--color-agent-tint` | `#e8f0fe` | Agent badge and avatar background |
| `--color-waiting` | `#92400e` | Queued or started work text, due soon |
| `--color-waiting-tint` | `#fef3c7` | Queued or started work background |
| `--color-today-tint` | `#fef7e6` | Subtle tint for items due today |
| `--color-done` | `#166534` | Finished work text |
| `--color-done-tint` | `#e8f5ec` | Finished work background |
| `--color-danger` | `#b42318` | Failed work, overdue dates, destructive menu items |
| `--color-danger-tint` | `#fef2f2` | Failed work background |
| `--color-notice-bg` | `#e8f5ec` | Flash notice background |
| `--color-notice-text` | `#14532d` | Flash notice text |
| `--color-alert-bg` | `#fef2f2` | Flash alert and form error background |
| `--color-alert-text` | `#991b1b` | Flash alert and form error text |

### Dark Theme (`@media (prefers-color-scheme: dark)` & `[data-theme="dark"]`)

| Token | Hex | Use |
|---|---|---|
| `--color-bg` | `#0b0e13` | Page canvas |
| `--color-surface` | `#141922` | Header, lists, cards, inputs on canvas |
| `--color-surface-2` | `#1b222e` | Hover fill, active nav item, board columns, progress track |
| `--color-surface-3` | `#232b3a` | Elevated hover / tertiary surface |
| `--color-border` | `#262e3d` | Surface edges, hairline row dividers |
| `--color-border-highlight` | `rgb(255 255 255 / 0.06)` | Subtle surface edge highlight |
| `--color-border-input` | `#364154` | Idle text inputs |
| `--color-border-strong` | `#687387` | Checkboxes, active/high-contrast UI controls |
| `--color-text` | `#eef0f4` | Primary text |
| `--color-muted` | `#9aa3b2` | Descriptions, metadata, timestamps, counts |
| `--color-accent` | `#1d7a46` | Primary CTA fill, done checkbox, progress fill, active tab underline (`5.35:1` with `#ffffff`) |
| `--color-accent-hover` | `#166534` | Primary CTA hover (`7.13:1` with `#ffffff`) |
| `--color-accent-text` | `#ffffff` | Text on accent fill |
| `--color-link` | `#5ce08e` | Prose links, "All activity", dark brand mark |
| `--color-accent-tint` | `#13291d` | Person avatars, selected rows, mention highlight |
| `--color-focus` | `#5ce08e` | Focus ring (`2px`, offset `2px`) |
| `--color-agent` | `#60a5fa` | Steel Cobalt: agent badge text, agent avatar |
| `--color-agent-tint` | `#152238` | Agent badge and avatar background |
| `--color-waiting` | `#f59e0b` | Queued or started work text, due soon |
| `--color-waiting-tint` | `#2c2111` | Queued or started work background |
| `--color-today-tint` | `#26221a` | Subtle tint for items due today |
| `--color-done` | `#4ade80` | Finished work text |
| `--color-done-tint` | `#13291d` | Finished work background |
| `--color-danger` | `#f87171` | Failed work, overdue dates, destructive menu items |
| `--color-danger-tint` | `#2e1618` | Failed work background |
| `--color-notice-bg` | `#13291d` | Flash notice background |
| `--color-notice-text` | `#a7f3d0` | Flash notice text |
| `--color-alert-bg` | `#2e1618` | Flash alert and form error background |
| `--color-alert-text` | `#fecaca` | Flash alert and form error text |

## 3. Typography Discipline

- **Font families (max 2):**
  - `--font-body`: Self-hosted Figtree (`app/assets/fonts/Figtree-Variable.woff2`,
    SIL Open Font License) with `system-ui` fallback. No external font CDNs.
  - `--font-mono`: System monospace stack, used strictly for code blocks,
    inline code, and API/connector token strings. Never use monospace for dates,
    timestamps, or counts.
- **Strict 3-size body scale** (`h1` and the header wordmark are exempt):

| Role | Token | Size / Line-height | Weight | Tracking |
|---|---|---|---|---|
| Page title (`h1`) | (exempt) | `1.75rem` (`28px` / `34px`) | `700` | `-0.025em` |
| Header wordmark | (exempt) | `1.125rem`–`1.25rem` (`18px`–`20px`) | `700` | `-0.02em` |
| Section heading (`h2`) | `--text-heading` | `1.125rem` (`18px` / `24px`) | `600` | `-0.015em` |
| Body, `h3`, rows, inputs, buttons | `--text-body` | `0.9375rem` (`15px` / `22px`) | `400` (`500`/`600` for titles, labels, buttons) | `0` |
| Meta, breadcrumbs, timestamps, counts, compact buttons, badges | `--text-sm` | `0.8125rem` (`13px` / `18px`) | `400` (`600` for badges and compact buttons) | `0` |

- **Floor:** Zero text smaller than `13px` (`0.8125rem`) anywhere above the
  fold.
- **Tabular figures:** Apply `font-variant-numeric: tabular-nums` to all dates,
  timestamps, counts, tab counters, and progress indicators.
- **Prose consistency:** Keep all body paragraphs and bullet/numbered lists at
  `--text-body` (never introduce oversized `.lead` paragraphs or shrunk
  caption-size body lists). Limit reading measure to `<= 65ch` (`max-width: 44rem`).
- **Case:** Sentence case everywhere, including buttons, table headers, and tab
  labels (`New list`, not `New List`).

## 4. Space, Shape, Elevation & Motion

### Spacing Scale

| Token | Value | Pixels |
|---|---|---|
| `--space-1` | `0.25rem` | `4px` |
| `--space-2` | `0.5rem` | `8px` |
| `--space-3` | `1rem` | `16px` |
| `--space-4` | `1.5rem` | `24px` |
| `--space-5` | `2.5rem` | `40px` |
| `--space-6` | `3rem` | `48px` |

### Shape & Width

| Token | Value | Use |
|---|---|---|
| `--radius-sm` | `0.25rem` (`4px`) | Nav items, menu items, segmented control options |
| `--radius` | `0.5rem` (`8px`) | Buttons, inputs, board cards |
| `--radius-lg` | `0.75rem` (`12px`) | List surfaces, board columns, unified composer, auth card |
| `--radius-full` | `999px` | Avatars, agent and work-state badges |
| `--content-width` | `72rem` | Standard page container |

### Elevation

- **Borders, not shadows.** Resting surfaces use a `1px solid var(--color-border)`
  hairline with zero drop shadow.
- **Floating exceptions only:** Use `0 8px 24px rgb(0 0 0 / 0.16)` exclusively
  on floating `•••` menus, dialogs/popovers, and actively dragged cards or
  to-dos.

### Motion

- **Tokens:**
  - `--ease-out: cubic-bezier(0.22, 1, 0.36, 1)`
  - `--duration-fast: 150ms`
  - `--duration-normal: 200ms`
- **Explicit properties only:** Transition named properties such as
  `background-color`, `border-color`, `color`, `opacity`, or `transform`. Never
  use `transition: all` and never use `ease-in`.
- **Reduced motion:** Honor `@media (prefers-reduced-motion: reduce)` by
  collapsing transition and animation durations to `0.01ms` and disabling
  non-essential transforms.

## 5. Layout & Page Archetypes

Cairn's interface is organized around six page archetypes, inside one shell
and, within a project, one page frame. No top-level page wraps its whole body
in an outer `.panel` box.

### 1. App Shell (`layouts/application.html.erb`)

- **Top bar:** Sticky `56px` bar (`position: sticky; top: 0; z-index: 20`) on
  `--color-surface` with a `1px solid var(--color-border)` bottom hairline:
  brand mark + `cairn` wordmark on the left, one centered
  `Go, jump, or search…` command palette trigger (`⌘K` on Apple devices,
  `Ctrl K` elsewhere; the key hint hides on a phone), and on the right the
  page's bookmark ribbon (when the page can be bookmarked), the theme toggle
  and the inbox bell with its unread count (`layouts/_header_tools`).
- **Bottom dock (`layouts/_bottom_dock`):** one row on every width, holding
  three things, each with one way in:
  - **Left: the account menu**, the member's avatar, opening upward:
    the name, **Profile**, **My notes**, **Bookmarks**, for the owner
    **Members** and **Admin**, a rule, the **Theme** segmented control, a
    rule, **Sign out**.
  - **Middle: the places** (`ApplicationHelper#dock_places`): **Projects**,
    **Next**, **Mine**, **Calendar**, **Agents**, **Activity**, each an icon
    and a word. Above `64rem` the word sits beside the icon; from `48rem` to
    `64rem` it stacks under the icon; under `48rem` the six share the row in
    equal columns. A client-only account gets **Projects** alone.
  - **Right: the keyboard shortcuts** button (also `?`) and the bookmarks
    popover. Both hide under `48rem`.
  - Mentions is not a place: it is a filter in the inbox. Touch targets are
    `44px` on coarse pointers, and nothing overflows sideways.

### 2. Project Page Frame and Project Hub

- **One frame for every page inside a project** (`page_header` with
  `project_crumbs`, or `project_header` for a tool's own page): a breadcrumb
  (`--text-sm`, muted: `Projects › project › …`), the title row with the
  page's own `h1` (the project's name on the hub, the tool's name on a tool
  page, the item's title on an item) and an optional muted description on the
  left, the page's actions on the right, and last the **Tools ▾** menu, which
  lists Overview, the project's enabled tools, Activity and People, without
  counts. The header spans the page, so the Tools menu sits in the same place
  on every project page, and content starts at the header's left edge. The
  quick-peek drawer gets no Tools menu. There are no tabs.
- **Hub header actions:** `Pin`/`Unpin` and `Edit` as secondary buttons, and a
  `•••` menu with Save as template, Milestones, View as client (only when the
  project has a client), Labels, Integrations, Trash and Archive.
- **Tool card gallery:** one card per tool that has something in it: Boards,
  To-dos, Milestones (only once one exists), Docs & Files, Message Board,
  Calendar (the next 30 days), Check-ins, and Hill chart (only when something
  is on the hill). Each card is only as tall as its content
  (`align-items: start`). A tool with nothing in it yet is not a card: it is
  a link in one quiet row ("Start with" on a new project, else "Nothing here
  yet": New board, New to-do list, New doc, New message, New event, New
  check-in). Below the gallery: recent activity and People. A new project
  starts with Boards, To-dos and Docs & Files on (`Project::Tools::DEFAULT_TOOLS`).
- **Client view:** a client sees the same frame, a Tools menu of Overview,
  Messages and Docs & Files, and only items marked `visible_to_clients`.
  **View as client** shows a team member that view, read-only, under a
  `flash--notice` banner with **Back to team view**.

### 3. Full-Bleed Board (`boards/show.html.erb`)

- **Full-bleed canvas:** Breaks out of `--content-width` to full viewport width
  with horizontal scroll padding (`--space-4`).
- **Header, view switcher & filter bar:** The project frame with the board's
  `h1`, the `Board | Table | Calendar` view switcher, a compact `?` help
  trigger, `Select` and `Board settings` (name, finishing column, archive),
  then a filter bar (text, assignee, label, milestone, `On hold`, `Overdue`,
  `Clear`) on Board and Table. The filter is kept in the address (`q`,
  `assignee`, `label`, `milestone`, `hold`, `overdue`) and survives live
  refreshes. `Select` adds a checkbox to each card and a bottom bar with
  `Move`, `Assign` and `Set due date` in view and the rest under `More`,
  opening upward.
- **Columns:** Equal-height desktop columns (`height: calc(100dvh - 12rem)`) on
  `--color-surface-2` (`--radius-lg`, `18.5rem` wide) with internally scrolling
  `.card-list`. Each column header displays the title, card count
  (`tabular-nums`), a collapse toggle (collapsing to a slim `44px` vertical rail
  persisted per board in `localStorage`), and a `•••` menu for its name, column
  automation, collapse, move left or right, and removal (its cards move to a
  column you pick).
- **Cards & Quick-Peek Drawer:** `--color-surface` with `1px solid var(--color-border)`
  and `--radius`: label chips, then one line of quiet indicators (Blocked,
  priority, milestone, mini step progress bar, description, comments and
  attachments), urgency due dates, assignee avatars, GitHub chips, and agent
  work state. Hover/focus reveals the drag handle. Clicking a card on Board
  or Table view opens an accessible slide-over Quick-Peek Drawer
  (`role="dialog"`, `aria-modal="true"`, `<turbo-frame id="card_drawer">`,
  loading placeholder, focus move/restore, `?card=:id` URL sync, inline assignee
  and due-date editing, `j`/`k` or `↓`/`↑` to the next or previous card in the
  column) with `"Open full page"` and `Escape`/backdrop close, while
  `/projects/:project_id/cards/:id` works identically for direct visits. A live
  refresh never closes the drawer or drops what is typed in it: it morphs the
  card's new contents in around the fields, focus and open menus. A card that is
  gone keeps the drawer open with an alert at its foot.
- **Progressive creation:** `+ Add card` at the bottom of each column and a
  subtle dashed ghost `+ Add column` lane at the trailing edge expand inline on
  click. Open `<details>` menus and active inline inputs preserve their state
  across Turbo morph refreshes.

### 4. Two-Column Detail View (Cards & To-dos)

- **Main column (`minmax(0, 1fr)`, `max-width: 46rem`):** Breadcrumb, editable
  title (`h1`), rich description, `Steps` checklist, and `Comments`.
  - **Steps checklist:** Single-line rows with a `18px` checkbox, step title,
    hover/focus drag handle on the left, and an inline edit or `•••` menu on the
    right. Never show permanent `▸ Edit` disclosures or `↑`/`↓` arrow buttons.
- **Sticky metadata rail (`18rem`):** each row a label and one control that
  saves on change (no separate Move or Save button):
  - `Column` (on cards), `Due`, `Priority`, `Milestone`, `Assigned to`
    (compact member rows: `20px` avatar + name; the agent badge for agents),
    `Repeats`, `On hold`, `Labels`, `Blocked by` and `Blocking` (cards), and
    for to-dos `Status`, `Due`, `Repeats`, `On hold`, `Assigned to`.
  - `Agent work`: active and recent work requests with state badges.
  - `GitHub` and `Sharing` panels.
  - Rare and destructive actions (`Archive`, `Move to trash`, `Move or
    duplicate`, `Export .md`, `Decision vote`) in the title row's `•••` menu.
- **Stacking:** below `60rem`, and always in the quick-peek drawer, the rail's
  details come straight under the title in a compact two-column grid, and the
  GitHub and Sharing panels move below the comments, so triage never scrolls
  past the thread.

### 5. Centered Reading View (Messages & Docs)

- **Layout:** Centered `max-width: 44rem` reading column (`<= 65ch` prose
  measure) on `--color-bg`.
- **Structure:** The project frame with the `h1` title, a clean single-line
  byline (author avatar, name, local relative timestamp, and `•••` actions
  menu), body prose on a
  single `--color-surface` sheet or directly on canvas with generous vertical
  rhythm, followed by `Comments` and the unified comment composer.

### 6. Utility & Entry Views

- **Search (`search/index.html.erb`):**
  - Single prominent search input at the top of the page (suppress duplicate
    header search focus clutter while on `/search`).
  - Connected segmented control for `Kind`: `All | Cards | Steps | To-dos |
    Messages | Docs | Comments | Events | Check-in answers | Files | Links`
    (non-button selection control inside one `--color-surface-2` track, active
    segment on `--color-surface`), a second one for `All | Open | Done`, and a
    `Project` `<select>`.
  - Scannable result rows on one `--color-surface` list with item title, plain
    type label, project name (marked when archived), matched snippet, and a
    local relative timestamp; 50 a page with `More results`.
- **Auth, Setup & Invite (`sessions`, `setup`, `invites`):**
  - Centered single-surface card (`max-width: 26rem`, `--color-surface`,
    `--radius-lg`, `--space-5` padding) with the Cairn brand lockup centered at
    the top and generous vertical spacing.

## 6. Component Specifications

### Buttons & Actions

- **Hierarchy (one primary CTA per view):**
  - `.button` (Primary): `--color-accent` fill, `--color-accent-text` label,
    `--color-accent-hover` on hover. Height `36px` (`--text-body`, weight `600`,
    `--radius`).
  - `.button--secondary`: `--color-surface` fill, `1px solid var(--color-border)`,
    `--color-text` label, `--color-surface-2` on hover.
  - `.button--quiet`: transparent fill, no border, `--color-muted` (or
    `--color-text`) label, `--color-surface-2` on hover.
  - `.button--small`: height `30px`, `--text-sm` (`13px`), weight `600`.
- **Words on buttons:** `Create …` on a page whose form makes a thing
  (`Create board`, `Create list`, `Create project`, `Create doc`, `Create
  event`, `Create check-in`, `Create milestone`, `Create folder`, `Create
  link`); `Add …` for an inline row that adds to what is on screen (`Add card`,
  `Add column`, `Add step`, `Add to-do`, `Add folder`, `Add agent`); `Post` for
  messages, comments and check-in answers; `Save` for every edit.
- **Overflow menus (`•••`):** Built with native `<details>` / `<summary>` (no
  JavaScript required). Floating menu surface uses `--color-surface`,
  `--color-border`, `--radius`, and the floating shadow. Destructive items
  (`Delete`, `Remove`) render in `--color-danger`.

### Metadata & Zero Pill Soup

- **No decorative pills or chips for plain metadata.**
  - Human assignees render as a `20px` initials avatar (`--color-accent-tint`)
    plus plain name text, never inside a rounded pill.
  - Due dates render as plain `--color-muted` `tabular-nums` text with a small
    calendar icon, switching to `--color-danger` when overdue (or
    `--color-waiting` when due soon).
- **Badges and chips, as used.** A tinted fill means one of these and nothing
  else:
  1. **Agent identity:** `Claude · Owner` in `--color-agent` on
     `--color-agent-tint`, `--radius-full`, `--text-sm`, weight `600`.
  2. **Live work request state:** `Queued` / `Started` (`--color-waiting` on
     `--color-waiting-tint`), `Finished` (`--color-done` on `--color-done-tint`),
     `Failed` (`--color-danger` on `--color-danger-tint`), `Cancelled`
     (`--color-muted` on `--color-surface-2`).
  3. **Label chips** (`.card-label`): a `7px` dot and the name, `--text-sm`
     weight `500`, `--radius-sm`, in one of the six label colors (stone, pine,
     cobalt, amber, coral, plum), each with its own light and dark values.
  4. **GitHub chips** (`.gh-chip`): a pull request or issue's state, open
     (agent colors), merged (done colors), closed (muted), with failing or
     pending checks in danger or waiting colors.
  5. **Draft** (`.badge--draft`): waiting colors, on a draft in Docs & Files.
  6. **Column counts on What is next** (`.next-column`): `--radius-sm` on
     `--color-surface-2`, the in-progress stage on `--color-accent-tint`.
- **Quiet marks, not chips.** These are an icon and a word in `--text-sm`
  with no fill: priority (`flag` icon; `--color-danger` and weight `600` for
  urgent, `--color-waiting` for high, muted otherwise; unset shows nothing),
  **Blocked** (`link` icon, muted), the milestone (`flag` icon and its name),
  repeating and on hold.

### To-do Rows, Checkboxes & Progress

- **Checkbox:** Custom `18px` square with `1.5px solid var(--color-border-strong)`
  and `5px` radius. Checked state fills with `--color-accent` and a crisp white
  checkmark.
- **Row layout:** `10px 16px` padding, divided by `1px solid var(--color-border)`.
  Drag handle sits to the left of the checkbox and appears only on row hover or
  `:focus-within`. Completed to-dos use `--color-muted` and `line-through`.
- **Progress indicator:** `72px` by `4px` bar (`--color-surface-2` track,
  `--color-accent` fill, `--radius-full`) paired with `1 of 3 done` in
  `--text-sm` muted with `tabular-nums`. Never expose the native `<progress>`
  widget chrome.
- **Calm inline To-do add row:** The last row of a to-do list is a quiet
  `+ Add a to-do` trigger/input with no heavy permanent box border or competing
  primary `Add` button at rest. Focusing or clicking activates the input border
  and reveals the compact submit button; pressing `Enter` adds the item.

### Unified Lexxy / Action Text Composer

- Wrap the Lexxy toolbar, editor content area, attachment bar, and submit footer
  inside a single `--color-surface` container (`1px solid var(--color-border)`,
  `--radius-lg`).
- Separate toolbar, body, and footer with `1px solid var(--color-border)`
  hairline dividers.
- Place the primary submit button (`Post`, `Publish`, `Create doc`, `Save`) in
  the bottom-right of the composer footer. Focus on the editor highlights the
  outer container border in `--color-accent`.

### Avatars, Activity Rows & Forms

- **Avatars:** Initials in `--radius-full` circles: `--color-accent-tint` with
  `--color-accent` text for people, `--color-agent-tint` with `--color-agent`
  text for agents. Sizes: `30px` in the header, `24px` in activity feeds and the
  People rail, `20px` for inline assignees.
- **Activity row:** `24px` avatar, `**Keith** added the card *title*` (item
  title in `--color-link`), with the local relative timestamp on the next line
  in `--text-sm` muted `tabular-nums`.
- **Forms:** One column, `44rem` at most (`.page--narrow` and `.page--reading`
  are the same width), never inside a bordered card. The actions end the form
  (`form_actions`): the one primary button, then **Cancel** as a secondary
  button that goes back where the person came from. Labels in `--text-body`
  weight `600`. Text inputs `38px` tall on
  `--color-surface` with `1px solid var(--color-border-input)` and `--radius`,
  shifting border to `--color-accent` on focus. Keep `:focus-visible` visible
  everywhere (`2px solid var(--color-focus); outline-offset: 2px;`).

### Copy & Words

- **Product name:** `Cairn` in prose and UI; lowercase `cairn` in the header
  wordmark.
- **Domain vocabulary:** `project`, `board`, `column`, `card`, `step`,
  `to-do list`, `to-do`, `message`, `doc`, `file`, `link`, `folder`, `event`,
  `check-in`, `milestone`, `comment`, `member`, `client`, `agent`, `owner`,
  `work request`. A written page in Docs & Files is a **doc**, never a note
  (the model is still `Note`); **My notes** are a person's private notes, a
  different thing.
- **Work request states:** `Queued`, `Started`, `Finished`, `Failed`,
  `Cancelled`.
- **Local relative timestamps:** Wrap timestamps in `<time datetime="<%= ts.iso8601 %>">`
  with `%Y-%m-%d %H:%M` (`l(time, format: :cairn)`) as the server-rendered
  fallback. `local_time_controller.js` localizes them to the reader's time zone
  (`5m ago`, `Today 1:12am`, `Dec 8`) with the exact local date and time in the
  `title` tooltip. Due dates remain `%Y-%m-%d` (`2026-12-04`) with `tabular-nums`.
- **Empty states:** One plain, direct sentence (`Nothing posted yet.`,
  `No open to-dos.`). The action to create one is the section's button, not an
  inline link inside the sentence.
- **Punctuation:** Avoid em-dashes and spaced en-dashes in UI copy.

## 7. Reference `:root` CSS Token Block

This block defines the authoritative token layer for
`app/assets/stylesheets/application.css`.

```css
@font-face {
  font-family: "Figtree";
  src: url("Figtree-Variable.woff2") format("woff2");
  font-weight: 300 900;
  font-display: swap;
}

:root {
  --font-body: "Figtree", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  --font-mono: ui-monospace, "SF Mono", Menlo, Consolas, monospace;

  --text-heading: 1.125rem;
  --text-body: 0.9375rem;
  --text-sm: 0.8125rem;

  --space-1: 0.25rem;
  --space-2: 0.5rem;
  --space-3: 1rem;
  --space-4: 1.5rem;
  --space-5: 2.5rem;
  --space-6: 3rem;

  --radius-sm: 0.25rem;
  --radius: 0.5rem;
  --radius-lg: 0.75rem;
  --radius-full: 999px;
  --content-width: 72rem;

  --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
  --duration-fast: 150ms;
  --duration-normal: 200ms;

  --color-bg: #f6f7f9;
  --color-surface: #ffffff;
  --color-surface-2: #eceff3;
  --color-surface-3: #e2e6ed;
  --color-border: #dfe3ea;
  --color-border-highlight: transparent;
  --color-border-input: #c5ccd6;
  --color-border-strong: #6f7785;
  --color-text: #111318;
  --color-muted: #525866;
  --color-accent: #166534;
  --color-accent-hover: #14532d;
  --color-accent-text: #ffffff;
  --color-link: #166534;
  --color-accent-tint: #e8f5ec;
  --color-focus: #166534;
  --color-agent: #1d4ed8;
  --color-agent-tint: #e8f0fe;
  --color-waiting: #92400e;
  --color-waiting-tint: #fef3c7;
  --color-today-tint: #fef7e6;
  --color-done: #166534;
  --color-done-tint: #e8f5ec;
  --color-danger: #b42318;
  --color-danger-tint: #fef2f2;
  --color-notice-bg: #e8f5ec;
  --color-notice-text: #14532d;
  --color-alert-bg: #fef2f2;
  --color-alert-text: #991b1b;
}

@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    --color-bg: #0b0e13;
    --color-surface: #141922;
    --color-surface-2: #1b222e;
    --color-surface-3: #232b3a;
    --color-border: #262e3d;
    --color-border-highlight: rgb(255 255 255 / 0.06);
    --color-border-input: #364154;
    --color-border-strong: #687387;
    --color-text: #eef0f4;
    --color-muted: #9aa3b2;
    --color-accent: #1d7a46;
    --color-accent-hover: #166534;
    --color-accent-text: #ffffff;
    --color-link: #5ce08e;
    --color-accent-tint: #13291d;
    --color-focus: #5ce08e;
    --color-agent: #60a5fa;
    --color-agent-tint: #152238;
    --color-waiting: #f59e0b;
    --color-waiting-tint: #2c2111;
    --color-today-tint: #26221a;
    --color-done: #4ade80;
    --color-done-tint: #13291d;
    --color-danger: #f87171;
    --color-danger-tint: #2e1618;
    --color-notice-bg: #13291d;
    --color-notice-text: #a7f3d0;
    --color-alert-bg: #2e1618;
    --color-alert-text: #fecaca;
  }
}

body {
  font-family: var(--font-body);
  font-size: var(--text-body);
  line-height: 1.47;
  color: var(--color-text);
  background-color: var(--color-bg);
}

h1 {
  font-size: 1.75rem;
  line-height: 2.125rem;
  font-weight: 700;
  letter-spacing: -0.025em;
}

h2 {
  font-size: var(--text-heading);
  line-height: 1.5rem;
  font-weight: 600;
  letter-spacing: -0.015em;
}

h3 {
  font-size: var(--text-body);
  line-height: 1.375rem;
  font-weight: 600;
}

:focus-visible {
  outline: 2px solid var(--color-focus);
  outline-offset: 2px;
}

@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after {
    animation-duration: 0.01ms !important;
    animation-iteration-count: 1 !important;
    transition-duration: 0.01ms !important;
    scroll-behavior: auto !important;
  }
}
```

## 8. Pre-Ship Visual Verification Checklist

Before merging any UI implementation pass, verify the live application across
both viewports and both color schemes:

- [ ] **Viewports & themes:** Inspect desktop (`1440x900`) and mobile
  (`390x844`) in both Light and Dark modes across all six page archetypes.
- [ ] **Zero horizontal overflow:** No unintended horizontal page scrolling on
  desktop or mobile (only the full-bleed board lane track scrolls horizontally).
- [ ] **Shell & frame:** The top bar and the dock as in section 5.1 at each
  width (places beside, under, or sharing the row), a stronger brand lockup
  than anything near it, and every project page in the one frame (breadcrumb,
  `h1`, actions, Tools menu at the right).
- [ ] **Typography discipline:** Figtree loaded from local assets, strict 3-size
  body scale (`--text-heading`, `--text-body`, `--text-sm`), zero `< 13px`
  (`0.8125rem`) text above the fold, `tabular-nums` on all dates and counts,
  sentence case everywhere.
- [ ] **Zero pill soup & clutter:** Human assignees and due dates render as
  plain metadata (not pills); tinted badges and chips appear only for the uses
  in section 6; at most one primary CTA per view; forms in one column with
  Cancel and the right word (Create, Add, Post, Save); no nested card-in-card boxes; no
  permanent board tutorial paragraph or permanently open add-card forms.
- [ ] **Transitions & accessibility:** Explicit CSS transition properties only
  (zero `transition: all`, zero `ease-in`), `@media (prefers-reduced-motion: reduce)`
  honored, visible `:focus-visible` rings, WCAG AA contrast verified.
- [ ] **Copy hygiene:** Local relative timestamps through `local_time_tag`
  (absolute `%Y-%m-%d %H:%M` only as the server fallback and the tooltip),
  due dates as `%Y-%m-%d`, direct empty states, zero em-dashes in UI copy, and
  "doc", not "note", for docs.

### Docs Screenshots

The documentation's screenshots are taken from the running app at `1440px`
wide with invented sample data, and regenerated when the screens they show
change: `docs/images/cairn-light.png` and `docs/images/cairn-dark.png` (the
docs home), `docs/images/board.png` (the README), and every image under
`docs/images/guide/` that a guide page shows. Keep each under 400 KB.

## 9. Known differences

Places where the app, as of 2026-12-21, still breaks a rule above. They are
listed here for whoever changes those screens next; this document describes
the rule, not the exception.

- **An em-dash in UI copy:** the share panel's label "New link — copy it now,
  it is not shown again" (`app/views/integrations/_item_panel.html.erb`).
- **"Note" where a person reads "doc":** the hub activity line "published the
  note" (`ActivityHelper`), the History page's empty state "Each time the
  note's title or text changes" (`note_revisions/index`), the client hub's
  "Messages and notes" heading (`projects/sections/_messages`), and the
  Basecamp import page's list of what it creates.
- **One way in, except bookmarks:** the shell gives each thing one way in
  (section 5.1), but bookmarks still have three: the top bar's ribbon for the
  page, the dock's popover and the account menu's entry.
- **"Tab" where there are no tabs:** Edit project says "Turn off what this
  project does not use. Its tab goes away; nothing is deleted." Projects have
  had a Tools menu, not tabs, since the page frame (section 5.2).
