#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod profiles;
#[cfg(feature = "window-check")]
mod window_check;

use profiles::{
    evaluate_navigation, may_open_in_browser, plan_switch, NavigationDecision, ProfileStore,
    RemoteProfileRecord, RuntimeSnapshot, ServerMode, ServerProfile, SwitchPlan,
};
use rand::RngCore;
use serde::Serialize;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, ToSocketAddrs};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::{AppHandle, Manager, RunEvent, State, WebviewWindowBuilder};
use url::Url;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

const MENU_SWITCH_SERVER: &str = "switch_server";
const MENU_RELOAD_VIEW: &str = "reload_view";
const MENU_RESET_OWNER_PASSWORD: &str = "reset_local_owner_password";
const MAX_LOG_BYTES: u64 = 5 * 1024 * 1024;
const LOCAL_PORT_FILE: &str = "local-port";
const NO_TIME_ZONES: &str = "Cairn needs this computer's list of time zones, which is missing. Install the package tzdata, then press Retry.";
const GRACEFUL_STOP_TIMEOUT: Duration = Duration::from_secs(10);
const WATCHER_POLL_INTERVAL: Duration = Duration::from_secs(2);

struct RuntimeState {
    store: ProfileStore,
    local_port: Option<u16>,
    allowed_origin: Option<String>,
    active_origin: Option<String>,
    generation: u64,
    status_message: String,
    last_error: Option<String>,
    local_stopped: bool,
    log_path: Option<String>,
    bundled_ui_base: String,
}

#[derive(Clone)]
struct AppState {
    runtime: Arc<Mutex<RuntimeState>>,
    child_slot: Arc<Mutex<Option<Child>>>,
    // Held while a local server is being started, so that switching back and
    // forth quickly never has two starts choosing a port and a database at once.
    local_start: Arc<Mutex<()>>,
    config_path: PathBuf,
    resource_dir: PathBuf,
    app_data_dir: PathBuf,
}

#[derive(Debug, Clone, Serialize)]
struct DesktopStateSnapshot {
    profiles: Vec<ServerProfile>,
    /// Saved servers whose address is no longer accepted.
    rejected_profiles: Vec<RemoteProfileRecord>,
    /// The person has still to choose a server: show the list, open nothing.
    choice_pending: bool,
    active_profile_id: String,
    active_profile: ServerProfile,
    active_origin: Option<String>,
    local_running: bool,
    status_message: String,
    last_error: Option<String>,
    local_stopped: bool,
    log_path: Option<String>,
}

impl AppState {
    fn snapshot(&self) -> DesktopStateSnapshot {
        let rt = self.runtime.lock().expect("runtime mutex poisoned");
        let active_profile = rt.store.active_profile();
        DesktopStateSnapshot {
            profiles: rt.store.all_profiles(),
            rejected_profiles: rt.store.rejected_profiles.clone(),
            choice_pending: rt.store.choice_pending,
            active_profile_id: active_profile.id.clone(),
            active_profile,
            active_origin: rt.active_origin.clone(),
            local_running: rt.local_port.is_some(),
            status_message: rt.status_message.clone(),
            last_error: rt.last_error.clone(),
            local_stopped: rt.local_stopped,
            log_path: rt.log_path.clone(),
        }
    }

    fn is_current_generation(&self, gen: u64) -> bool {
        self.runtime
            .lock()
            .map(|rt| rt.generation == gen)
            .unwrap_or(false)
    }

    fn bundled_ui_url(&self, query: Option<&str>) -> Url {
        let base = self
            .runtime
            .lock()
            .map(|rt| rt.bundled_ui_base.clone())
            .unwrap_or_else(|_| default_bundled_ui_base().to_string());
        let trimmed = base.trim_end_matches('/');
        let full = match query {
            Some(q) if !q.is_empty() => format!("{trimmed}/index.html?{q}"),
            _ => format!("{trimmed}/index.html"),
        };
        Url::parse(&full).expect("valid bundled UI URL")
    }
}

