# Cairn: Design

How Cairn (called pmb until 2026-11-30) looks and talks. Written 2026-11-30,
after v1 (M0 to M12) was built, to guide one restyle pass before more features
land. The values below replace the `:root` block in
`app/assets/stylesheets/application.css`; once that pass is merged, the CSS is
the source of truth for values and this doc keeps the rules.

Cairn is its own design. It does not imitate Basecamp's look, layout or
wording (AGENTS.md), so the project page below is tabs plus an overview with a
side column, not a grid of tool cards.

## 1. What is wrong today

From screenshots of v1 on 2026-11-30:

1. **Boxes inside boxes.** Page background, then `.panel`, then
   `.project-tool` or `.todo-list`, then rows: three or four nested borders on
   one screen.
2. **No button hierarchy.** Pin, Edit and Archive look the same, at the same
   size as the one real action. Every action is a large outlined button.
3. **A sea of underlined links.** Headings ("To-do lists"), item titles and
   actions are all underlined accent text, so nothing stands out.
4. **A flat header.** Nav links, search, the person's name and Sign out sit in
   one row with equal weight.
5. **Weak type scale.** Titles, headings and body are close in size; meta text
   is not much smaller than body.
6. **Relative dates** ("1 day ago") where the project convention is absolute
   dates.
7. **Controls that look unfinished:** the empty progress bar reads as an
   input, the checkbox is a text glyph, drag handles are always visible.

## 2. Principles

- **One surface per thing.** Page titles and section headings sit on the page
  background. A list or card gets one surface (`--color-surface`, one border,
  `--radius-lg`). Never put a surface inside a surface.
- **One primary action per view,** filled with `--color-accent`. Everything
  else is secondary (outlined, small) or quiet (text only). Destructive and
  rare actions (Archive, Delete) go in the `•••` menu.
- **Links look like links only in prose.** Item titles are plain text that
  underline on hover. Section headings are never links; "All activity" style
  links sit at the right of the heading in `--color-link`.
- **Agents look like members, marked by one color.** An agent always shows as
  "Claude · Keith" (agent, then owner) on `--color-agent-tint`. Same rule as
  techat, so the two apps agree.
- **Quiet chrome, plum accent.** Warm stone neutrals; plum is used sparingly.
- **Light and dark,** following the system setting, as today.

## 3. Words

- Product name in prose and UI: **Cairn**. The wordmark in the header is
  lowercase **cairn**.
- Keep the plan's words: project, board, column, card, step, to-do list,
  to-do, message, note, comment, member, agent, owner, work request.
- Work request states: queued, started, finished, failed, cancelled (shared
  with techat).
- **Dates are absolute.** `2026-11-29 17:31` for times, `2026-12-04` for due
  dates. Replace `time_ago_in_words` in: `events/_event.html.erb`,
  `mentions/index.html.erb`, `work_requests/_work.html.erb`,
  `connector_tokens/_connector_tokens.html.erb`. Add a `:cairn` time format in
  `config/locales/en.yml` (`"%Y-%m-%d %H:%M"`) and use `l(time, format: :cairn)`.
- Empty states are one plain sentence: "Nothing posted yet." The action to
  fill it is the section's button, not a link inside the sentence.
- Sentence case everywhere, buttons included ("New list", not "New List").

## 4. Color

Existing variable names are kept so the restyle is mostly a value change; new
ones are marked **new**. Contrast checked 2026-11-30: every text color passes
4.5:1 on `--color-bg`, `--color-surface`, `--color-surface-2` and
`--color-accent-tint` in both themes; `--color-border-strong` passes 3:1.

| Variable | Light | Dark | Use |
|---|---|---|---|
| `--color-bg` | `#f4f3f0` | `#161615` | Page background |
| `--color-surface` | `#ffffff` | `#1e1d1c` | Header, lists, cards, inputs on bg |
| `--color-surface-2` **new** | `#ecebe7` | `#282725` | Hover, current nav item, chips, progress track |
| `--color-border` | `#dddbd5` | `#33312e` | Surface edges, row dividers. Decorative only |
| `--color-border-strong` **new** | `#8c8a83` | `#6e6b66` | Inputs, checkboxes (3:1) |
| `--color-text` | `#1d1c1a` | `#ecebe8` | Primary text |
| `--color-muted` | `#5d5b56` | `#a5a29c` | Descriptions, meta, timestamps, counts |
| `--color-accent` | `#7a3b69` | `#a8558a` | Primary button fill, done checkbox, progress, current tab underline, mark |
| `--color-accent-text` | `#ffffff` | `#ffffff` | Text on accent fill (7.9:1, 4.9:1) |
| `--color-link` **new** | `#7a3b69` | `#e3a3cd` | Links in prose, "All activity", item links in feeds |
| `--color-accent-tint` **new** | `#f3e6ef` | `#3a2132` | Person avatars, selected rows |
| `--color-focus` | `#7a3b69` | `#e3a3cd` | Focus ring (was orange; now matches the accent) |
| `--color-agent` **new** | `#3a5f8f` | `#8fb3e6` | Agent name chip text, agent avatar |
| `--color-agent-tint` **new** | `#e3ebf5` | `#1f2b3b` | Agent chip and avatar background |
| `--color-waiting` **new** | `#8a5a00` | `#e8b34a` | Work queued or started; due soon |
| `--color-done` **new** | `#2f6b3a` | `#6fcf87` | Work finished |
| `--color-danger` **new** | `#b42318` | `#f97066` | Work failed, overdue, destructive menu items |
| `--color-notice-bg` / `-text` | `#e7f1ea` / `#1f4d2c` | `#1d3325` / `#c5e6cf` | Flash notice (unchanged) |
| `--color-alert-bg` / `-text` | `#fbe9e7` / `#7a1f14` | `#3d1f1b` / `#f5c9c2` | Flash alert, form errors (unchanged) |

