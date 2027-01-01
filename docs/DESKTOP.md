# Desktop App: Local Workspace & Remote Server Mode

The Cairn desktop app (macOS on Apple silicon, Windows x64, and Linux x86_64,
built with Tauri v2) runs offline-first by default with a bundled local Rails +
SQLite server, and also supports connecting to any self-hosted remote Cairn
server (for example, `https://cairn.example.com`).

| Computer | Oldest system | File |
| --- | --- | --- |
| Mac with Apple silicon (M1 or later) | macOS 15 (tried on 15.8.3) | `.dmg` |
| Linux, 64-bit (x86_64) | Ubuntu 24.04, or another system with glibc 2.39 | `.deb` or `.AppImage` |
| Windows, 64-bit (x64) | not named yet; each release is started on Windows Server 2022 | `.exe` |

There is no app for Intel Macs, and none yet that updates itself. On an older
system, open a Cairn server in the browser instead.

If the Linux app says that the list of time zones is missing, install the package
`tzdata` and press **Retry**.

The `.deb` brings in every package it needs. The AppImage carries GTK and WebKit
and takes the rest from the system, where a normal desktop has it. On a minimal
Ubuntu, install `libgtk-3-0t64`, `libgl1`, `libegl1`, `libgles2` and `tzdata`
first.