fn default_bundled_ui_base() -> &'static str {
    if cfg!(target_os = "windows") {
        "http://tauri.localhost"
    } else {
        "tauri://localhost"
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct PortChoice {
    port: u16,
    changed_from: Option<u16>,
}

fn pick_free_port() -> Result<u16, String> {
    let listener = TcpListener::bind("127.0.0.1:0").map_err(|e| format!("bind failed: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("local_addr failed: {e}"))?
        .port();
    Ok(port)
}

fn choose_local_port(app_data_dir: &Path) -> Result<PortChoice, String> {
    let port_path = app_data_dir.join(LOCAL_PORT_FILE);
    let saved = fs::read_to_string(&port_path)
        .ok()
        .and_then(|s| s.trim().parse::<u16>().ok())
        .filter(|&p| p > 0);

    if let Some(saved_port) = saved {
        if TcpListener::bind(("127.0.0.1", saved_port)).is_ok() {
            return Ok(PortChoice {
                port: saved_port,
                changed_from: None,
            });
        }
    }

    let port = pick_free_port()?;
    let _ = fs::create_dir_all(app_data_dir);
    fs::write(&port_path, format!("{port}\n"))
        .map_err(|e| format!("failed saving local port: {e}"))?;
    Ok(PortChoice {
        port,
        changed_from: saved,
    })
}

fn trim_log_file(path: &Path, max_bytes: u64) -> std::io::Result<()> {
    let Ok(meta) = fs::metadata(path) else {
        return Ok(());
    };
    let len = meta.len();
    if len <= max_bytes {
        return Ok(());
    }
    use std::io::{Seek, SeekFrom};
    let mut file = fs::File::open(path)?;
    file.seek(SeekFrom::Start(len - max_bytes))?;
    let mut tail = Vec::with_capacity(max_bytes as usize);
    file.read_to_end(&mut tail)?;
    let tmp = path.with_extension("log.tmp");
    fs::write(&tmp, &tail)?;
    fs::rename(&tmp, path)?;
    Ok(())
}

fn load_or_create_secret(app_data_dir: &Path) -> Result<String, String> {
    let secret_path = app_data_dir.join("secret_key_base");
    if let Ok(existing) = fs::read_to_string(&secret_path) {
        let trimmed = existing.trim();
        if trimmed.len() >= 64 {
            return Ok(trimmed.to_string());
        }
    }
    let mut bytes = [0u8; 64];
    rand::thread_rng().fill_bytes(&mut bytes);
    let mut hex = String::with_capacity(128);
    for b in bytes {
        use std::fmt::Write as _;
        let _ = write!(&mut hex, "{b:02x}");
    }
    fs::write(&secret_path, &hex).map_err(|e| format!("failed writing secret_key_base: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&secret_path, fs::Permissions::from_mode(0o600));
    }
    Ok(hex)
}

/// Only this person may look in the folder that holds the database and the log.
fn keep_private(dir: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
    }
    #[cfg(not(unix))]
    let _ = dir;
}

fn resolve_ruby_and_app(resource_dir: &Path) -> Result<(PathBuf, PathBuf), String> {
    let base = resource_dir.join("resources");
    let ruby_bin = if cfg!(target_os = "windows") {
        base.join("ruby").join("bin").join("ruby.exe")
    } else {
        base.join("ruby").join("bin").join("ruby")
    };
    let app_dir = base.join("app");

    if !ruby_bin.exists() {
        return Err(format!(
            "Bundled Ruby runtime not found at {}",
            ruby_bin.display()
        ));
    }
    if !app_dir.join("bin").join("rails").exists() {
        return Err(format!(
            "Bundled Cairn app not found at {}",
            app_dir.display()
        ));
    }
    Ok((ruby_bin, app_dir))
}

/// Whether one of these folders has the time zones, with the two lists that
/// Ruby's tzinfo needs beside them.
fn has_time_zones(folders: &[PathBuf]) -> bool {
    folders.iter().any(|folder| {
        folder.join("iso3166.tab").is_file()
            && ["zone1970.tab", "zone.tab"]
                .iter()
                .any(|list| folder.join(list).is_file())
    })
}

fn configure_rails_cmd(
    cmd: &mut Command,
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
) {
    let ruby_bin_dir = ruby_bin.parent().unwrap_or_else(|| Path::new(""));
    let existing_path = std::env::var_os("PATH").unwrap_or_default();
    let mut path_entries = vec![ruby_bin_dir.to_path_buf()];
    path_entries.extend(std::env::split_paths(&existing_path));
    if let Ok(joined) = std::env::join_paths(path_entries) {
        cmd.env("PATH", joined);
    }

    let bootsnap_dir = tmp_dir.join("bootsnap");
    let _ = fs::create_dir_all(&bootsnap_dir);

    let cairn_url = format!("http://127.0.0.1:{port}");

    cmd.current_dir(app_dir)
        .env("RAILS_ENV", "production")
        // Nothing may be written in the app's own folder (config/puma.rb).
        .env("CAIRN_DESKTOP", "1")
        .env("CAIRN_DATA", data_dir)
        .env("SECRET_KEY_BASE", secret_key_base)
        .env("CAIRN_URL", cairn_url)
        .env("CAIRN_HOSTS", "127.0.0.1,localhost")
        .env("SOLID_QUEUE_IN_PUMA", "1")
        .env("RAILS_SERVE_STATIC_FILES", "true")
        .env("RAILS_LOG_TO_STDOUT", "true")
        // scripts/desktop-start.sh asks for more, to see the window's requests.
        .env(
            "RAILS_LOG_LEVEL",
            std::env::var("RAILS_LOG_LEVEL").unwrap_or_else(|_| "warn".into()),
        )
        .env("PORT", port.to_string())
        .env("BUNDLE_GEMFILE", app_dir.join("Gemfile"))
        .env("BUNDLE_PATH", app_dir.join("vendor").join("bundle"))
        .env("BUNDLE_DEPLOYMENT", "true")
        .env("BUNDLE_WITHOUT", "development:test")
        .env("TMPDIR", tmp_dir)
        .env("TEMP", tmp_dir)
        .env("TMP", tmp_dir)
        .env("BOOTSNAP_CACHE_DIR", bootsnap_dir)
        .env("PIDFILE", tmp_dir.join("server.pid"))
        .env_remove("GEM_HOME")
        .env_remove("GEM_PATH")
        .env_remove("RUBYOPT");

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
}

fn build_server_command(
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
) -> Command {
    let mut cmd = Command::new(ruby_bin);
    cmd.arg("-rbundler/setup")
        .arg("-rpuma/cli")
        .arg("-e")
        .arg("Puma::CLI.new(ARGV).run")
        .arg("--")
        .arg("-C")
        .arg("config/puma.rb")
        .arg("-b")
        .arg(format!("tcp://127.0.0.1:{port}"))
        .arg("-e")
        .arg("production")
        .arg("--pidfile")
        .arg(tmp_dir.join("server.pid"));
    configure_rails_cmd(
        &mut cmd, ruby_bin, app_dir, data_dir, tmp_dir, secret_key_base, port,
    );
    // The server stops when this pipe closes, which the system sees to however
    // the app ends (lib/puma/plugin/stop_with_app.rb). The app's end of it is
    // open for as long as it keeps the Child.
    cmd.env("CAIRN_STOP_WITH_APP", "1").stdin(Stdio::piped());
    cmd
}

fn check_health(port: u16) -> bool {
    let addr = format!("127.0.0.1:{port}");
    let Ok(mut stream) =
        TcpStream::connect_timeout(&addr.parse().unwrap(), Duration::from_millis(250))
    else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
    let req = format!("GET /up HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
    if stream.write_all(req.as_bytes()).is_err() {
        return false;
    }
    let mut buf = [0u8; 128];
    if let Ok(n) = stream.read(&mut buf) {
        let head = String::from_utf8_lossy(&buf[..n]);
        return head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200");
    }
    false
}

/// Probes whether a remote origin is reachable over the network before navigating
/// the webview to it, so offline/unreachable servers show Cairn's recovery screen
/// instead of a bare browser error page.
fn probe_remote_origin(origin: &str) -> Result<(), String> {
    let parsed = Url::parse(origin).map_err(|e| format!("Invalid server URL: {e}"))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| "Server URL has no hostname.".to_string())?;
    let port = parsed
        .port_or_known_default()
        .ok_or_else(|| "Server URL has no port.".to_string())?;

    // url keeps IPv6 hosts in brackets; the resolver wants them bare.
    let lookup_host = host.trim_start_matches('[').trim_end_matches(']');
    let addrs: Vec<_> = (lookup_host, port)
        .to_socket_addrs()
        .map_err(|e| format!("Could not resolve {host}: {e}"))?
        .collect();

    if addrs.is_empty() {
        return Err(format!("No network address found for {host}."));
    }

    let mut last_err = None;
    let mut connected_stream = None;
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, Duration::from_secs(5)) {
            Ok(stream) => {
                connected_stream = Some(stream);
                break;
            }
            Err(e) => {
                last_err = Some(e);
            }
        }
    }

    let Some(mut stream) = connected_stream else {
        let detail = last_err
            .map(|e| e.to_string())
            .unwrap_or_else(|| "connection failed".to_string());
        return Err(format!("Could not reach {origin} ({detail})."));
    };

    // For plain HTTP (localhost / 127.0.0.1 dev servers), confirm an HTTP server responds.
    if parsed.scheme() == "http" {
        let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(3)));
        let host_header = match parsed.port() {
            Some(p) => format!("{host}:{p}"),
            None => host.to_string(),
        };
        let req = format!("GET /up HTTP/1.1\r\nHost: {host_header}\r\nConnection: close\r\n\r\n");
        if let Err(e) = stream.write_all(req.as_bytes()) {
            return Err(format!("Connected to {origin}, but request failed: {e}"));
        }
        let mut buf = [0u8; 64];
        match stream.read(&mut buf) {
            Ok(n) if n > 0 => {
                let head = String::from_utf8_lossy(&buf[..n]);
                if !head.starts_with("HTTP/") {
                    return Err(format!("{origin} did not return a valid HTTP response."));
                }
            }
            Ok(_) => {
                return Err(format!(
                    "{origin} closed the connection without responding."
                ));
            }
            Err(e) => {
                return Err(format!(
                    "Timed out waiting for HTTP response from {origin}: {e}"
                ));
            }
        }
    }

    Ok(())
}