## 5. Type

Figtree (SIL Open Font License), self-hosted from `app/assets/fonts/` so
nothing loads from an outside service. System UI stays as the fallback.

| Use | Size / line | Weight |
|---|---|---|
| Page title (`h1`) | 26 / 32px, -0.015em | 700 |
| Section heading (`h2`) | 17 / 24px | 600 |
| List or card title (`h3`) | 15 / 22px | 600 |
| Body, rows, inputs | 15 / 22px | 400 |
| Buttons | 14px (small: 13px) | 600 |
| Meta: timestamps, counts, chips | 13 / 18px (chips 12px) | 400 (chips 600) |

## 6. Space and shape

Keep the existing scale and add one step:
`--space-1` 4px, `--space-2` 8px, `--space-3` 16px, `--space-4` 24px,
`--space-5` 40px, `--space-6` **new** 48px.

| Variable | Value | Use |
|---|---|---|
| `--radius-sm` **new** | 4px | Nav items, menu items |
| `--radius` | 8px | Buttons, inputs |
| `--radius-lg` **new** | 12px | List and card surfaces |
| `--radius-full` **new** | 999px | Avatars, chips |
| `--content-width` | 72rem (was 64rem) | Main column plus side column |

Borders, not shadows. The one exception: the `•••` menu and dialogs may use
`0 8px 24px rgb(0 0 0 / .18)`.

## 7. Layout

**Header** (`layouts/application.html.erb`): 56px tall on
`--color-surface` with a bottom border.
Left to right: mark and wordmark; nav (Projects, Next, Mine, Mentions,
Activity) as 500-weight muted text, the current one on `--color-surface-2`
with `--radius-sm`; flexible space; search (240px, `/` focuses it); an avatar
button that opens a menu with the person's name, Profile, Members (owners
only) and Sign out. The name and Sign out leave the main nav.

**Pages:** no outer `.panel`. A page is a breadcrumb (13px muted), the title
row (title and description on the left, actions on the right), then content.

**Project page** (`projects/show.html.erb`):

1. Title row: name, description in `--color-muted`, actions Pin and Edit as
   secondary buttons, Archive in the `•••` menu.
2. Tabs: Overview, Boards, To-dos, Messages, Notes, Activity, People, with
   counts in 12px muted. Current tab: `--color-text` with a 2px
   `--color-accent` underline.
3. Overview: two columns, main (`1fr`) and side (320px), `--space-6` gap.
   Main: To-dos, Boards, Messages and notes, each a section heading with its
   small secondary "New ..." button on the right and one surface below. Side:
   Activity (last 3 to 5, "All activity" link) and People (avatars,
   "Manage" link). Below 60rem the side column drops under the main one.

## 8. Components

- **Buttons:** 32px tall, `--radius`, 14px 600.
  `.button` primary: accent fill. `.button--secondary` **new**:
  `--color-surface` with a `--color-border` edge, text in `--color-text`.
  `.button--quiet`: no border, text only, `--color-surface-2` on hover.
  `.button--small` **new**: 28px, 13px. Never more than one primary per view.
- **Item titles in lists:** `--color-text`, weight 500, no underline until
  hover.
- **To-do row:** 18px checkbox (1.5px `--color-border-strong`, 5px radius;
  done = accent fill with a white tick), title, then chips and meta on the
  right. Done to-dos: muted and struck through. Rows divided by
  `--color-border`, 8px by 16px padding. The drag handle shows only on row
  hover or focus, to the left of the checkbox.
- **Progress:** a 72px by 4px bar, `--color-surface-2` track,
  `--color-accent` fill, plus "1 of 3 done" in meta. Replace the native
  `<progress>` look so it never reads as an input.
- **Add a to-do:** last row of the list surface: input with placeholder "Add a
  to-do" (label kept for screen readers, visually hidden) and a primary
  "Add" button. Enter adds.
- **Chips:** 22px, `--radius-full`, 12px 600. Agent: "Claude · Keith" in
  `--color-agent` on `--color-agent-tint`. Due: muted on `--color-surface-2`;
  overdue in `--color-danger`. Work state: outlined in its state color
  (`--color-waiting`, `--color-done`, `--color-danger`, muted for cancelled).
