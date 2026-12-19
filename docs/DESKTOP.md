# Desktop App: Local Workspace & Remote Server Mode

The Cairn desktop app (macOS, Windows, and Linux, built with Tauri v2) runs
offline-first by default with a bundled local Rails + SQLite server, and also
supports connecting to any self-hosted remote Cairn server (for example,
`https://cairn.kodade.com`).

## Modes

### Local Workspace (default)

On first launch, Cairn starts in **Local Workspace** mode with zero setup:

- Launches the bundled portable Ruby 3.4 and Cairn Rails server on a free
  loopback port (`127.0.0.1`).
- Stores its SQLite database, uploaded files, and `secret_key_base` in the
  platform app data directory.
- Stops the local server cleanly when you quit the app or switch to a remote
  server.

### Remote Server profiles

You can add one or more **Remote Server** profiles to connect the native desktop
app to a team or personal self-hosted Cairn instance:

1. Open the switcher from the menu bar: **Workspace → Switch Server / Workspace…**
   (or press `Cmd+Shift+S` on macOS / `Ctrl+Shift+S` on Windows and Linux).
2. Click **+ Add Remote Server**.
3. Enter a friendly name (for example, `Kodade Team — cairn.kodade.com`) and the
   server's origin URL (for example, `https://cairn.kodade.com`).
4. Click **Save & Connect**.

When a remote profile is active:

- Cairn stops the bundled local Rails server if it is running so no unnecessary
  background process is left behind.
- Your active profile and saved remote profiles persist across restarts in
  `server-profiles.json` inside the platform Tauri app config directory.
- If a remote server is offline or unreachable when connecting, Cairn shows a
  recovery screen with **Retry**, **Switch Server…**, and **Use Local Workspace**
  instead of a dead browser error page.

You can switch back to **Local Workspace** at any time from the switcher; Cairn
starts the local server again and navigates straight to your local workspace.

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

## Pattern for other Lipford-Dutch desktop apps

Cairn's implementation in `desktop/` is designed as a minimal, self-contained
pattern that can be replicated cleanly across other Lipford-Dutch Tauri v2 apps:

| File | Responsibility |
| --- | --- |
| `desktop/src-tauri/src/profiles.rs` | Pure-Rust `ProfileStore` (persisted as `server-profiles.json` with `0600` permissions on Unix), `validate_and_normalize_origin`, `evaluate_navigation`, and `plan_switch` state machine with unit tests. |
| `desktop/src-tauri/src/main.rs` | Native menu (`Switch Server / Workspace…` on `CmdOrCtrl+Shift+S`, `Reload` on `CmdOrCtrl+R`), programmatic `WebviewWindowBuilder::from_config` with `.on_navigation(...)`, generation-guarded lifecycle transitions (stopping the bundled local server when remote), remote TCP/HTTP reachability probe, and Tauri IPC commands. |
| `desktop/src-tauri/tauri.conf.json` | Enables `"withGlobalTauri": true` for the zero-bundler UI and sets `"create": false` on the `main` window so `setup()` attaches the navigation guard before first load. |
| `desktop/ui/index.html` | Zero-dependency launcher, offline/error recovery screen, and profile switcher UI (add, edit, remove, connect, and return to active workspace). |

Keep `desktop/src-tauri/capabilities/default.json` scoped to local bundled
assets only (no `"remote"` capability entries) so remote origins remain isolated
from desktop commands.
