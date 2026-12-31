# Changelog

What changed in each version of Cairn. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## Unreleased

- A late answer to an earlier search no longer replaces what the command palette
  shows.
- The card drawer no longer shows an earlier card's late answer over the one you
  moved to.
- Going back and forward right after opening a card keeps what you typed in it.
- Moving to another card right after a change keeps the right card in the address.
- **The Mac app now needs macOS 15 or newer.** A Mac on macOS 14 or older can no
  longer open it. If the version you have opens there, keep it, or open a Cairn
  server in the browser. Until now the app claimed to run on any macOS from 10.13, while parts of it were made for
  macOS 26.
- **The Linux app runs on Ubuntu 24.04 and newer, both packages.** The AppImage
  needed Ubuntu 26.04 before. The `.deb` now installs `tzdata`, which a minimal
  system may not have, and the app says so when the list of time zones is
  missing.
- An address with letters that arrive without their codes no longer gives an
  error page.
- The desktop app's server stops when the app ends, also after a force quit.
- The Docker image no longer carries the gems that are used only for tests and
  code checks.
- Once you are signed out, the sign-in page is all that shows.
- Going back to a page shows what is saved now, not what its fields held when you left.
- Saving the reason a card or to-do is on hold changes only the reason.
- What was typed at sign-in and not sent is gone when you go back to the page.

## 0.7.1 (2026-12-30)

On a Mac, the desktop app's buttons that ask first work again. There is no
setting to change, and nobody is signed out.

- **On a Mac, the desktop app's buttons that ask first work again.** Delete,
  move to trash, archive, revoke, remove and every other button that asks "are
  you sure" did nothing when pressed: no question came up and nothing changed.
  This was so in 0.7.0 and 0.6.2, and probably since the first desktop app,
  0.5.0. Browsers were not affected.
- **Updating the server is what brings this to a Mac app connected to it.** If
  you run a Cairn server, update it to 0.7.1; people's Mac apps then work as
  they are. Only someone who keeps Cairn on their own Mac, as a Local Workspace,
  has to install the new app.
- **Rotating a token now asks first.** "Rotate token", for an agent and for a
  personal access token, replaced the token at once, without the question it
  was meant to ask, in every browser and in the desktop app.
- **The question looks different, everywhere.** It is now Cairn's own box in the
  page instead of the browser's. The words are the same. The button that says
  yes carries the name of what it does, such as "Move to trash", instead of
  "OK". Cancel, Escape and a click outside the box all mean no. If what it asks
  about changes or goes away while it is open, it closes and nothing is done.
- A double click on a question's button no longer also presses what is behind
  it.
- **The Mac app no longer changes itself when it starts.** Its server wrote a
  small file inside the app, and macOS then no longer found the app as it was
  signed. It still opened.
- A file the app does not use is no longer shipped.
- **The guide covers more**: a first hour with Cairn, profiles, project folders,
  templates, Markdown export, GitHub links and webhooks. Installing and updating
  now start from the latest release, and this changelog is on the docs site.
- **Going back to 0.7.0** needs no restore: it works on the same data, and
  everyone stays signed in. The steps are in "Go back to an older Cairn" in
  `docs/DEPLOY.md`.

## 0.7.0 (2026-12-30)

A safer restore, drafts that survive a lost connection, and stricter server
addresses in the desktop app. Nearly everyone signs in once more. There is no
setting to change.

- **Nearly everyone has to sign in once more.** Any sign-in from before 0.6.0
  ends with this update, in a browser and in the desktop app. Sign in with the
  same password, and turn push notifications on again on that device if you used
  them. Sign-ins made on 0.6.0 or later carry on, and agent, API and MCP tokens
  keep working.
- **A restore is all or nothing.** One that is interrupted no longer leaves
  records, attachments and push keys from different states: Cairn finishes it
  the next time it starts. If it cannot, Cairn does not start, and its log says
  what to do. A start that finishes a large restore can take minutes; let it
  run. See "Restore" in `docs/DEPLOY.md`.
- **`bin/cairn restore` is refused while Cairn is running** on the same data
  folder, or another restore is. Stop it first, as the guide always said. A
  Cairn started during a restore waits for it.
- **Going back to 0.6.2** needs no restore: it works on the same data, and
  sign-ins made on 0.6.0 or later keep working. The steps are in "Go back to an
  older Cairn" in `docs/DEPLOY.md`. Check first that no restore is unfinished,
  as 0.6.2 does not look for one. Older sign-ins stay ended. 0.6.2 refuses a
  backup made by 0.7.0, so keep one from before the update.
- If Back cannot reach the board, the card drawer keeps what you typed
  even when the browser still reports a connection. Back after Escape
  keeps the board on screen too. The board retries through server errors
  and catches up automatically. Forward reopens a draft kept while you
  started another card. It also keeps edits made as the drawer opens if
  you go Back and then Forward before the board loads. A saved step
  clears from the field.
- Tab stays in the open card drawer. Escape and the close button
  return focus to the card.
- In the command palette, a match stays under the pointer while you click
  it. Enter follows your selection as results arrive. Typing clears the
  selection, and holding Enter no longer picks a project for you.