fn open_external_url(url: &Url) {
    if !may_open_in_browser(url) {
        return;
    }

    #[cfg(target_os = "macos")]
    {
        let _ = Command::new("open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "linux")]
    {
        let _ = Command::new("xdg-open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("rundll32");
        cmd.args(["url.dll,FileProtocolHandler", url.as_str()])
            .creation_flags(CREATE_NO_WINDOW);
        let _ = cmd.spawn();
    }
}

fn escape_js_string(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"Startup error\"".to_string())
}

fn update_window_title(handle: &AppHandle, profile: &ServerProfile) {
    if let Some(win) = handle.get_webview_window("main") {
        let title = match profile.mode {
            ServerMode::Local => "Cairn".to_string(),
            ServerMode::Remote => format!("Cairn — {}", profile.name),
        };
        let _ = win.set_title(&title);
    }
}

fn show_ui_status(handle: &AppHandle, state: &AppState, msg: &str) {
    if let Ok(mut rt) = state.runtime.lock() {
        rt.status_message = msg.to_string();
        rt.last_error = None;
    }
    if let Some(win) = handle.get_webview_window("main") {
        let js = format!(
            "window.__setStatus && window.__setStatus({});",
            escape_js_string(msg)
        );
        let _ = win.eval(&js);
    }
}

fn show_ui_error(handle: &AppHandle, state: &AppState, msg: &str) {
    if let Ok(mut rt) = state.runtime.lock() {
        rt.last_error = Some(msg.to_string());
    }
    if let Some(win) = handle.get_webview_window("main") {
        let js = format!(
            "window.__showError && window.__showError({});",
            escape_js_string(msg)
        );
        let _ = win.eval(&js);
    }
}

fn navigate_webview(handle: &AppHandle, url: &Url) {
    if let Some(win) = handle.get_webview_window("main") {
        let _ = win.navigate(url.clone());
    }
}

fn stop_child_gracefully(child: &mut Child, timeout: Duration) {
    #[cfg(unix)]
    {
        let _ = Command::new("kill")
            .args(["-TERM", &child.id().to_string()])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();

        let deadline = Instant::now() + timeout;
        while Instant::now() < deadline {
            match child.try_wait() {
                Ok(Some(_)) => return,
                Ok(None) => thread::sleep(Duration::from_millis(50)),
                Err(_) => break,
            }
        }
    }

    #[cfg(not(unix))]
    let _ = timeout;

    let _ = child.kill();
    let _ = child.wait();
}

fn stop_server(child_slot: &Arc<Mutex<Option<Child>>>) {
    if let Ok(mut guard) = child_slot.lock() {
        if let Some(mut child) = guard.take() {
            stop_child_gracefully(&mut child, GRACEFUL_STOP_TIMEOUT);
        }
    }
}

/// Whether a process's command line is the server this app starts: the
/// arguments it is launched with, or the title Puma then gives itself
/// ("puma 8.1.3 (tcp://127.0.0.1:41234) [app]"). `port` is the saved port; a
/// workspace from v0.5.0 has none saved, and any port will do.
fn is_local_server_command(command: &str, port: Option<u16>) -> bool {
    const ADDRESS: &str = "tcp://127.0.0.1:";
    let command = command.trim();
    let on_port = command.match_indices(ADDRESS).any(|(at, _)| {
        let digits: String = command[at + ADDRESS.len()..]
            .chars()
            .take_while(char::is_ascii_digit)
            .collect();
        digits
            .parse::<u16>()
            .is_ok_and(|found| port.is_none_or(|port| port == found))
    });
    on_port
        && (command.contains("Puma::CLI.new")
            || (command.starts_with("puma ") && command.ends_with("[app]")))
}

/// The command line of a running process, or None when there is no such process.
fn process_command(pid: u32) -> Option<String> {
    #[cfg(unix)]
    let output = Command::new("ps")
        .args(["-ww", "-o", "command=", "-p", &pid.to_string()])
        .stdin(Stdio::null())
        .output();
    #[cfg(target_os = "windows")]
    let output = Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-Command"])
        .arg(format!(
            "(Get-CimInstance Win32_Process -Filter 'ProcessId={pid}').CommandLine"
        ))
        .stdin(Stdio::null())
        .creation_flags(CREATE_NO_WINDOW)
        .output();

    let command = String::from_utf8_lossy(&output.ok()?.stdout)
        .trim()
        .to_string();
    (!command.is_empty()).then_some(command)
}

fn end_process(pid: u32, force: bool) {
    #[cfg(unix)]
    let mut cmd = {
        let mut cmd = Command::new("kill");
        cmd.args([if force { "-KILL" } else { "-TERM" }, &pid.to_string()]);
        cmd
    };
    #[cfg(target_os = "windows")]
    let mut cmd = {
        // Windows has no signal to ask with; force either way, children too.
        let _ = force;
        let mut cmd = Command::new("taskkill");
        cmd.args(["/PID", &pid.to_string(), "/T", "/F"])
            .creation_flags(CREATE_NO_WINDOW);
        cmd
    };
    let _ = cmd.stdout(Stdio::null()).stderr(Stdio::null()).status();
}

/// Stops a server left running by an app that crashed or was killed, before
/// another is started on the same data. The process in the pid file is only
/// touched when its command line is this app's server on the saved port: the
/// number may belong to another program by now. Returns whether one was stopped.
fn stop_leftover_server(app_data_dir: &Path, timeout: Duration) -> bool {
    let pid_path = app_data_dir.join("tmp").join("server.pid");
    let read_number = |path: &Path| fs::read_to_string(path).ok()?.trim().parse::<u32>().ok();
    let Some(pid) = read_number(&pid_path).filter(|&pid| pid > 1) else {
        return false;
    };
    let port = read_number(&app_data_dir.join(LOCAL_PORT_FILE)).and_then(|p| u16::try_from(p).ok());
    let is_ours = || {
        process_command(pid).is_some_and(|command| is_local_server_command(&command, port))
    };

    let found = is_ours();
    if found {
        end_process(pid, false);
        let deadline = Instant::now() + timeout;
        while is_ours() && Instant::now() < deadline {
            thread::sleep(Duration::from_millis(100));
        }
        if is_ours() {
            end_process(pid, true);
            thread::sleep(Duration::from_millis(200));
        }
    }
    let _ = fs::remove_file(&pid_path);
    found
}

fn poll_child_exit(child_slot: &Arc<Mutex<Option<Child>>>) -> Option<Option<i32>> {
    let mut guard = child_slot.lock().ok()?;
    let child = guard.as_mut()?;
    match child.try_wait() {
        Ok(Some(status)) => {
            let code = status.code();
            *guard = None;
            Some(code)
        }
        Ok(None) => None,
        Err(_) => {
            *guard = None;
            Some(None)
        }
    }
}

fn spawn_server_watcher(
    handle: AppHandle,
    state: AppState,
    generation: u64,
    log_path: PathBuf,
) {
    thread::spawn(move || loop {
        thread::sleep(WATCHER_POLL_INTERVAL);
        if !state.is_current_generation(generation) {
            return;
        }
        let has_child = state
            .child_slot
            .lock()
            .map(|g| g.is_some())
            .unwrap_or(false);
        if !has_child {
            return;
        }
        if let Some(exit_code) = poll_child_exit(&state.child_slot) {
            if !state.is_current_generation(generation) {
                return;
            }
            let detail = match exit_code {
                Some(code) => format!(
                    "The local server stopped (exit {code}). Log: {}",
                    log_path.display()
                ),
                None => format!(
                    "The local server stopped unexpectedly. Log: {}",
                    log_path.display()
                ),
            };
            if let Ok(mut rt) = state.runtime.lock() {
                if rt.generation == generation {
                    rt.local_port = None;
                    rt.active_origin = None;
                    rt.local_stopped = true;
                    rt.log_path = Some(log_path.display().to_string());
                    rt.last_error = Some(detail);
                }
            }
            let stopped_url = state.bundled_ui_url(Some("view=stopped"));
            navigate_webview(&handle, &stopped_url);
            return;
        }
    });
}

fn run_local_password_reset(
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
    email: &str,
    password: &str,
) -> Result<String, String> {
    let email = email.trim();
    if email.is_empty() {
        return Err("Enter the owner's email address.".to_string());
    }
    if password.is_empty() {
        return Err("Enter a new password.".to_string());
    }

    let mut cmd = Command::new(ruby_bin);
    cmd.arg("bin/cairn")
        .arg("user")
        .arg("passwd")
        .arg("--email")
        .arg(email)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    configure_rails_cmd(
        &mut cmd,
        ruby_bin,
        app_dir,
        data_dir,
        tmp_dir,
        secret_key_base,
        port,
    );

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed launching bundled Ruby: {e}"))?;

    if let Some(mut stdin) = child.stdin.take() {
        stdin
            .write_all(format!("{password}\n").as_bytes())
            .map_err(|e| format!("Failed sending password: {e}"))?;
    }

    let output = child
        .wait_with_output()
        .map_err(|e| format!("Failed waiting for password reset: {e}"))?;

    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();

    if output.status.success() {
        Ok(if stdout.is_empty() {
            format!("Password set for {email}.")
        } else {
            stdout
        })
    } else {
        let msg = if !stderr.is_empty() {
            stderr.lines().last().unwrap_or(&stderr).to_string()
        } else if !stdout.is_empty() {
            stdout
        } else {
            format!(
                "Password reset failed (exit {}).",
                output.status.code().unwrap_or(-1)
            )
        };
        Err(msg)
    }
}

fn activate_profile(handle: AppHandle, state: AppState, target: ServerProfile) {
    update_window_title(&handle, &target);

    let (generation, plan) = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.generation = rt.generation.wrapping_add(1);
        let gen = rt.generation;
        rt.last_error = None;
        rt.local_stopped = false;

        let local_healthy = rt.local_port.map(check_health).unwrap_or(false);
        if !local_healthy {
            rt.local_port = None;
        }

        let snap = RuntimeSnapshot {
            local_port: rt.local_port,
        };
        let plan = plan_switch(&snap, &target, local_healthy);
        (gen, plan)
    };

    let plan = match plan {
        Ok(p) => p,
        Err(e) => {
            show_ui_error(&handle, &state, &e);
            return;
        }
    };

    match plan {
        SwitchPlan::ReuseLocal { port, origin } => {
            if let Ok(mut rt) = state.runtime.lock() {
                rt.local_port = Some(port);
                rt.allowed_origin = Some(origin.clone());
                rt.active_origin = Some(origin.clone());
                rt.status_message = "Connected to Local Workspace.".to_string();
                rt.last_error = None;
            }
            if let Ok(url) = Url::parse(&format!("{origin}/")) {
                navigate_webview(&handle, &url);
            }
        }
        SwitchPlan::ConnectRemote {
            origin,
            profile_name,
        } => {
            // Stop the bundled local Rails server cleanly so we never leave an
            // unnecessary background server running in remote mode.
            stop_server(&state.child_slot);

            if let Ok(mut rt) = state.runtime.lock() {
                rt.local_port = None;
                rt.allowed_origin = Some(origin.clone());
                rt.active_origin = None;
            }

            // Nor one from an earlier run of the app.
            let leftover = state.clone();
            thread::spawn(move || {
                let _starting = leftover.local_start.lock().unwrap_or_else(|e| e.into_inner());
                if leftover.is_current_generation(generation) {
                    stop_leftover_server(&leftover.app_data_dir, GRACEFUL_STOP_TIMEOUT);
                }
            });

            show_ui_status(&handle, &state, &format!("Connecting to {origin}…"));

            thread::spawn(move || match probe_remote_origin(&origin) {
                Ok(()) => {
                    if !state.is_current_generation(generation) {
                        return;
                    }
                    if let Ok(mut rt) = state.runtime.lock() {
                        rt.allowed_origin = Some(origin.clone());
                        rt.active_origin = Some(origin.clone());
                        rt.status_message = format!("Connected to {profile_name}.");
                        rt.last_error = None;
                    }
                    if let Ok(url) = Url::parse(&format!("{origin}/")) {
                        navigate_webview(&handle, &url);
                    }
                }
                Err(e) => {
                    if !state.is_current_generation(generation) {
                        return;
                    }
                    show_ui_error(
                            &handle,
                            &state,
                            &format!(
                                "Unable to reach {profile_name} ({origin}). {e} Check your connection or switch servers."
                            ),
                        );
                }
            });
        }
        SwitchPlan::StartLocal => {
            stop_server(&state.child_slot);
            if let Ok(mut rt) = state.runtime.lock() {
                rt.local_port = None;
                rt.allowed_origin = None;
                rt.active_origin = None;
            }

            show_ui_status(
                &handle,
                &state,
                "Starting local workspace database & server…",
            );

            thread::spawn(move || {
                let starting = Arc::clone(&state.local_start);
                let starting = starting.lock().unwrap_or_else(|e| e.into_inner());
                if !state.is_current_generation(generation) {
                    return;
                }
                let data_dir = state.app_data_dir.join("data");
                let tmp_dir = state.app_data_dir.join("tmp");
                let log_dir = state.app_data_dir.join("logs");
                if let Err(e) = fs::create_dir_all(&data_dir)
                    .and_then(|_| fs::create_dir_all(&tmp_dir))
                    .and_then(|_| fs::create_dir_all(&log_dir))
                {
                    if state.is_current_generation(generation) {
                        show_ui_error(&handle, &state, &format!("Failed preparing data dirs: {e}"));
                    }
                    return;
                }
                keep_private(&state.app_data_dir);
                let log_path = log_dir.join("desktop.log");
                let _ = trim_log_file(&log_path, MAX_LOG_BYTES);
                if let Ok(mut rt) = state.runtime.lock() {
                    if rt.generation == generation {
                        rt.log_path = Some(log_path.display().to_string());
                    }
                }

                stop_leftover_server(&state.app_data_dir, GRACEFUL_STOP_TIMEOUT);
                let port_choice = match choose_local_port(&state.app_data_dir) {
                    Ok(c) => c,
                    Err(e) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(&handle, &state, &e);
                        }
                        return;
                    }
                };
                let port = port_choice.port;
                // Said with each step, so it is still there to read.
                let port_note = match port_choice.changed_from {
                    Some(old_port) => format!(" Port {old_port} was in use; using port {port}."),
                    None => String::new(),
                };
                let secret = match load_or_create_secret(&state.app_data_dir) {
                    Ok(s) => s,
                    Err(e) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(&handle, &state, &e);
                        }
                        return;
                    }
                };
                let (ruby_bin, app_dir) = match resolve_ruby_and_app(&state.resource_dir) {
                    Ok(pair) => pair,
                    Err(e) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(&handle, &state, &e);
                        }
                        return;
                    }
                };

                // Windows builds bring their own, and macOS always has them. An
                // AppImage cannot ask for the package as the .deb does.
                let zones = [
                    "/usr/share/zoneinfo",
                    "/usr/share/lib/zoneinfo",
                    "/etc/zoneinfo",
                ]
                .map(PathBuf::from);
                if cfg!(target_os = "linux") && !has_time_zones(&zones) {
                    if state.is_current_generation(generation) {
                        show_ui_error(&handle, &state, NO_TIME_ZONES);
                    }
                    return;
                }

                if !state.is_current_generation(generation) {
                    return;
                }

                let open_log = || {
                    OpenOptions::new()
                        .create(true)
                        .append(true)
                        .open(&log_path)
                        .ok()
                };

                show_ui_status(
                    &handle,
                    &state,
                    &format!("Preparing local SQLite database…{port_note}"),
                );
                let mut prep = Command::new(&ruby_bin);
                prep.arg("bin/rails").arg("db:prepare");
                configure_rails_cmd(
                    &mut prep, &ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port,
                );
                if let Some(f) = open_log() {
                    if let Ok(f2) = f.try_clone() {
                        prep.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
                    }
                }
                match prep.status() {
                    Ok(status) if status.success() => {}
                    Ok(status) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(
                                &handle,
                                &state,
                                &format!(
                                    "Database setup failed (exit {}). See log: {}",
                                    status.code().unwrap_or(-1),
                                    log_path.display()
                                ),
                            );
                        }
                        return;
                    }
                    Err(e) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(&handle, &state, &format!("Failed launching Ruby: {e}"));
                        }
                        return;
                    }
                }

                if !state.is_current_generation(generation) {
                    return;
                }

                show_ui_status(
                    &handle,
                    &state,
                    &format!("Starting Cairn server…{port_note}"),
                );
                let mut srv =
                    build_server_command(&ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port);
                if let Some(f) = open_log() {
                    if let Ok(f2) = f.try_clone() {
                        srv.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
                    }
                }

                let child = match srv.spawn() {
                    Ok(c) => c,
                    Err(e) => {
                        if state.is_current_generation(generation) {
                            show_ui_error(
                                &handle,
                                &state,
                                &format!("Failed starting Cairn server: {e}"),
                            );
                        }
                        return;
                    }
                };

                // As Puma does once it is up: were the app killed before that,
                // the next start would not find this server.
                let _ = fs::write(tmp_dir.join("server.pid"), format!("{}\n", child.id()));
                if let Ok(mut guard) = state.child_slot.lock() {
                    *guard = Some(child);
                }
                // Switched away meanwhile: whoever did found no server to stop.
                if !state.is_current_generation(generation) {
                    stop_server(&state.child_slot);
                    return;
                }
                drop(starting);

                let local_origin = format!("http://127.0.0.1:{port}");
                if let Ok(mut rt) = state.runtime.lock() {
                    if rt.generation == generation {
                        rt.local_port = Some(port);
                        rt.allowed_origin = Some(local_origin.clone());
                    }
                }

                let deadline = Instant::now() + Duration::from_secs(60);
                while Instant::now() < deadline {
                    if !state.is_current_generation(generation) {
                        return;
                    }
                    if check_health(port) {
                        if !state.is_current_generation(generation) {
                            return;
                        }
                        if let Ok(mut rt) = state.runtime.lock() {
                            rt.local_port = Some(port);
                            rt.allowed_origin = Some(local_origin.clone());
                            rt.active_origin = Some(local_origin.clone());
                            rt.local_stopped = false;
                            rt.status_message = match port_choice.changed_from {
                                Some(old_port) => format!(
                                    "Connected to Local Workspace (port changed from {old_port} to {port})."
                                ),
                                None => "Connected to Local Workspace.".to_string(),
                            };
                            rt.last_error = None;
                        }
                        if let Ok(url) = Url::parse(&format!("{local_origin}/")) {
                            navigate_webview(&handle, &url);
                        }
                        spawn_server_watcher(handle, state, generation, log_path);
                        return;
                    }
                    thread::sleep(Duration::from_millis(250));
                }

                if state.is_current_generation(generation) {
                    stop_server(&state.child_slot);
                    if let Ok(mut rt) = state.runtime.lock() {
                        if rt.generation == generation {
                            rt.local_port = None;
                            rt.active_origin = None;
                        }
                    }
                    show_ui_error(
                        &handle,
                        &state,
                        &format!(
                            "Timed out waiting for Cairn server on port {port}. See log: {}",
                            log_path.display()
                        ),
                    );
                }
            });
        }
    }
}