Download the installer for your computer from the
[latest release](https://github.com/Lipford-Dutch/cairn/releases/latest).
Choose the `.dmg` for Mac, the `.exe` for Windows or the `.AppImage` or
`.deb` for Linux. Open Cairn and [create the owner](guide/getting-started.md#to-set-up-a-new-cairn).
Switching to a remote server leaves your local projects on this computer.

## Modes

### Local Workspace (default)

On first launch, Cairn starts in **Local Workspace** mode with zero setup:

- Launches the bundled portable Ruby 3.4 and Cairn Rails server on a stable
  loopback port (`127.0.0.1`), saved in `local-port` inside the app data folder
  and reused on every launch while it is free (if another program takes that
  port, Cairn picks a new one and says so while it starts).
- Stores its SQLite database, uploaded files, nightly backups, `local-port`,
  and `secret_key_base` in the platform app data directory.
- Watches the local server while it runs; if it stops unexpectedly, Cairn shows
  a **The local server stopped.** screen with a **Restart** button and the path
  to `desktop.log`.
- Trims `desktop.log` to the last 5 MB on startup, runs Rails at log level
  `warn`, and asks the local server to stop cleanly (`SIGTERM`, waiting up to
  10 seconds before killing) when you quit the app or switch to a remote server.
  Ending the app with a signal (`SIGTERM`, `SIGINT`, `SIGHUP`) quits the same way.
- Stops a local server left behind by an app that crashed or was killed, before
  it starts another on the same data.
- Runs once: opening Cairn again brings the open window to the front.

### Remote Server profiles

You can add one or more **Remote Server** profiles to connect the native desktop
app to a team or personal self-hosted Cairn instance:

1. Open the switcher from the menu bar: **Workspace → Switch Server / Workspace…**
   (or press `Cmd+Shift+S` on macOS / `Ctrl+Shift+S` on Windows and Linux).
2. Click **+ Add Remote Server**.
3. Enter a friendly name (for example, `Example Team — cairn.example.com`) and the
   server's origin URL (for example, `https://cairn.example.com`).
4. Click **Save & Connect**.

When a remote profile is active:

- Cairn stops the bundled local Rails server if it is running so no unnecessary
  background process is left behind.
- Your active profile and saved remote profiles persist across restarts in
  `server-profiles.json` inside the platform Tauri app config directory.
- If a remote server is offline or unreachable when connecting, Cairn shows a
  recovery screen with **Retry**, **Switch Server…**, and **Use Local Workspace**
  instead of a dead browser error page.

A saved server is refused when the app no longer accepts its address, for
example one not written out in full (`https://127.1`). Cairn never opens it, but
keeps it in the list with a note, so you can see which server it was and its
name and address are not lost. Click **Edit** to correct the address, or
**Remove** to forget it. If it was the server in use, Cairn opens on the list
and starts nothing until you choose a server, even after you correct or remove
the refused one.

You can switch back to **Local Workspace** at any time from the switcher; Cairn
starts the local server again and navigates straight to your local workspace.

## Where local data lives

Local Workspace keeps all of its data in the platform app data directory for
`com.lipforddutch.cairn`:

| Platform | App data directory |
| --- | --- |
| macOS (Apple silicon) | `~/Library/Application Support/com.lipforddutch.cairn/` |
| Linux | `~/.local/share/com.lipforddutch.cairn/` |
| Windows | `%APPDATA%\com.lipforddutch.cairn\` |

Inside that directory:

- `data/` holds the SQLite databases (`production.sqlite3`, etc.), uploaded
  attachments (`files/`), push keys (`vapid.json`), and nightly backups
  (`data/backups/`).
- `local-port` stores the loopback port Local Workspace reuses across launches.
- `secret_key_base` holds the local encryption and session secret (keep this
  private).
- `logs/desktop.log` holds the local server log (trimmed to the last 5 MB at
  each start).

Remote server profiles are stored separately in `server-profiles.json` inside
the platform app config directory.

## Backups

Local Workspace runs the same built-in nightly backup job as Docker:

- Once a day, Cairn writes a `.tar.gz` archive (SQLite snapshot, stored files,
  and push keys) into `data/backups/` and keeps the last 14 backups. When the
  app was closed that night, it writes one within 15 minutes of being opened.
- Open **Admin** inside Cairn to see when the last nightly backup ran and its
  size, or click **Download backup** to save a fresh `.tar.gz` archive
  immediately.
- To protect against losing the machine, copy `data/backups/` (or include it in
  Time Machine, Backblaze, or another off-machine backup).

## Upgrading

On a Mac, if **Move to trash** or **Archive** does nothing, check which
workspace you have open. For **Local Workspace**, install Cairn 0.7.1 or
later using the steps below. For a remote server, ask the person who runs
it to update the server to 0.7.1 or later. You can keep your current Mac
app for that server.

The desktop app does not have an auto-updater yet. To upgrade to a newer
release:

1. Take a fresh backup first (**Admin → Download backup**, or copy the latest
   file from `data/backups/`). On first launch after an upgrade, Cairn runs
   `bin/rails db:prepare`, which migrates your local SQLite database in place.
2. Quit Cairn completely. An old version still running is not noticed if you
   restore a backup with the new one.
3. Download the new installer from GitHub Releases and replace the app
   (macOS Apple silicon `.dmg`, Windows x64 `.exe`, or Linux x86_64 `.AppImage`
   / `.deb`).
4. Launch Cairn. Your Local Workspace data and remote server profiles stay in
   place.

## Resetting the local owner password

Local Workspace does not send email, so the sign-in page has no password reset
link. If you forget your Local Workspace password:

1. From the menu bar, choose **Workspace → Reset local owner password…**.
2. Enter your local account's email address and a new password, then click
   **Reset password**.

Cairn runs `bin/cairn user passwd` with the bundled Ruby and signs out existing
sessions for that account.

## Security model

- **Origin-only URL validation:** Remote profiles must be `https://` origins
  without embedded credentials, paths, query strings, or fragments (for example,
  `https://cairn.example.org` or `https://cairn.example.org:8443`). Plain
  `http://` is permitted only for `http://localhost` and `http://127.0.0.1`
  during local development. Non-HTTP schemes (`javascript:`, `file:`, `data:`,
  `ftp:`) are rejected.
- **Strict webview navigation:** The main webview only navigates within the
  active profile's exact origin (plus Cairn's built-in launcher/switcher UI).
  Any external `http(s)` link opens in your default system browser; non-HTTP
  schemes and URLs containing credentials are blocked.
- **No password storage:** The desktop app never stores raw passwords or tokens.
  Sign in normally on each remote server's login page; the webview keeps
  standard per-origin session cookies.
- **Scoped desktop IPC:** Tauri commands (`connect_profile`,
  `add_remote_profile`, etc.) are available only to the bundled local switcher
  UI via `capabilities/default.json` and are never exposed to remote web pages.
