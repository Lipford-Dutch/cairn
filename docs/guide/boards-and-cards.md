# Boards and cards

A board is a set of columns, and a card is one piece of work that moves across
them. A card has a title, a formatted description, people assigned to it, a
due date, a priority, labels and **steps**: a checklist inside the card.

![The Launch board: cards in To do, Doing and Done, one marked Blocked and one assigned to the agent Claude](../images/guide/board.png)

## To make a board

On the project's **Boards** page, choose **New board**, name it and **Create
board**. It starts with three columns: To do, Doing and Done. To add a column,
choose **+ Add column** at the right, type its name and **Add column**. The
`•••` menu in each column's header renames it, sets its
[automation](../STARTING-AGENT-WORK.md#the-agent-command-center), moves it left
or right, or removes it (its cards move to the column you choose). The `«`
button folds a column to a narrow strip.

## To add and move cards

- Choose **+ Add card** at the bottom of a column, type a title and
  **Add card**.
- Drag a card to another column or place. With the keyboard, focus a card's
  move handle and use the arrow keys. On the card itself, pick a column under
  **Column**; the card goes to the bottom of it.

Everyone looking at the board sees changes as they happen, without losing
what they had open or typed.

## Board, Table and Calendar

The switch at the top shows the same cards as columns (**Board**), as rows you
can sort (**Table**), or on their due dates (**Calendar**).

Click a card to open it in **quick peek**, a panel at the side, without
leaving the board. Press <kbd>j</kbd> or <kbd>↓</kbd> for the next card in its
column, <kbd>k</kbd> or <kbd>↑</kbd> for the one before, and <kbd>Esc</kbd> to
close it. The address changes as you go, so you can send someone the link.
When someone else changes the card while you have it open, it updates in
place, and what you are typing stays.

## To filter a board

The bar above the columns narrows the board to the cards you want: words from
a card's title, labels or people, an assignee, a label, a milestone, **On hold** or
**Overdue**. **Clear** shows every card again.

The filter is kept in the page's address, for example
`/projects/1/boards/1?assignee=2&overdue=1`, so a filtered board can be
bookmarked or sent as a link, and it stays put when someone else changes the
board.

## To fill in a card

Open the card. The details beside it (above the comments on a phone or in
quick peek) change as you pick:

- **Column**, **Due**, **Priority** (urgent, high, normal or low),
  **Milestone** and **Assigned to**.
- **Repeats**, to start the next card in the first column when this one is
  finished, and **On hold**, with an optional reason.
- **Labels**, from the project's list (**Manage labels** edits it).
- **Blocked by**: see below.
- [GitHub](integrations.md#to-follow-a-pull-request-or-issue), to link a pull request or issue, and **Sharing**, to show the
  card to clients or make a [public link](clients.md#public-links).

**Edit** at the top changes the title and description; **Save**.

![A card with its column, due date, priority, milestone, assignees and steps](../images/guide/card.png)

## To use steps

Under **Steps**, choose **+ Add a step**, type it, optionally pick who it is
**Assigned to** and when it is **Due**, and **Add step**. Tick a step when it
is done; the board shows "2 of 4" on the card. Drag a step to reorder it. The
pencil beside a step opens a form to change it (**Save step**) or remove it
(**Remove step**).

## Blocked by

A card can wait on other cards in the same project. Under **Blocked by**,
choose **+ Blocked by**, type part of the other card's title and pick it. The
card then lists what it is blocked by, the other card lists what it is
**Blocking**, and while any card it waits on is unfinished the card shows a
quiet **Blocked** mark on the board and in Table view. The mark goes when the
other card is finished, archived or trashed. The **×** beside a blocker
removes it.

A card cannot block itself, and blockers cannot go round in a circle. Moving
a card to another project removes its blocked-by and blocking links, and
Cairn says so. Adding and removing a blocker shows in the project's Activity.
Clients see a card under **Blocked by** or **Blocking** only when that card is
shown to them too.

## To change many cards at once

**Select** at the top of the board puts a box on each card. Tick the cards,
then **Move**, **Assign** or **Set due date** in the bar at the bottom. **More**
has the rest: unassign, clear the due date, priority, label, milestone,
**Archive** and **Move to trash**.

## Board settings

**Board settings** at the top of the board renames it and sets its
**Finishing column**: cards there count as finished in Mine, What is next, the
project's home page, repeating cards and merged pull requests. Left on its
own, the finishing column is the first one named Done, Complete, Completed or
Finished, or else the last column.

**Archive board**, at the bottom of the same page, takes the board off the
project's home page, the hill chart, What is next and the lists you move cards
to, and makes it read-only. Archived boards are listed under **Archived
boards** on the Boards page, where **Restore** brings one back.

## To archive a card

Choose **Archive** from the card's `•••` menu. It leaves the board until
restored; the board lists **Archived cards** at the bottom, and **Restore**
puts one back. **Move to trash**, in the same menu, puts it in the project's
trash for 30 days.

Assigning a card to an agent can start the agent working: see
[Agents](agents.md).