fn build_menu(handle: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let switch_item = MenuItemBuilder::with_id(MENU_SWITCH_SERVER, "Switch Server / Workspace…")
        .accelerator("CmdOrCtrl+Shift+S")
        .build(handle)?;
    let reload_item = MenuItemBuilder::with_id(MENU_RELOAD_VIEW, "Reload")
        .accelerator("CmdOrCtrl+R")
        .build(handle)?;
    let reset_password_item = MenuItemBuilder::with_id(
        MENU_RESET_OWNER_PASSWORD,
        "Reset local owner password…",
    )
    .build(handle)?;

    let edit_menu = SubmenuBuilder::new(handle, "Edit")
        .undo()
        .redo()
        .separator()
        .cut()
        .copy()
        .paste()
        .select_all()
        .build()?;

    #[cfg(target_os = "macos")]
    {
        let app_menu = SubmenuBuilder::new(handle, "Cairn")
            .about(None)
            .separator()
            .services()
            .separator()
            .hide()
            .hide_others()
            .show_all()
            .separator()
            .quit()
            .build()?;

        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .item(&reset_password_item)
            .separator()
            .close_window()
            .build()?;

        let window_menu = SubmenuBuilder::new(handle, "Window")
            .minimize()
            .maximize()
            .build()?;

        MenuBuilder::new(handle)
            .item(&app_menu)
            .item(&workspace_menu)
            .item(&edit_menu)
            .item(&window_menu)
            .build()
    }

    #[cfg(not(target_os = "macos"))]
    {
        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .item(&reset_password_item)
            .separator()
            .item(&tauri::menu::PredefinedMenuItem::quit(handle, None)?)
            .build()?;

        MenuBuilder::new(handle)
            .item(&workspace_menu)
            .item(&edit_menu)
            .build()
    }
}