- Returning to Notifications in Chrome no longer leaves the page stuck
  checking whether the browser can get push notifications.
- The Notifications page checks push again when you go Back and hides the
  option to turn it on when it is already on or blocked. Turning it on uses
  the same service worker that checks its status. Once registration finishes,
  the page waits up to 15 seconds for the worker to activate.
- Choosing a command while search results are arriving no longer leaves
  a cancelled search error in the browser console.
- The deployment guide drops the old pmb migration steps. Research notes
  remain in the repository and no longer appear on the docs site.
- Live updates keep the command palette on the current step and leave the
  keyboard shortcuts dialog open.
- **The desktop app takes a server address only written out in full**, such as
  `https://cairn.example.org` or `https://cairn.example.org:8443`. A saved
  server whose address it no longer accepts stays in the list, marked to edit
  or remove, and is not opened. If it was the one in use, the app opens on the
  list and waits for you to choose. Every other saved server works as before.
  An address typed with another full stop, such as `。`, gets a hint to use a
  period.
- **Fixed: the desktop app reaches servers at an IPv6 address**, such as
  `https://[2001:db8::1]`.
- **Fixed: a server the desktop app could not save is not left half added,
  edited or removed.** The list stays as it was, so you can try again.
- **Formatted text shows only its own styles.** Of the style names (`class`)
  in a saved, pasted or imported text, a page now uses only the ones formatted
  text is written with: nested lists, tables, images side by side, files,
  mentions, checklists, footnotes and a code block's language. Any other is
  left out when the text is shown; its words stay, and nothing stored is
  changed. A text pasted or imported from another program may look plainer than
  before. The same holds for the description of a file or a link, which keeps
  its simple markup.
