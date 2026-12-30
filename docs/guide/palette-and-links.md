# Command palette and links

Two shortcuts save clicks when you work across several projects: the command
palette to jump or create items from anywhere, and `[[` in the editor to link
items in the same project.

## The command palette

![The command palette open over a project, offering New card, New to-do, New doc, New message and the places](../images/guide/palette.png)

Press <kbd>Ctrl</kbd>+<kbd>K</kbd> (<kbd>⌘</kbd>+<kbd>K</kbd> on a Mac), press
<kbd>/</kbd> when you are not typing in a field, or click **Go, jump, or
search…** in the top bar. <kbd>Ctrl</kbd>+<kbd>K</kbd> also opens the palette while
you type in a plain text field. In a rich text editor, <kbd>Ctrl</kbd>+<kbd>K</kbd>
(<kbd>⌘</kbd>+<kbd>K</kbd> on a Mac) makes a link instead.

- **Jump to a place or item.** Type part of a project, board, to-do list, card,
  to-do, doc or message name. Use the arrow keys and <kbd>Enter</kbd> to open
  it. Built-in places are **Start a project**, **What is next**, **My
  assignments**, **Calendar**, **My bookmarks**, **My notes**, **Agents** and
  **Notifications**.
- **Search everything.** Press <kbd>Ctrl</kbd>+<kbd>Enter</kbd>
  (<kbd>⌘</kbd>+<kbd>Enter</kbd> on a Mac), or pick **Search everything for …**
  at the bottom of the list, to open the full search page.
- **Create from anywhere.** Choose **New card**, **New to-do**, **New doc** or
  **New message**. Cairn asks for the project first, putting the project you
  are already in at the top. **New doc** opens the new-doc form in that
  project's Docs & Files; **New message** opens the new-message form. **New
  card** and **New to-do** ask for the board or to-do list and let you type the
  title right in the palette. Press <kbd>Backspace</kbd> on an empty search box
  (or click **Back**) to go back a step.

The palette only offers projects and items you can see, and only offers
creation in projects you can change.

## Linking items with `[[`

In any formatted text box (card descriptions, to-do notes, docs, messages and
comments), type `[[` followed by part of a title to open a list of cards, docs,
messages and to-dos in the same project. Pick one with the arrow keys and
<kbd>Enter</kbd> or <kbd>Tab</kbd>, or click it, to insert `[[Title]]`.

When you save, Cairn turns `[[Title]]` into a link to that item and records a
backlink under **Referenced by** on the target item.

- Drafts appear only to their author.
- Items in the trash never appear.
- On a project where you are a client, the list shows only items shared with
  clients.
- If a reader cannot see the linked item, `[[Title]]` stays plain text rather
  than a broken link.

Bare web addresses (`https://…`) in descriptions, docs, messages and comments
also become clickable links when rendered.