#[tauri::command]
fn get_desktop_state(state: State<'_, AppState>) -> DesktopStateSnapshot {
    state.snapshot()
}

#[tauri::command]
fn connect_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let target = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        let profile = rt.store.select_profile(&id)?;
        rt.store.save(&state.config_path)?;
        profile
    };
    activate_profile(handle, state.inner().clone(), target);
    Ok(state.snapshot())
}

#[tauri::command]
fn retry_active(handle: AppHandle, state: State<'_, AppState>) -> DesktopStateSnapshot {
    let target = {
        let rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.store.startup_profile()
    };
    if let Some(target) = target {
        activate_profile(handle, state.inner().clone(), target);
    }
    state.snapshot()
}

#[tauri::command]
fn add_remote_profile(
    state: State<'_, AppState>,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.store
            .change_and_save(&state.config_path, |store| store.add_remote(&name, &url))?;
    }
    Ok(state.snapshot())
}

#[tauri::command]
fn update_remote_profile(
    state: State<'_, AppState>,
    id: String,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        let updated = rt.store.change_and_save(&state.config_path, |store| {
            store.update_remote(&id, &name, &url)
        })?;
        if rt.store.active_profile_id == updated.id {
            rt.allowed_origin = updated.url.clone();
            rt.active_origin = None;
        }
    }
    Ok(state.snapshot())
}

#[tauri::command]
fn remove_remote_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let (was_active, fallback_profile) = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        let was_active = rt
            .store
            .change_and_save(&state.config_path, |store| store.remove_remote(&id))?;
        if was_active {
            rt.allowed_origin = None;
            rt.active_origin = None;
        }
        (was_active, rt.store.active_profile())
    };
    if was_active {
        update_window_title(&handle, &fallback_profile);
    }
    Ok(state.snapshot())
}