- **Fixed: a code block's language keeps its symbols.** A block an agent sends as
  `c#`, `c++` or `objective-c++` is labelled and exported as that, not as `c` or
  `objective-c` (#240). Blocks sent before keep their short label on the page,
  and export with the whole one unless they were edited since.
- **The desktop app accepts only its own launcher address for this system.**
  Any other address on the launcher's host name is not opened, in the window or
  in the browser.
- **A damaged list of saved servers is always kept.** When the desktop app
  cannot read the list, it keeps a copy as `server-profiles.json.bad`, beside
  it, before it starts a new one. A list that was no longer text used to be
  left out, and the next change wrote over it.
- Project docs are called docs everywhere, including the descriptions agents
  and programs read in the API, MCP and `bin/cairn`. Nothing they send changes:
  types, fields, tools, commands and addresses still say `note`.
- Deleting a calendar event warns that its comments go too and, for a repeating
  one, that the whole series does.
- Admin has one **Download backup** button, under Backups.

## 0.6.2 (2026-12-29)

Fixes to sign-in, the trash, restores, the card drawer and what clients see.
There is no database change and no setting to change.

- **Sign-in attempts are limited per account too.** Thirty tries in three
  minutes at one email address, from however many network addresses, then a
  wait of a few minutes, even with the right password; before, only each
  network address was limited (to ten). Nobody already signed in is signed out.
- **Webhooks and connected apps are kept from more cloud metadata addresses**,
  whatever `CAIRN_ALLOW_LOCAL_WEBHOOKS`, `CAIRN_WEBHOOK_ALLOW` or a
  connection's private-address switch allow: all of `169.254.0.0/16`, the
  Azure, Oracle and Google IPv6 ones, and any of them written as IPv6.
- **`bin/cairn` no longer passes control characters on to the terminal** from
  what a server sends: text loses them and JSON has them escaped. An answer
  that is not JSON is one sentence rather than an error quoting it.
- **Fixed: programs following the events feed missed events after a restore.**
  A restored database gave out event ids again that a program's cursor had
  already passed, so what happened next was skipped. `bin/cairn restore`
  now moves the next ids on to the time of the restore, on the same machine or
  a new one, for `GET /api/events` and for connected apps. They stay whole
  numbers, only larger.
- **Fixed: an item in the trash is out of reach until it is restored.** A
  card, to-do, message, doc, file or link in the trash, with its steps,
  comments, votes, reactions and labels, can no longer be changed or exported
  as Markdown from the web, and its files are no longer served, to the team
  or to clients. A page opened before it was trashed cannot change it either,
  Activity shows its title but not its comments' words or its steps' names, and
  work an agent was given on it reads cancelled, without the description.
  An old link to it, to its export or to one of its files answers "not found",
  and a program using the API or MCP is refused the same way.
  Restoring it brings everything back.
- **Fixed: a project's list of boards colors finished cards by the board's
  finishing column**, the one chosen or the one named Done, not by whichever
  column is last.
- **Fixed: a Copy button says "Not copied" when the browser refused.** On an
  install without https it said "Copied" either way, even for a token shown
  once.
- **Fixed: in the desktop app, a server that cannot be removed says why.**
- **Fixed: an activity, inbox or check-in address with an unreadable `before`**
  shows the newest instead of an error page or nothing. A check-in answer sent
  with a date that is not one is refused, rather than replacing today's.
- A Docker image built from a checkout with desktop builds in it no longer
  includes them.
- **Fixed: a comment that mentions someone, posted through the API with only
  the mention's id, can be edited** (#167).
- **A person who became a client can see and revoke the personal access tokens
  they made before**, on their profile (#163).
- **Fixed: a card exported as Markdown lists what blocks it and what it
  blocks**, and which of those are finished, as far as the reader may see
  those cards (#137).
- **Fixed: clients keep the activity of someone since removed from the
  project**, shown as "Someone" (#175).
- **Fixed: a save refused in the card drawer keeps the form and what was
  typed, and says why** (#172).
- **Fixed: going Back while a card saves no longer shows an old board, and
  going Back once the browser says it is offline no longer loses a draft.**
  A connection that has died without the browser noticing can still lose one
  (#179).
- Gems with published security advisories are updated, and the acceptance now
  checks for new ones. Cairn no longer needs libvips.
- **A restore pauses connected apps and webhooks first**, before the backup's
  database is put in place, so they are paused even if the restore then fails.
  `--keep-connections` leaves them on, as before.
  Old sessions that a restore ends are ended at the same point.

## 0.6.1 (2026-12-24)

One fix to the HTTP API.

- **Fixed: a `null` in a list of ids cleared the list.** Sending
  `{"blocked_by_ids": [null]}` or `{"assignee_ids": [null]}` to the HTTP API
  took every blocker or assignee off. A `null` in any list of ids is now
  refused (422), as MCP already did, and only `[]` clears (#136).

## 0.6.0 (2026-12-22)

Connected apps, milestones, blocked-by between cards, an Agents page, nightly
backups, and a review of the whole app with its fixes.

- **Fixed: a Markdown table could hang the server.** A table written through
  the API or MCP with `<word>` in a cell (for example `| --out <path> |`) sent
  the converter round forever and held a server thread for good. Such cells
  now come through as plain text.
- **Connected apps (Link v1).** The owner can pair Cairn with another app they
  run, such as a CRM, on **Admin → Connected apps**: make a one-use pairing
  code, or connect to an app by its address and code. A paired app sees
  plain-text previews of the projects linked to it, hears when a to-do list is
  completed, a hill chart passes the top or reaches done, or a project is
  started, archived or restored (signed Standard Webhooks pushes, and a pull
  feed), and can start a project from a won deal, once per deal, from a
  template the owner allowed. The deal shows as a chip on the project's page
  to its team, never to clients, and never with its value. Nothing of this
  shows until an app is connected. See `docs/LINK.md`.
- **A team chat as a connected app (Link v1, `cairn <-> techat`).** Pair a
  chat and grant it the new `items:write`: a team member links a project to a
  chat room by its address (an **Open project chat** chip on the project's
  page), the room hears when a card moves, a to-do list is completed, the hill
  chart passes the top or reaches done, a check-in is answered (how many, never
  what) or the project is archived, and **Send to Cairn…** in the chat makes a
  card or to-do in the linked project, once per `Idempotency-Key`, with the
  message as a team-only **Sent from** link. Nothing from the chat ever starts
  an agent: a connection never passes `Access#start?`, and a card never goes
  into a column with an automation. Clients see none of it. The Link v1
  contract copy is now `link-protocol` commit `3425444`.
- **Restores pause connected apps and webhooks.** `bin/cairn restore` now
  pauses every connected app and outbound webhook before Cairn serves a
  request, so a restored copy cannot post as the live install. Resume them on
  the live install, or **Forget locally** on a copy;
  `--keep-connections` keeps them as they were.

- **The sign-in cookie is now `cairn_session_id`**, so another app on the same
  host that also calls its cookie `session_id` no longer signs you out of
  Cairn (or Cairn out of it). A browser signed in before keeps working: the old
  `session_id` cookie is still read, for this release only, and swapped for the
  new one on its next page. Signing out clears both. Live updates follow the
  same rule.
- **Absolute links in the API.** With `CAIRN_URL` set, every `path` in what the
  HTTP API and MCP answer comes with a `url` beside it (and `download_path`
  with `download_url`). A project link's and a calendar event's `url` is still
  where it points; their own page in Cairn is `web_url`. With `CAIRN_URL`
  unset, answers are as before.

The fixes and additions below came out of a review of the whole app on
2026-12-21 (#100).

- **Docs live in Docs & Files.** The separate Notes tool and page are gone:
  old Notes links open your docs, and moving a doc no longer reorders Docs &
  Files. Earlier versions of a doc keep their images and files, and restoring
  a version brings them back. Link tiles are compact, doc previews are easier
  to read, a draft started in a folder shows there, marked Draft, and files
  and links have one delete, **Move to trash**.
- **One top for every page in a project.** Each page has a small trail back to
  Projects and the project, its own title, and a Tools menu at the right. A
  project's home page no longer shows empty cards: tools with nothing in them
  yet are one row of "New board, New to-do list…" links, and each card is only
  as tall as what is in it. New projects start with Boards, To-dos and Docs &
  Files; turn others on from Edit project. Existing projects are unchanged.
  The projects list leaves out counts that are zero and shows when each
  project was last active.
- **The dock, the theme switch and forms.** The bottom dock is Projects, Next,
  Mine, Calendar, Agents and Activity. Mentions is a filter in your inbox
  (`/mentions` goes there), and My notes and Bookmarks are in the account
  menu. The theme switch is in the top bar and the account menu, no longer on
  your profile. Forms have one width, a Cancel button beside the main one, and
  buttons that say Create, Post or Save. Signing in with a wrong password
  keeps the email address you typed, opening the sign-in page while signed in
  takes you home, and "Not allowed" is a proper page with a way back.
- **Boards.** The filter now hides the cards that do not match and is kept in
  the address, so a filtered board can be shared as a link and survives live
  updates. The board fits the window: columns scroll inside themselves and
  nothing sits under the bottom bar. Someone else's change no longer closes
  the card you have open, loses what you typed, re-opens collapsed columns or
  drops your filter, and a change made in a card's quick peek shows on the
  board straight away. A card open in quick peek follows what others do to it
  (title, details, steps, comments) while keeping what you are typing, and
  says so if the card goes to the trash. With a card open in quick peek, `j` and `k` (or the
  arrows) go to the next and previous card in its column. Select mode can also
  unassign, set priority, add a label, clear the due date (it asks first) and
  move cards to trash; its bar keeps Move, Assign and Set due date in view and
  puts the rest under More. Table view's text filter matches only a card's own
  words and its empty cells are blank. Archived cards shows how many there
  are, pages past 50 and has Restore on each card. The assignee filter and
  Assign list only the team, not clients. The board's Rename button is now
  Board settings.
- **Archive a board, and choose its finishing column.** A board can be
  archived and restored from its settings, the API and MCP; an archived board
  is read-only and listed under "Archived boards". Each board can name its
  finishing column, or leave the automatic rule (the first column named Done,
  Complete, Completed or Finished, else the last). Mine, What is next, the
  project's home page, repeating cards, Done dividers and merged pull requests
  all use it.
- **Blocked by and blocking.** A card can be marked as blocked by other cards
  in the same project. Its details list what it is blocked by and what it is
  blocking, and you add a blocker by typing part of its title. A card waiting
  on an unfinished card shows a quiet "Blocked" mark on the board and in Table
  view, which goes once the blocker is finished, archived or trashed. A card
  cannot block itself and blockers cannot loop. Moving a card to another
  project removes these links and says so. Agents and the API read and set
  them as `blocked_by_ids`, and card answers and `next_work` say whether a
  card is blocked. Adding or removing a blocker shows in Activity and the
  events feed (`blocked` and `unblocked`, with the other card as `blocker`).
  Clients see these rows, and that activity, only for cards shown to them;
  nothing says that there are others.
- **Milestones.** A project can have milestones, each a name and a target
  date, started from the project's `•••` menu and hidden until the first one
  exists. Cards and to-do lists are put on a milestone from their details or
  in bulk on a board. Milestones show on the project's home page with
  progress, on the Calendar and in `.ics` feeds on their date, and as a filter
  (`?milestone=`) on Board and Table views. The HTTP API and MCP list, read,
  create, update, delete and assign them.
- **Cards and to-dos.** Typing or picking a due date saves once, after a
  complete four-digit year or on Enter or leaving the field, and a newly
  entered date has to fall between 2000 and 2100; an item saved earlier with a
  wrong year can still be edited. In quick peek and on a narrow screen the
  details (and agent work, if any) sit under the title in two columns, with
  GitHub and Sharing below the comments. Moving a card from its details is one
  Column menu, with no separate Move button. An archived card's steps and
  labels are read-only. Drag handles on to-dos no longer show grey boxes or
  overlap the checkboxes on a phone. A to-do list page shows the 20 most
  recently completed to-dos with "Show all". Bulk "Set due date" on to-dos
  needs a date, and "Clear due date" asks first. Duplicating a card or to-do
  with files into another project copies the files, and skips assignees who
  are only clients there.
- **`[[` links and plain addresses.** Typing `[[` in any formatted text box
  lists the cards, docs, messages and to-dos of the same project as you type
  and inserts a `[[Title]]` link. `[[Title]]` links now work in comments, and
  a bare `http://` or `https://` address becomes a link.
- **What is next, the hill chart and Trash.** What is next counts every
  overdue and on-hold card in all open columns, names the overdue ones with
  links, links the count to the board filtered by `?overdue=1`, and shows the
  top waiting card for a project with nothing in progress. A project with
  Boards or To-dos turned off no longer shows them in What is next, on the
  hill chart or as a place to move to. A board or to-do list can be taken off
  the hill chart and put back where it was, and names at the same spot on the
  hill stack instead of overlapping. Trash says where each card and
  to-do came from and notes when its list or board is archived; a trashed
  to-do can no longer be moved, completed or reopened. Things in the trash are
  left out of bookmarks, the command palette and the inbox, take no new
  comments, and show in Activity without a link, marked "(in trash)".
- **Inbox and notifications.** Opening a card, to-do, message, doc, event,
  check-in, file or link clears your unread notifications for it. The inbox
  says which project each notification belongs to, groups several about one
  item into one row with a count, and has "More" past the first 100. A new
  message has its own "New message" notification and settings row (on by
  default) instead of counting as a mention. Commenting on an item, or being
  told of a new message, subscribes you to its replies; muting still silences
  it. On the message form, "Notify when published" sits above Post with
  Everyone and No one and a count of who will be told. Editing a comment
  updates it in Activity, and deleting one removes its words there. The unread
  badge no longer slows pages as notifications build up.
- **Search and the command palette.** Search puts cards, docs and messages
  first, marks archived projects, pages with "More results", filters Open or
  Done, and finds check-in answers by kind. The palette (`Ctrl K`, `Cmd K` on
  a Mac, or `/`) makes a **New card**, **New to-do**, **New doc** or **New
  message** from anywhere, starting with the project you are in, and lists
  **Calendar** and **Agents**. Inside the editor `Ctrl K` makes a link. The
  API and MCP `search` take `status` (`open` or `done`) and `page`, and
  renaming or reordering columns keeps Open and Done right.
- **Calendar and check-ins.** Event times show in your own time zone, and
  each event is on its day there, in the grid, the agenda, Mine and on the
  project's home page; all-day events and due dates keep their dates. Ticking All-day turns the times into dates. A monthly event on the 29th to
  31st falls on the same days in Cairn and in a subscribed calendar.
  Subscribed entries link back to Cairn and list who is attending, people are
  told when they are added to an event, and the calendar has a Mine filter.
  New check-ins use your install's time zone, and a monthly check-in has a day
  of the month and stays on it. Check-ins show the last eight rounds with
  "Earlier", and the messages list pages. On a phone, weekday names and dates
  no longer break mid-word.
- **Clients.** **View as client** on a project's `•••` menu shows the project
  as a client on it sees it, read-only, with a banner and a way back. Clients
  can open Docs & Files and see what is shared with them, their search finds
  what is shared with them however much else matches, and they can use Export
  .md on items shown to them. Clients no longer see decision votes: no
  ballots, voters, notes or outcome. "Notify when published", the `@` menu on
  items clients cannot see, new check-in participants and a vote's default
  quorum offer only the team, and "Notified N people" counts only the people
  told. Team members no longer see the names of clients on projects they are
  not on. A client-only account's dock shows just Projects, and its profile
  offers no agents or tokens. A client stays a client account after leaving
  every project, until the owner puts them on a team; on a project's People
  tab such people are marked "(client elsewhere)" and are added as clients
  unless the owner says otherwise.
- **People, invitations and accounts.** The owner can hand ownership to
  another person (it asks for the owner's password; `bin/cairn user owner
  --email` does the same on the server), and the old owner stays on every
  project as a team member. You can change the email you sign in with on your
  profile, and the owner can change anyone's from Members; doing so signs out
  other sessions and stops password-reset links sent to the old address. A
  client invitation has to name a project, and an invitation can be made for
  one email address, fixed on the join form. An invitation to a project since
  deleted says so instead of creating an account, and shows as "Project gone"
  on Members. The owner can restore a removed person from a "Removed" list on
  Members or with `bin/cairn user restore --email`. Removing someone from a
  project asks first.
- **Public links.** Admin and each project's People page list the public
  links, with who shared each, when it expires, and Revoke. Removing a person
  turns off the links they made. A link to a card on an archived board stops
  working while the board is archived. A doc's public link no longer serves
  files that only an earlier version of the doc had. Public pages say who
  shared them, show mentions as plain names and steps as checkboxes.
- **An Agents page.** In the account menu, the dock and the command palette.
  It shows each of your agents: whether it is online or pulling, what it is
  working on and what is queued for it, whether it is read-only, and its
  projects; the owner of Cairn sees everyone's, grouped by owner. Rename an
  agent or make it read-only without changing its token, and "All my projects"
  puts a new agent on every project you are on. Connectors, personal access
  tokens and "How to connect" are here now, so your profile keeps just you. An
  agent that works only through MCP or the API shows "No connector" and when
  it was last active, and one that takes its own work shows "Pulling", never
  "Connector offline".
- **Agents over MCP, the API and the command line.** New MCP tools
  `read_work`, `me`, `cancel_work` and, for a person's token that may start
  agents, `start_work`; reading a card or to-do also shows the agent work on
  it. An agent reporting on cancelled work is told who cancelled it and why,
  and one that may not start projects is told its owner can allow it. Markdown
  that takes too long to read is refused with a clear error instead of tying
  up the server. `bin/cairn … list` takes `--cursor` and `--all`, and
  `bin/cairn work report` takes `--exit-status`. Agent work times show in your
  own time zone.
- **Connected apps (Link v1).** A link another app makes to a Cairn project
  now waits on the project's page until someone on the team accepts it, and
  until then that app sees nothing of the project. Pairing grants nothing
  until you choose: "A CRM" and "A team chat" tick what each needs, and
  **Change permissions** changes it afterwards. A CRM starts at most one
  project per won deal. A card or to-do sent from a chat keeps its "Sent from"
  link when moved to another project (updating Cairn also puts right the links
  of items moved before this), shows "via" the chat in Activity, and never
  lands in a to-do list shown to clients. A connection whose keys can no
  longer be read, after moving Cairn with a new `SECRET_KEY_BASE`, says "Pair
  again". After a restore, paused webhooks say "Paused by a restore" and
  **Admin** lists everything the restore paused, with **Resume all**.
- **Backups, the desktop app and the installed web app.** Nightly backups now
  run on their own, in Docker and the desktop app: archives go to `backups/`
  in the data folder, the last 14 are kept, and **Admin** shows the last run
  and its size. **Download backup** streams the archive as it is written. The
  desktop app's local workspace keeps one port across launches, notices when
  its server stops and offers Restart with the log's path, trims `desktop.log`
  to 5 MB, stops the server cleanly on quit, and adds **Workspace → Reset
  local owner password…**. The installed web app shows a plain "You're
  offline" page when a page cannot be fetched.
- **The desktop apps start on any computer.** The macOS app needed an OpenSSL
  installed by Homebrew and would not start without it; it now carries all it
  uses (#125). Jobs (reminders, webhooks, nightly backups) run on Windows too,
  where they did not (#126). Opening Cairn twice shows the open window instead
  of starting a second server on the same data; a server left behind by a
  crash, of this version or 0.5.0, is stopped at the next start; ending the app
  with a signal stops its server; and opened again while it is still quitting,
  it waits and opens (#162).
- **Webhooks, push notifications and connected apps try IPv4 when IPv6 does
  not get through.** On a computer with an IPv6 address but no route out (as
  Tailscale can leave it), anything sent to a host with both failed (#149).
- **Fixed before release, from a review of it.** A connected app gets Link v1's
  own answers (401, 404, 422 and so on) instead of a 500, and several requests
  at once just after a start no longer break "Start project". Changing what
  blocks a card changes its `lock_version`. Restoring a backup from an older
  Cairn lists the webhooks it paused, and one from a newer Cairn is refused
  before anything is touched. Markdown nested too deep is a 422, webhooks
  cannot be sent to more ways of writing a private IPv6 address, and a broken
  time zone cookie or an oddly shaped GitHub delivery is no longer an error.
- **Quick hands.** Two quick changes in the card drawer both show on the board
  behind it (#153, #164, #169, #173, #174), and the command palette keeps the match you
  moved to when results arrive late (#154). Edit on a comment in the drawer
  opens its page (#170), Back comes back to the board after the drawer was open
  (#176, #178), and a card no longer opens there as "Content missing" (#177).
- **Clients and the API.** A client's own token no longer reads what the team
  asked of an agent, that an agent works on a card or to-do, milestone names,
  or the names of columns with nothing shown to them; the first is in 0.5.0
  too. Their pages no longer show the state of an agent's work on a to-do
  (#157), nor their activity a hidden column, a deleted step (#165) or a
  person who is not on the project (#171). A client-only account can no
  longer make tokens or agents by a hand-made request.
- **A browser signed out by a restore stays signed out.** The sign-in cookie
  held a number that a restore could give out again, and a browser that still
  had it was then signed in as someone else; in 0.5.0 too (#156, #168). It
  now holds a random token, and restoring a backup made before this version
  signs everyone out. Browsers signed in before the upgrade stay signed in, so if
  you ever restored a backup in place on an earlier version, have everyone
  sign out in every browser and on every device once after the upgrade, or
  end all of a person's sessions with `bin/cairn user passwd --email EMAIL`.
- **Also from that review.** Connected apps go to the new owner when ownership
  is handed over, an event a connected app sent that could not be applied can
  be sent again, a night without a backup (a desktop app that was closed) is
  made up for within 15 minutes, and an `Idempotency-Key` that is not plain
  ASCII or an id too large is refused instead of a 500. An install that ran
  `main` before this release and upgraded over the milestones change lost the
  "Sent from" links on its cards; upgrading from 0.5.0 loses nothing.
- **Kept out of the server log.** Share links, calendar feeds, invitations and
  password reset links no longer appear in the server's request log.

## 0.5.0 (2026-12-15)

Signed desktop apps, full AI-forward HTTP/MCP/CLI connectivity, card priority, and Mine workload views.

- **Desktop apps (Tauri v2).** Native installers bundling portable Ruby 3.4 and
  Cairn for macOS (Developer ID signed, Apple-notarized and stapled `.dmg`),
  Windows (Azure Artifact Signing `.exe` NSIS installer), and Linux (`.deb` and
  `.AppImage`), launching Puma directly against a local user data directory.
- **Personal access tokens.** Make as many as you like on the new **Connect**
  page, with scopes, rotation and snippets to paste. What one does is shown as
  yours, "via" its name. Starting agents is off unless you tick it.
- **The whole API.** Projects, boards, columns, cards, to-do lists, messages,
  notes, folders, files, links, calendar events, check-ins, labels, reactions, the
  trash and bulk changes, over HTTP and MCP. Everything that worked before works
  the same. New: pages, `Idempotency-Key`, `If-Match` and `lock_version`,
  GitHub-Flavored Markdown rendering, problem documents, and an OpenAPI document
  at `/api/openapi.json`.
- **MCP: 30 tools**, resources, prompts and a skill.
- **`GET /api/events`**, a feed of what happened to follow from a cursor, and
  **`next_work` and `report_work`**, for an agent to take its work without a
  connector. `CAIRN_PULL_WAITS` says how many may wait at once.
- **`bin/cairn` from anywhere:** `login`, `projects`, `board`, `card`, `todo`,
  `note`, `file`, `events`, `work`, `api` and `mcp` work on a Cairn somewhere else.
- **Agents may start projects** when their owner lets them (off by default).
- **`/llms.txt`, `/.well-known/cairn.json` and `/api/SKILL.md`** tell a program how
  to connect and work here.
- **Optional card priority & Mine workload filter.** Added optional priority
  levels across Board, Table, Mine, HTTP API, and MCP, plus Mine due-date
  grouping and teammate workload filtering.
- **Client invites, Vault visibility, inline assignees & hardening.** Improved
  client role invites, Vault client visibility, inline assignee pickers, share
  links, accessibility, time zone and email retry handling, and security/OOM
  fixes.

Upgrading: the database change renames `agent_tokens` to `access_tokens`; tokens
keep working.

## 0.4.1 (2026-12-08)

Basecamp-style shell & project hub refresh, profile avatars, project folders, inline backlinks, and UI/UX polish.

- **Top/bottom dock shell, 1-click theme switcher & local timestamps.** Removed
  the duplicate search box so the top bar holds one centered
  `Go, jump, or search… ⌘K` trigger, moved cross-project navigation (`Projects`,
  `Next`, `Mine`, `Calendar`, `Mentions`, `Activity`, `My notes`), the upward
  account menu, and `?` shortcuts into a persistent bottom dock (desktop +
  mobile), added a visible 1-click theme cycle button in the top bar, fixed
  `data-theme` parity across all dark-mode CSS blocks (`collaboration.css`,
  `actiontext.css`, `navigation_tools.css`), and localized timestamps with
  human-friendly relative dates (`5m ago`, `Today 1:12am`, `Dec 8`).
- **Basecamp-style Project Hub gallery & clean excerpts.** Replaced the 10-link
  project tab strip with a visual Tool Card Gallery (`Boards` with 1-click
  shortcut when a project has a single board, `To-dos`, unified `Docs & Files`
  combining notes/folders/files/links, `Message Board`, `Calendar`, `Check-ins`,
  and `Hill chart` with a mini SVG preview), replaced inner-page tabs with a
  calm breadcrumb + `Tools ▾` menu, and fixed missing whitespace between block
  HTML elements in plain-text excerpts.
- **Profile avatars, profile details & Project Folders.** Added safe local
  avatar uploads (`PNG`, `JPEG`, `WebP`, `GIF` up to 5 MB, SVG rejected) served
  through `/members/:id/avatar` with 1-click removal back to initials, optional
  `title`, `location`, and `status` fields plus the theme switcher on Profile,
  and Project Folders (`+ New folder`, folder cards, move projects in/out) on
  the Projects home page.
- **Inline `[[Backlinks]]`, quiet cards & Kanban polish.** Rendered `[[Title]]`
  references inline as clickable access-checked links everywhere, tucked the
  empty "Start vote" form into the `...` menu until a vote is active, styled
  the `+` reaction trigger as a crisp pill, surfaced GitHub PR badges on board
  card tiles and drawer headers, and added colored top accent stripes, sleek
  collapsed column rails, and `TODAY` / `YESTERDAY` / `EARLIER` date dividers
  in terminal (`Done`) columns.

## 0.4.0 (2026-12-08)

Beyond Basecamp: Agent Command Center, multiple board views, Hill Charts, backlinks, GitHub & webhook integrations, client access, Basecamp importer, 30-day Trash bin, and Owner Ops dashboard.

- **Agent Command Center.** Live streaming agent progress logs via
  `POST /api/connector/work/:id/progress` broadcast over Turbo Streams,
  connector online/offline presence (`Online · <machine>`), column-driven
  automations (auto-assign agent & auto-open vote on column entry),
  multi-agent step handoffs, 1-click "Re-run with note", copy-ready MCP setup
  snippets on agent profiles, and an enhanced `Next` mission control with a
  live active-agent-runs banner and filter bar.
- **Board views, Hill Charts, backlinks & templates.** `Board | Table | Calendar`
  view switcher on every board, interactive SVG Hill Charts with drag/keyboard
  controls and snapshot ghost trails, automatic bi-directional `[[Backlinks]]`
  with access-checked "Referenced by" lists, clean Markdown export (`.md`) on
  cards/notes/messages/to-dos, per-project tool toggles, and Save/Start from
  Project Templates.
- **GitHub sync, outbound webhooks, client access & share links.** Link GitHub
  PRs/issues to cards with HMAC-verified `POST /webhooks/github/:project_id`
  sync (live PR/CI badges + automatic move to Done on merge), per-project
  HMAC-signed outbound webhooks with SSRF protection for composable apps,
  first-class `client` membership role with strict `visible_to_clients`
  isolation in `Access`, and revocable/expiring SHA-256 public share links
  (`/s/:token`).
- **Basecamp importer, 30-day Trash bin, Owner Ops & keyboard chords.** Soft-delete
  30-day Trash bin (`/projects/:id/trash`) with restore, permanent delete, and
  nightly `PurgeTrashJob`, Basecamp JSON importer via CLI
  (`bin/cairn import basecamp`) and `/admin/import`, owner-only Ops & Backup
  dashboard (`/admin`) with live DB/storage/queue/connector health, FTS5
  rebuild, and 1-click `.tar.gz` backup download, plus `?` shortcuts modal and
  `g <key>` global navigation chords.

## 0.3.0 (2026-12-08)

Full Basecamp tool parity: Docs & Files Vault, Schedule/Calendar, Automatic Check-ins, and task/board workflow upgrades.

- **Docs & Files Vault.** Nested project folders (up to 8 levels with circular
  parent protection), direct multi-file uploads served through Cairn's
  access-checked `/files` pipeline, external links (`http`/`https` only),
  Grid preview and List views with manual drag ordering, filtering and sorting,
  comments/reactions/bookmarks/search on files and links, and automatic
  revision history with line diffs and 1-click restore on published notes.
- **Schedule / Calendar.** Project and cross-project 6-week rolling calendar
  grid and Agenda views, recurring and multi-day events with attendees,
  automatic projection of Card, To-do, and Step due dates onto the calendar,
  and revocable SHA-256 tokenized RFC 5545 `.ics` calendar subscription feeds.
- **Automatic Check-ins.** Scheduled recurring async questions per project
  (daily, weekdays, weekly, biweekly, monthly) powered by Solid Queue with
  idempotent notification delivery, chronological answer digests with Lexxy
  rich text, reactions and comments, plus HTTP API and MCP tools
  (`list_check_ins`, `answer_check_in`) so coding agents can answer check-ins
  alongside human members.
- **Task & board workflow upgrades.** Named to-do list groups with drag-and-drop,
  recurring to-dos and cards that automatically spawn the next occurrence on
  completion, on-hold/blocked status with reasons across cards, to-dos and
  `Next`, cross-project Move & Duplicate with dual-project access checks, and
  transactional multi-select Bulk Actions on boards and to-do lists.

## 0.2.0 (2026-12-08)

UI/UX redesign, Lexxy rich-text editor, global navigation tools, and team collaboration upgrades.

- **UI/UX polish & themes.** Refined dark-mode surface hierarchy with a
  `System | Light | Dark` theme switcher, scroll-separated header, enriched
  Projects index (`Grid | List` toggle, live filter, counts and avatars),
  folded completed to-dos and calm inline `+ Add a to-do` rows, equal-height
  scrolling board columns with collapsible lanes, richer card tiles with mini
  progress bars and quick-peek slide-over drawer, inline due-date editing,
  drag handles replacing arrow buttons on card steps and notes, and a fix for
  open menus closing during live Turbo morph refreshes (#33).
- **Lexxy rich-text editor.** Replaced Trix with Lexxy across cards, to-dos,
  messages, notes and comments: syntax-highlighted code blocks, tables,
  highlights, and Markdown shortcuts/paste while preserving `@mentions`,
  direct file uploads, size limits, and strict HTML sanitization.
- **Command palette, bookmarks, inbox & scratchpad.** Global `Cmd+K` / `/`
  command palette (`GET /jump`), universal Bookmarks (`My Bookmarks`), unified
  in-app Notifications inbox with live unread counts and `Mark all read`,
  private Personal Notes (`My notes`) with 1-click promotion to a project
  card or note, and a mobile PWA bottom navigation bar.
- **Collaboration & card-table tools.** Partnership voting/approvals on cards
  and messages with quorum tracking, lightweight emoji reactions (boosts) on
  messages, notes, cards and comments, project-scoped card labels (also
  exposed in the Agent API), message categories with a "Notify specific
  people" picker, and per-item subscribe/mute controls wired into `Notifier`.

## 0.1.0 (2026-12-05)

The first version: every feature marked v1 in `docs/PLAN.md` section 3.

- **Accounts.** The first visit creates the owner; people join by invite
  link.
- **Projects.** Create, rename and archive a project and choose who is on
  it. Its home shows its boards, to-do lists and messages.
- **Boards and cards.** Columns of cards you drag between columns and
  reorder, live for everyone looking. A card has a formatted description,
  assignees, a due date and steps.
- **To-do lists.** To-dos with assignees, due dates, notes and completion.
- **Messages and notes.** A message board and longer notes, with drafts.
- **Comments, mentions and attachments** on cards, to-dos, messages and
  notes. Files are stored on local disk.
- **Your work.** Your assignments across every project, an activity feed
  per project, and a "what is next" view across projects.
- **Agents as members.** Each person adds and revokes their own agents. An
  agent reads, comments, creates and moves cards and ticks to-dos through
  the HTTP API and the MCP endpoint, on a project only while its owner is.
- **Starting agent work.** Assigning a card or to-do to an agent queues
  work for a connector on its owner's machine (the connector is in the
  techat repository).
- **Notifications.** Phone push through the installed web app, and email
  through your own SMTP server.
- **Search** across everything you can see.
- **Running it.** A Docker image and compose file, a Cloudflare Tunnel
  guide, and `bin/cairn backup` and `restore`.
