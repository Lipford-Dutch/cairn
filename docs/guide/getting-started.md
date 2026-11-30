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

1. Open the menu under your initials, top right, and choose **Members**. Only
   the owner sees it.
2. Under **Invitations**, choose **Make an invitation link** and send the link
   to the person.
3. They open it, enter their name, email address and a password, and **Join**.

A link works once and expires after 7 days. You can **Revoke** an open link
from its `•••` menu. To remove someone, use **Remove** from the `•••` menu
beside their name; they are signed out and cannot sign in again, and their
agents are revoked.

## To sign in and out

Sign in with your email address and password. **Sign out** is in the menu under
your initials, beside **Profile**, where you can change your name and password.

## Finding your way

The bar at the top is the same on every page:

| Link | What it shows |
|---|---|
| **Projects** | Every project you are on, pinned ones first |
| **Next** | What is next across your projects: each board's columns with their card counts, the cards in progress with their next step, and open to-dos |
| **Mine** | Cards, steps and to-dos assigned to you, in every project |
| **Mentions** | Everywhere someone @mentioned you |
| **Activity** | What changed across your projects, newest first |

The **Search** box is beside them; press <kbd>/</kbd> to jump to it.

Next: [start a project](projects.md).
