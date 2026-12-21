# Search

Search finds words in cards, steps, to-dos, messages, docs, comments, calendar
events, check-in answers, and the files and links in Docs & Files, in every
project you are on. It finds only what you can open yourself: other people's
drafts and other projects stay out, and on a project where you are a client,
only what the team shows to clients.

![Results for "roof": a doc, a card and a to-do, with the word marked](../images/guide/search.png)

## To search

1. Press <kbd>/</kbd>, or <kbd>Ctrl</kbd>+<kbd>K</kbd> (<kbd>⌘</kbd>+<kbd>K</kbd>
   on a Mac), to open the command palette, type what you are looking for, and
   choose **Search everything for …** to see every result on the search page.
2. To narrow the results, pick a **Kind** (cards, steps, to-dos, messages, docs,
   comments, events, check-in answers, files or links), **Open** or **Done**, or a
   **Project**, and **Search** again.

Every word you type must match, and each matches the start of a word ("depl"
finds "deploy"). Cards, docs and messages come first, then to-dos, events,
check-in answers, files and links, then steps and comments; the best matches
lead within each. The words you looked for are marked.

**Open** leaves out finished work: completed to-dos and steps, and cards that
are archived or in their board's last or Done column. **Done** shows only
those. Messages, docs and the rest are never done, so they show under Open.

The page shows 50 results at a time; **More results** shows the next 50.
Results from an archived project say **Archived project**.

Whoever runs Cairn can rebuild the index with `bin/cairn search rebuild` if it
ever falls out of step.