- **Avatars:** initials on `--color-accent-tint` (people) or
  `--color-agent-tint` (agents), `--radius-full`, 30px in the header, 24px in
  feeds.
- **Activity row:** 24px avatar, then "**Keith** added the card *title*"
  (title in `--color-link`), the absolute time on the next line in meta.
- **Board columns** (`boards.css`): columns on `--color-surface-2` with
  `--radius-lg`, cards on `--color-surface` with a `--color-border` edge and
  `--radius`; the handle shows on hover only, as with to-dos.
- **Forms:** labels 14px 600; inputs 36px, `--color-surface`,
  `--color-border-strong` edge, `--radius`.
- **Focus:** keep the always-visible ring, now 2px `--color-focus`, offset 2px.

## 9. Starting `:root` block

Replaces the block at the top of `app/assets/stylesheets/application.css`.

```css
@font-face { font-family: "Figtree"; src: url("Figtree-Variable.woff2") format("woff2"); font-weight: 300 900; font-display: swap; }

:root {
  --font-body: "Figtree", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  --font-mono: ui-monospace, "SF Mono", Menlo, Consolas, monospace;

  --space-1: 0.25rem; --space-2: 0.5rem; --space-3: 1rem;
  --space-4: 1.5rem; --space-5: 2.5rem; --space-6: 3rem;

  --radius-sm: 0.25rem; --radius: 0.5rem; --radius-lg: 0.75rem; --radius-full: 999px;
  --content-width: 72rem;

  --color-bg: #f4f3f0; --color-surface: #ffffff; --color-surface-2: #ecebe7;
  --color-border: #dddbd5; --color-border-strong: #8c8a83;
  --color-text: #1d1c1a; --color-muted: #5d5b56;
  --color-accent: #7a3b69; --color-accent-text: #ffffff;
  --color-link: #7a3b69; --color-accent-tint: #f3e6ef; --color-focus: #7a3b69;
  --color-agent: #3a5f8f; --color-agent-tint: #e3ebf5;
  --color-waiting: #8a5a00; --color-done: #2f6b3a; --color-danger: #b42318;
  --color-notice-bg: #e7f1ea; --color-notice-text: #1f4d2c;
  --color-alert-bg: #fbe9e7; --color-alert-text: #7a1f14;
}

@media (prefers-color-scheme: dark) {
  :root {
    --color-bg: #161615; --color-surface: #1e1d1c; --color-surface-2: #282725;
    --color-border: #33312e; --color-border-strong: #6e6b66;
    --color-text: #ecebe8; --color-muted: #a5a29c;
    --color-accent: #a8558a; --color-accent-text: #ffffff;
    --color-link: #e3a3cd; --color-accent-tint: #3a2132; --color-focus: #e3a3cd;
    --color-agent: #8fb3e6; --color-agent-tint: #1f2b3b;
    --color-waiting: #e8b34a; --color-done: #6fcf87; --color-danger: #f97066;
    --color-notice-bg: #1d3325; --color-notice-text: #c5e6cf;
    --color-alert-bg: #3d1f1b; --color-alert-text: #f5c9c2;
  }
}

body { font-size: 0.9375rem; line-height: 1.47; }
h1 { font-size: 1.625rem; line-height: 2rem; font-weight: 700; letter-spacing: -0.015em; }
h2 { font-size: 1.0625rem; line-height: 1.5rem; font-weight: 600; }
h3 { font-size: 0.9375rem; line-height: 1.375rem; font-weight: 600; }
:focus-visible { outline: 2px solid var(--color-focus); outline-offset: 2px; }
```

Check the Figtree file name against the release you download; it is a
placeholder.

## 10. The restyle pass

One milestone, one PR. Suggested order, each step leaving the app working:

1. `application.css`: new `:root` block, font, type scale, focus ring.
2. Buttons and links: add `.button--secondary` and `.button--small`; turn
   most `button--quiet` uses into secondary; item titles plain; Archive and
   other rare actions into a `•••` menu (a `<details>` menu needs no JS).
3. Header: new layout and the avatar menu.
4. Drop the outer `.panel` on top-level pages; page title row and breadcrumb.
5. Project page: tabs and the two-column overview; restyle
   `overview.css`, `todo_lists.css`, `boards.css`, `comments.css`.
6. To-do checkbox, progress bar, hover-only handles, chips.
7. Absolute dates (section 3).
8. UI rename to Cairn: `<title>`, `application-name`, `theme-color`, the PWA
   manifest, the icons and the header wordmark. Renaming the repo, `bin/cairn`,
   the `Cairn` namespace and the domain was done separately (issue #30).
9. System tests: update selectors that relied on old classes or text; check
   both themes and a 375px-wide phone screen.

## 11. Still open

- Logo and app icon. The placeholder mark is three stacked rounded bars in
  `--color-accent`, narrowest on top.
- Whether plum is the accent for good.
- Exact tab contents for Boards, To-dos and the rest (today these are
  separate pages; the tabs can link to them first).