#[tauri::command]
fn reset_local_owner_password(
    state: State<'_, AppState>,
    email: String,
    password: String,
) -> Result<String, String> {
    let data_dir = state.app_data_dir.join("data");
    let tmp_dir = state.app_data_dir.join("tmp");
    fs::create_dir_all(&data_dir)
        .and_then(|_| fs::create_dir_all(&tmp_dir))
        .map_err(|e| format!("Failed preparing data dirs: {e}"))?;

    let secret = load_or_create_secret(&state.app_data_dir)?;
    let (ruby_bin, app_dir) = resolve_ruby_and_app(&state.resource_dir)?;
    let port = state
        .runtime
        .lock()
        .ok()
        .and_then(|rt| rt.local_port)
        .or_else(|| {
            fs::read_to_string(state.app_data_dir.join(LOCAL_PORT_FILE))
                .ok()
                .and_then(|s| s.trim().parse::<u16>().ok())
        })
        .unwrap_or(3000);

    run_local_password_reset(
        &ruby_bin,
        &app_dir,
        &data_dir,
        &tmp_dir,
        &secret,
        port,
        &email,
        &password,
    )
}

#[tauri::command]
fn return_to_active(handle: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    let (origin, profile) = {
        let rt = state.runtime.lock().expect("runtime mutex poisoned");
        (rt.active_origin.clone(), rt.store.startup_profile())
    };
    let Some(profile) = profile else {
        return Ok(());
    };
    if let Some(origin) = origin {
        update_window_title(&handle, &profile);
        let url = Url::parse(&format!("{origin}/")).map_err(|e| e.to_string())?;
        navigate_webview(&handle, &url);
        Ok(())
    } else {
        activate_profile(handle, state.inner().clone(), profile);
        Ok(())
    }
}

/// Beside `app.lock` while the app that holds it is quitting.
const QUITTING_FILE: &str = "app.quitting";

/// How long an app that has the workspace is given to start answering other
/// launches, or to say that it is quitting.
const OTHER_APP_GRACE: Duration = Duration::from_millis(400);

/// Longer than a quitting app takes, which waits for its server to stop.
const OTHER_APP_QUIT: Duration = Duration::from_secs(12);

/// Holds the workspace for this app, for as long as the file is kept open.
/// Waits up to `wait` for another app to let it go, and OTHER_APP_QUIT when
/// that one says it is quitting. None when another app has it still; where
/// locks do not work, says it is held.
fn lock_workspace(app_data_dir: &Path, wait: Duration) -> Option<Option<fs::File>> {
    let quitting = app_data_dir.join(QUITTING_FILE);
    let _ = fs::create_dir_all(app_data_dir);
    let Ok(file) = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(app_data_dir.join("app.lock"))
    else {
        return Some(None);
    };
    let started = Instant::now();
    loop {
        match file.try_lock() {
            Ok(()) => {
                let _ = fs::remove_file(&quitting);
                return Some(Some(file));
            }
            Err(fs::TryLockError::WouldBlock) => {
                let wait = if quitting.exists() { wait.max(OTHER_APP_QUIT) } else { wait };
                if started.elapsed() >= wait {
                    return None;
                }
                thread::sleep(Duration::from_millis(50));
            }
            Err(fs::TryLockError::Error(_)) => return Some(None),
        }
    }
}

/// Tells the next launch to wait for this app to end instead of handing over
/// to it.
fn say_quitting(handle: &AppHandle) {
    if let Ok(dir) = handle.path().app_data_dir() {
        let _ = fs::write(dir.join(QUITTING_FILE), "");
    }
}

