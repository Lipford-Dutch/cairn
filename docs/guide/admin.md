# Admin

**Admin**, in the account menu, is for the owner of Cairn. It shows how the
install is doing and holds the jobs that touch all of it.

![The Admin page: system and storage, search index, notifications, background jobs, connectors and backups](../images/guide/admin.png)

## What it shows

- **System and storage**: Cairn's version, Ruby and Rails, the size of the
  database and of the stored files.
- **Search index**: how many rows are indexed, and **Rebuild search index**
  if search ever falls out of step.
- **Notifications and push**: whether email (SMTP) is set up and whether push
  keys exist. See [Notifications](../notifications.md).
- **Background jobs** and **Connectors**: whether the job queue runs, and when
  a connector last checked in.
- **Public links**: every public link in Cairn, with **Revoke**
  ([Public links](clients.md#public-links)).
- After a backup is restored, a list of the connected apps and webhooks the
  restore paused, with **Resume all**. Resume them only on the live install,
  not on a copy.

## Backups

Cairn backs itself up every night into `backups/` in its data folder, keeping
the last 14. **Backups** on Admin shows when the last one ran and its size.
**Download backup** makes a fresh backup and downloads it as one `.tar.gz`
file. A backup holds the databases, every stored file and the push keys; keep
it as private as the server itself.

Copy backups off the machine now and then: a backup on the same disk does not
survive the disk. Restoring one is done on the server with `bin/cairn
restore`; [Deploying](../DEPLOY.md#8-backups) has the steps.

## Import from Basecamp

**Import from Basecamp** takes a project's JSON export (up to 10 MB) and, with
**Import project**, makes a new Cairn project from it: its boards and cards with their steps, to-do
lists, messages, documents (as docs), comments and calendar events. The page
shows the JSON it expects. On the server, `bin/cairn import basecamp FILE
--owner EMAIL` does the same, with the project owned by that person.

## Connected apps

**Connected apps** pairs Cairn with another app you run, such as a CRM or a
team chat, so each can show the other's records. It is off until you pair
something. [Connected apps](../LINK.md) explains pairing, what each
permission allows, and how to disconnect.
