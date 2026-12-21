# Getting started

Cairn has no open sign-up. The first person to open a new Cairn becomes its
**owner**, and the owner brings everyone else in with an invitation link.

## To set up a new Cairn

1. Open Cairn's address in a browser. On a new install you see **Set up Cairn**.
2. Enter your name, email address and a password (at least 8 characters), then
   **Create the owner**.

On a server without a browser, `bin/cairn user add --name NAME --email EMAIL`
does the same; it asks for the password.

## To invite someone

1. Open the account menu (your picture or initials, bottom left) and choose
   **Members**. Only the owner sees it.
2. Under **Invitations**, choose **Make an invitation link** and send the link
   to the person. You can also pick a project, a role and their email address
   first; see [People and accounts](accounts.md).
3. They open it, enter their name, email address and a password, and **Join**.

A link works once and expires after 7 days.

## To sign in and out

Sign in with your email address and password. **Forgot password?** on the
sign-in page sends a reset link ([People and accounts](accounts.md#to-reset-a-forgotten-password)).
**Sign out** is at the bottom of the account menu.

## Finding your way

![A project's home page in Cairn, with the top bar above and the dock below](../images/guide/project.png)

**The top bar** is the same on every page:

- **Go, jump, or search…** in the middle opens the
  [command palette](palette-and-links.md). <kbd>Ctrl</kbd>+<kbd>K</kbd>
  (<kbd>⌘</kbd>+<kbd>K</kbd> on a Mac) or <kbd>/</kbd> opens it too.
- On the right: the bookmark ribbon for the page you are on, the theme switch
  (System, Dark, Light), and the bell with your unread
  [notifications](notifications.md).

**The dock** at the bottom holds the places that cover all your projects:

| Place | What it shows |
|---|---|
| **Projects** | Every project you are on, pinned ones first |
| **Next** | What is next across your projects: each board's columns with their counts, the cards in progress with their next step, overdue and waiting work |
| **Mine** | Cards, steps and to-dos assigned to you, in every project, grouped by when they are due |
| **Calendar** | Events, milestones and everything with a due date, across your projects |
| **Agents** | Your agents, what each is doing, and your tokens; see [Agents](agents.md) |
| **Activity** | What changed across your projects, newest first |

On a phone the six places share the bottom row. A client sees only
**Projects**.

**The account menu** is your picture at the left end of the dock. It holds
**Profile**, **My notes** (notes only you see), **Bookmarks**, and for the
owner **Members** and **Admin**, then the **Theme** switch and **Sign out**.
The keyboard button at the right end of the dock lists the shortcuts; press
<kbd>?</kbd> for the same list.

**Inside a project** every page starts the same way: a small trail back to
**Projects** and the project, the page's title, its buttons, and the **Tools**
menu at the right, which goes to any of the project's tools.

Next: [start a project](projects.md).