/// Brings the open window to the front, for a second launch of the app.
fn focus_main_window(handle: &AppHandle) {
    if let Some(win) = handle.get_webview_window("main") {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
}

/// Quits as the menu does, stopping the local server, when the system or a
/// person asks the process to end.
#[cfg(unix)]
fn quit_on_signals(handle: AppHandle) {
    use signal_hook::consts::{SIGHUP, SIGINT, SIGTERM};
    if let Ok(mut signals) = signal_hook::iterator::Signals::new([SIGTERM, SIGINT, SIGHUP]) {
        thread::spawn(move || {
            if signals.forever().next().is_some() {
                say_quitting(&handle);
                handle.exit(0);
            }
        });
    }
}

fn main() {
    // scripts/desktop-version.rb asks the finished app.
    if std::env::args().nth(1).as_deref() == Some("--version") {
        let commit = option_env!("CAIRN_COMMIT").unwrap_or("unknown");
        println!("{} {commit}", env!("CARGO_PKG_VERSION"));
        return;
    }

    let child_slot: Arc<Mutex<Option<Child>>> = Arc::new(Mutex::new(None));
    let child_for_setup = Arc::clone(&child_slot);
    let child_for_exit = Arc::clone(&child_slot);

    let app = tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            get_desktop_state,
            connect_profile,
            retry_active,
            add_remote_profile,
            update_remote_profile,
            remove_remote_profile,
            return_to_active,
            reset_local_owner_password,
        ])
        .setup(move |app| {
            let handle = app.handle().clone();
            let resource_dir = app
                .path()
                .resource_dir()
                .map_err(|e| format!("resource_dir failed: {e}"))?;
            let app_data_dir = app
                .path()
                .app_data_dir()
                .map_err(|e| format!("app_data_dir failed: {e}"))?;
            let app_config_dir = app
                .path()
                .app_config_dir()
                .map_err(|e| format!("app_config_dir failed: {e}"))?;

            // One app at a time: two would run two servers on one database.
            // The lock says who is first; then a second launch hands over to
            // the open window, through the plugin, which ends it here.
            let lock = lock_workspace(&app_data_dir, OTHER_APP_GRACE);
            handle.plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
                focus_main_window(app);
            }))?;
            // Kept until the process ends, which is what lets it go. Without
            // it, the other app did not answer.
            match lock.or_else(|| lock_workspace(&app_data_dir, OTHER_APP_QUIT)) {
                Some(lock) => std::mem::forget(lock),
                None => std::process::exit(0),
            }

            fs::create_dir_all(&app_config_dir)?;
            let config_path = app_config_dir.join("server-profiles.json");
            let store = ProfileStore::load(&config_path);
            let startup_profile = store.startup_profile();

            let runtime = Arc::new(Mutex::new(RuntimeState {
                store,
                local_port: None,
                allowed_origin: startup_profile.as_ref().and_then(|p| p.url.clone()),
                active_origin: None,
                generation: 0,
                status_message: "Starting Cairn…".to_string(),
                last_error: None,
                local_stopped: false,
                log_path: Some(
                    app_data_dir
                        .join("logs")
                        .join("desktop.log")
                        .display()
                        .to_string(),
                ),
                bundled_ui_base: default_bundled_ui_base().to_string(),
            }));

            let state = AppState {
                runtime: Arc::clone(&runtime),
                child_slot: Arc::clone(&child_for_setup),
                local_start: Arc::new(Mutex::new(())),
                config_path,
                resource_dir,
                app_data_dir,
            };

            let menu = build_menu(&handle)?;
            app.set_menu(menu)?;

            let runtime_for_nav = Arc::clone(&runtime);
            let win_cfg = app
                .config()
                .app
                .windows
                .first()
                .cloned()
                .ok_or("missing main window configuration")?;

            let window = WebviewWindowBuilder::from_config(&handle, &win_cfg)?
                .on_navigation(move |url| {
                    let allowed = runtime_for_nav
                        .lock()
                        .ok()
                        .and_then(|rt| rt.allowed_origin.clone());
                    match evaluate_navigation(url, allowed.as_deref()) {
                        NavigationDecision::AllowInWebview => true,
                        NavigationDecision::OpenExternal => {
                            open_external_url(url);
                            false
                        }
                        NavigationDecision::Block => false,
                    }
                })
                .build()?;

            // Record the exact bundled UI origin Tauri used on this platform.
            if let Ok(initial_url) = window.url() {
                if let Some(host) = initial_url.host_str() {
                    let scheme = initial_url.scheme();
                    let base = match initial_url.port() {
                        Some(p) => format!("{scheme}://{host}:{p}"),
                        None => format!("{scheme}://{host}"),
                    };
                    if let Ok(mut rt) = runtime.lock() {
                        rt.bundled_ui_base = base;
                    }
                }
            }

            app.manage(state.clone());

            let state_for_menu = state.clone();
            app.on_menu_event(move |app_handle, event| match event.id().as_ref() {
                MENU_SWITCH_SERVER => {
                    let switcher_url = state_for_menu.bundled_ui_url(Some("view=switcher"));
                    navigate_webview(app_handle, &switcher_url);
                }
                MENU_RELOAD_VIEW => {
                    if let Some(win) = app_handle.get_webview_window("main") {
                        let _ = win.eval("window.location.reload();");
                    }
                }
                MENU_RESET_OWNER_PASSWORD => {
                    let reset_url = state_for_menu.bundled_ui_url(Some("view=reset-password"));
                    navigate_webview(app_handle, &reset_url);
                }
                _ => {}
            });

            #[cfg(unix)]
            quit_on_signals(handle.clone());

            #[cfg(feature = "window-check")]
            window_check::start(handle.clone());

            // With the server in use refused, the person chooses what to open.
            if let Some(profile) = startup_profile {
                activate_profile(handle, state, profile);
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Cairn desktop application");

    app.run(move |app_handle, event| match event {
        RunEvent::ExitRequested { .. } => say_quitting(app_handle),
        RunEvent::Exit => {
            say_quitting(app_handle);
            stop_server(&child_for_exit);
        }
        _ => {}
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn probe_remote_origin_detects_reachable_and_unreachable_http_servers() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server_thread = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req_buf = [0u8; 256];
                let _ = stream.read(&mut req_buf);
                let _ = stream.write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
            }
        });

        let origin = format!("http://127.0.0.1:{port}");
        assert!(probe_remote_origin(&origin).is_ok());
        let _ = server_thread.join();

        // Pick a closed port and confirm probe fails cleanly.
        let closed_port = pick_free_port().unwrap();
        let closed_origin = format!("http://127.0.0.1:{closed_port}");
        assert!(probe_remote_origin(&closed_origin).is_err());
    }

    #[test]
    fn probe_remote_origin_reaches_an_ipv6_address() {
        let listener = TcpListener::bind("[::1]:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        assert_eq!(probe_remote_origin(&format!("https://[::1]:{port}")), Ok(()));
    }

    fn temp_test_dir(label: &str) -> PathBuf {
        let mut bytes = [0u8; 6];
        rand::thread_rng().fill_bytes(&mut bytes);
        let mut suffix = String::new();
        for b in bytes {
            use std::fmt::Write as _;
            let _ = write!(&mut suffix, "{b:02x}");
        }
        let dir = std::env::temp_dir().join(format!("cairn-main-test-{label}-{suffix}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn choose_local_port_saves_reuses_and_switches_when_busy() {
        let dir = temp_test_dir("port");

        let first = choose_local_port(&dir).unwrap();
        assert_eq!(first.changed_from, None);
        assert!(first.port > 0);
        assert_eq!(
            fs::read_to_string(dir.join(LOCAL_PORT_FILE))
                .unwrap()
                .trim(),
            first.port.to_string()
        );

        let second = choose_local_port(&dir).unwrap();
        assert_eq!(second.port, first.port);
        assert_eq!(second.changed_from, None);

        // Hold the saved port open so choose_local_port must pick a new one.
        // A program another test starts can hold a copy of the socket that was
        // just closed for a moment (macOS), so the first try may find it busy.
        let _occupier = (0..100)
            .find_map(|_| {
                TcpListener::bind(("127.0.0.1", first.port))
                    .map_err(|_| std::thread::sleep(Duration::from_millis(20)))
                    .ok()
            })
            .expect("the port is free again");
        let third = choose_local_port(&dir).unwrap();
        assert_ne!(third.port, first.port);
        assert_eq!(third.changed_from, Some(first.port));
        assert_eq!(
            fs::read_to_string(dir.join(LOCAL_PORT_FILE))
                .unwrap()
                .trim(),
            third.port.to_string()
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_this_apps_server_on_its_own_port_is_recognised() {
        let ours = [
            "puma 8.1.3 (tcp://127.0.0.1:41234) [app]",
            "/x/ruby -rbundler/setup -rpuma/cli -e Puma::CLI.new(ARGV).run -- -C config/puma.rb -b tcp://127.0.0.1:41234 -e production",
        ];
        for command in ours {
            assert!(is_local_server_command(command, Some(41234)), "{command}");
            assert!(is_local_server_command(command, None), "{command}");
            assert!(!is_local_server_command(command, Some(4123)), "{command}");
            assert!(!is_local_server_command(command, Some(51234)), "{command}");
        }
        for command in [
            "",
            "vim notes.txt",
            "puma 8.1.3 (tcp://0.0.0.0:41234) [app]",
            "puma 8.1.3 (tcp://127.0.0.1:41234) [shop]",
            "curl tcp://127.0.0.1:41234",
        ] {
            assert!(!is_local_server_command(command, Some(41234)), "{command}");
            assert!(!is_local_server_command(command, None), "{command}");
        }
    }

    #[cfg(unix)]
    #[test]
    fn stop_leftover_server_stops_ours_and_never_another_program() {
        let dir = temp_test_dir("leftover");
        fs::create_dir_all(dir.join("tmp")).unwrap();
        let pid_path = dir.join("tmp").join("server.pid");
        fs::write(dir.join(LOCAL_PORT_FILE), "41234\n").unwrap();
        assert!(!stop_leftover_server(&dir, Duration::from_secs(1)), "no pid file");

        // The pid now belongs to something else.
        let mut other = Command::new("sleep").arg("30").spawn().unwrap();
        fs::write(&pid_path, other.id().to_string()).unwrap();
        assert!(!stop_leftover_server(&dir, Duration::from_secs(1)));
        assert!(other.try_wait().unwrap().is_none(), "left running");
        assert!(!pid_path.exists());
        let _ = other.kill();
        let _ = other.wait();

        // A stand-in with our server's arguments, with the port saved and, as
        // v0.5.0 left it, without. Reaped by a thread, as init would.
        for port_saved in [true, false] {
            if !port_saved {
                fs::remove_file(dir.join(LOCAL_PORT_FILE)).unwrap();
            }
            let mut server = Command::new("sh")
                .args(["-c", "while true; do sleep 0.1; done", "Puma::CLI.new(ARGV).run"])
                .args(["-b", "tcp://127.0.0.1:41234"])
                .spawn()
                .unwrap();
            fs::write(&pid_path, server.id().to_string()).unwrap();
            let reaper = thread::spawn(move || server.wait().unwrap());
            assert!(stop_leftover_server(&dir, Duration::from_secs(5)));
            assert!(!reaper.join().unwrap().success());
            assert!(!pid_path.exists());
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_one_app_holds_a_workspace_and_the_next_waits_for_it_to_quit() {
        let dir = temp_test_dir("lock");
        let first = lock_workspace(&dir, Duration::ZERO).unwrap().unwrap();
        assert!(lock_workspace(&dir, Duration::from_millis(150)).is_none());
        let quitting = thread::spawn(move || {
            thread::sleep(Duration::from_millis(200));
            drop(first);
        });
        assert!(lock_workspace(&dir, Duration::from_secs(5)).is_some());
        quitting.join().unwrap();

        // One that says it is quitting is waited for longer than asked.
        let first = lock_workspace(&dir, Duration::ZERO).unwrap().unwrap();
        fs::write(dir.join(QUITTING_FILE), "").unwrap();
        let quitting = thread::spawn(move || {
            thread::sleep(Duration::from_millis(300));
            drop(first);
        });
        assert!(lock_workspace(&dir, Duration::ZERO).is_some());
        assert!(!dir.join(QUITTING_FILE).exists());
        quitting.join().unwrap();
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn trim_log_file_keeps_last_max_bytes_and_leaves_small_files_alone() {
        let dir = temp_test_dir("log-trim");
        let log = dir.join("desktop.log");

        // Small file is untouched.
        fs::write(&log, b"short log\n").unwrap();
        trim_log_file(&log, 64).unwrap();
        assert_eq!(fs::read(&log).unwrap(), b"short log\n");

        // Large file is trimmed to the last max_bytes.
        let mut big = Vec::new();
        big.extend_from_slice(&vec![b'a'; 200]);
        big.extend_from_slice(&vec![b'b'; 50]);
        fs::write(&log, &big).unwrap();
        trim_log_file(&log, 50).unwrap();
        assert_eq!(fs::read(&log).unwrap(), vec![b'b'; 50]);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn missing_time_zones_are_noticed() {
        let dir = temp_test_dir("zones");
        let folders = [dir.join("none"), dir.clone()];
        assert!(!has_time_zones(&folders));
        fs::write(dir.join("zone.tab"), "").unwrap();
        assert!(!has_time_zones(&folders));
        fs::write(dir.join("iso3166.tab"), "").unwrap();
        assert!(has_time_zones(&folders));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn configure_rails_cmd_sets_warn_log_level() {
        let dir = temp_test_dir("rails-env");
        let ruby = dir.join("ruby");
        let app = dir.join("app");
        let data = dir.join("data");
        let tmp = dir.join("tmp");
        let mut cmd = Command::new(&ruby);
        configure_rails_cmd(&mut cmd, &ruby, &app, &data, &tmp, "secret", 41234);

        let envs: std::collections::HashMap<_, _> = cmd
            .get_envs()
            .filter_map(|(k, v)| Some((k.to_string_lossy().into_owned(), v?.to_string_lossy().into_owned())))
            .collect();
        assert_eq!(envs.get("RAILS_LOG_LEVEL").map(String::as_str), Some("warn"));
        assert_eq!(
            envs.get("CAIRN_URL").map(String::as_str),
            Some("http://127.0.0.1:41234")
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    #[cfg(unix)]
    fn the_server_is_given_a_pipe_that_closes_with_the_app() {
        let dir = temp_test_dir("pipe");
        // Stands in for Ruby: says whether it is told, and ends with its input.
        let ruby = dir.join("ruby");
        fs::write(&ruby, "#!/bin/sh\necho \"$CAIRN_STOP_WITH_APP\" > told\nexec cat\n").unwrap();
        fs::set_permissions(&ruby, std::os::unix::fs::PermissionsExt::from_mode(0o700)).unwrap();
        let mut server = build_server_command(&ruby, &dir, &dir, &dir, "secret", 3000)
            .stdout(Stdio::null())
            .spawn()
            .unwrap();
        thread::sleep(Duration::from_millis(300));
        assert!(server.try_wait().unwrap().is_none(), "it ended while the app was there");
        assert_eq!(fs::read_to_string(dir.join("told")).unwrap(), "1\n");
        drop(server.stdin.take().expect("the app holds the other end"));
        let deadline = Instant::now() + Duration::from_secs(5);
        while server.try_wait().unwrap().is_none() {
            assert!(Instant::now() < deadline, "still running after its input closed");
            thread::sleep(Duration::from_millis(20));
        }
        let _ = fs::remove_dir_all(dir);
    }

    #[cfg(unix)]
    #[test]
    fn stop_child_gracefully_sends_sigterm_before_sigkill() {
        // Process that traps SIGTERM and exits with status 0.
        let mut polite = Command::new("sh")
            .args(["-c", "trap 'exit 0' TERM; while true; do sleep 0.1; done"])
            .spawn()
            .unwrap();
        thread::sleep(Duration::from_millis(50));
        stop_child_gracefully(&mut polite, Duration::from_secs(3));
        assert!(polite.try_wait().unwrap().is_some());

        // Process that ignores SIGTERM is killed after timeout.
        let mut stubborn = Command::new("sh")
            .args(["-c", "trap '' TERM; sleep 30"])
            .spawn()
            .unwrap();
        thread::sleep(Duration::from_millis(50));
        let started = Instant::now();
        stop_child_gracefully(&mut stubborn, Duration::from_millis(200));
        assert!(started.elapsed() >= Duration::from_millis(180));
        assert!(stubborn.try_wait().unwrap().is_some());
    }

    #[cfg(unix)]
    #[test]
    fn poll_child_exit_detects_stopped_process() {
        let child = Command::new("sh").args(["-c", "exit 7"]).spawn().unwrap();
        let slot = Arc::new(Mutex::new(Some(child)));

        let deadline = Instant::now() + Duration::from_secs(3);
        let mut observed = None;
        while Instant::now() < deadline {
            if let Some(code) = poll_child_exit(&slot) {
                observed = Some(code);
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(observed, Some(Some(7)));
        assert!(slot.lock().unwrap().is_none());
    }

    #[cfg(unix)]
    #[test]
    fn run_local_password_reset_invokes_cairn_user_passwd_with_stdin() {
        use std::os::unix::fs::PermissionsExt;

        let dir = temp_test_dir("passwd");
        let app = dir.join("app");
        let data = dir.join("data");
        let tmp = dir.join("tmp");
        fs::create_dir_all(&app).unwrap();
        fs::create_dir_all(&data).unwrap();
        fs::create_dir_all(&tmp).unwrap();

        let fake_ruby = dir.join("fake-ruby");
        let script = r#"#!/bin/sh
read -r pw
echo "args=$* pw=$pw env=$CAIRN_DATA"
"#;
        fs::write(&fake_ruby, script).unwrap();
        fs::set_permissions(&fake_ruby, fs::Permissions::from_mode(0o755)).unwrap();

        let out = run_local_password_reset(
            &fake_ruby,
            &app,
            &data,
            &tmp,
            "secret-key",
            41234,
            "owner@example.com",
            "new-secret-pass",
        )
        .unwrap();

        assert!(out.contains("args=bin/cairn user passwd --email owner@example.com"));
        assert!(out.contains("pw=new-secret-pass"));
        assert!(out.contains(&format!("env={}", data.display())));

        let _ = fs::remove_dir_all(&dir);
    }
}
