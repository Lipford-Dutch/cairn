//! Drives the app's own window through a button that asks, on the systems
//! where a person would press it: the question must show, "no" must change
//! nothing and "yes" must act. The window on macOS once showed no question at
//! all, and nothing in CI opened a window to notice.
//!
//! Only in a build with the `window-check` feature, which scripts/
//! desktop-window-check.sh makes and runs. A shipped app has none of this: the
//! release looks for MARKER in it. It uses the data folder of whoever runs it,
//! so it stops if someone is already set up there.

use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Manager};

/// In every line this prints, and so in every binary that can run it.
const MARKER: &str = "cairn-window-check";
const SERVER_START: Duration = Duration::from_secs(240);
const STEP: Duration = Duration::from_secs(45);
const POLL: Duration = Duration::from_millis(250);

const QUESTION: &str = "Delete this note? This cannot be undone.";
const TOKEN_QUESTION: &str = "Rotate Script? Its current token stops working right away.";

pub fn start(handle: AppHandle) {
    thread::spawn(move || {
        let code = match run(&handle) {
            Ok(()) => {
                println!("{MARKER}: PASS");
                0
            }
            Err(what) => {
                println!("{MARKER}: FAIL: {what}");
                println!("{MARKER}: the page: {}", page(&handle));
                1
            }
        };
        handle.exit(code);
    });
}

/// Where the window is, for the log.
fn page(handle: &AppHandle) -> String {
    let js = "[location.href, document.readyState, typeof window.Turbo, \
              document.body && document.body.innerText.slice(0, 1500)].join(' | ')";
    eval(handle, js)
        .unwrap_or_else(|| "it does not answer; a box of the window's own may be open".into())
}

/// What a script in the page gives, as JSON; None when the page is stuck.
fn eval(handle: &AppHandle, js: &str) -> Option<String> {
    let window = handle.get_webview_window("main")?;
    let (tx, rx) = mpsc::channel();
    window
        .eval_with_callback(js, move |answer| {
            let _ = tx.send(answer);
        })
        .ok()?;
    rx.recv_timeout(Duration::from_secs(5)).ok()
}

fn holds(handle: &AppHandle, condition: &str) -> bool {
    let js =
        format!("(() => {{ try {{ return Boolean({condition}) }} catch {{ return false }} }})()");
    eval(handle, &js).as_deref() == Some("true")
}

fn wait_for(
    handle: &AppHandle,
    what: &str,
    condition: &str,
    limit: Duration,
) -> Result<(), String> {
    let deadline = Instant::now() + limit;
    let mut tell = Instant::now() + Duration::from_secs(20);
    while Instant::now() < deadline {
        if holds(handle, condition) {
            println!("{MARKER}: {what}");
            return Ok(());
        }
        if Instant::now() > tell {
            tell += Duration::from_secs(20);
            println!("{MARKER}: still waiting; the page: {}", page(handle));
        }
        thread::sleep(POLL);
    }
    Err(format!("not seen in {} seconds: {what}", limit.as_secs()))
}

/// Runs a script once. It must find what it presses.
fn act(handle: &AppHandle, what: &str, script: &str) -> Result<(), String> {
    let js = format!("(() => {{ try {{ {script}; return true }} catch {{ return false }} }})()");
    match eval(handle, &js).as_deref() {
        Some("true") => {
            println!("{MARKER}: {what}");
            Ok(())
        }
        Some(_) => Err(format!("could not: {what}")),
        None => Err(format!("the page stopped answering: {what}")),
    }
}

/// Opens a page anew, so what it shows is what the server has.
fn open(handle: &AppHandle, path: &str, shows: &str) -> Result<(), String> {
    act(
        handle,
        &format!("opening {path}"),
        &format!("window.left = true; location.assign('{path}')"),
    )?;
    wait_for(
        handle,
        &format!("{path} is open"),
        &format!("!window.left && location.pathname === '{path}' && document.readyState === 'complete' && window.Turbo && ({shows})"),
        STEP,
    )
}

fn asks(handle: &AppHandle, question: &str) -> Result<(), String> {
    wait_for(
        handle,
        &format!("the window shows the question: {question}"),
        &format!(
            "(() => {{ const d = document.querySelector('#confirm-dialog'); \
             return d.matches(':modal') && d.getBoundingClientRect().height > 40 && \
             d.querySelector('.confirm-dialog__question').textContent === '{question}' && \
             document.activeElement.textContent === 'Cancel' && \
             !d.querySelector('[data-confirm-yes]').disabled }})()"
        ),
        STEP,
    )
}

fn say(handle: &AppHandle, yes: bool) -> Result<(), String> {
    let (word, button) = if yes {
        ("yes", "[data-confirm-yes]")
    } else {
        ("no", "button:not([data-confirm-yes])")
    };
    act(
        handle,
        &format!("saying {word}"),
        &format!("document.querySelector('#confirm-dialog {button}').click()"),
    )
}

/// After a no: the question is gone, and what a yes would have sent has had
/// time to be sent.
fn nothing_sent(handle: &AppHandle) -> Result<(), String> {
    wait_for(
        handle,
        "the question is gone",
        "!document.querySelector('#confirm-dialog')",
        STEP,
    )?;
    thread::sleep(Duration::from_secs(3));
    Ok(())
}

fn run(handle: &AppHandle) -> Result<(), String> {
    println!("{MARKER}: waiting for the app's own server and its first page");
    wait_for(
        handle,
        "the window shows Cairn, not set up yet",
        "location.pathname === '/setup/new' && document.readyState === 'complete' && window.Turbo",
        SERVER_START,
    )?;
    act(
        handle,
        "setting up the owner",
        "const f = document.querySelector('form[action=\"/setup\"]'); \
         for (const i of f.querySelectorAll('input')) { \
           if (i.type === 'password') i.value = 'window-check-1'; \
           else if (i.type === 'email') i.value = 'check@example.com'; \
           else if (i.type === 'text') i.value = 'Window Check'; \
         } f.requestSubmit(f.querySelector('[type=submit]'))",
    )?;
    wait_for(
        handle,
        "signed in",
        "document.querySelector(\"summary[aria-label='Account']\")",
        STEP,
    )?;

    // A button Turbo sends.
    open(
        handle,
        "/my/notes/new",
        "document.querySelector('.personal-note-form')",
    )?;
    act(
        handle,
        "writing a note",
        "document.querySelector('#personal_note_title').value = 'Kept until yes'; \
         const f = document.querySelector('.personal-note-form'); f.requestSubmit(f.querySelector('[type=submit]'))",
    )?;
    const DELETE: &str =
        "document.querySelector(\"form[data-turbo-confirm] button.menu__item--danger\")";
    const NOTE: &str = "document.querySelector('h1').textContent.includes('Kept until yes')";
    wait_for(
        handle,
        "the note is saved",
        &format!("{NOTE} && {DELETE}"),
        STEP,
    )?;

    act(handle, "pressing Delete", &format!("{DELETE}.click()"))?;
    asks(handle, QUESTION)?;
    say(handle, false)?;
    nothing_sent(handle)?;
    open(
        handle,
        "/my/notes",
        "document.querySelector('#personal-notes').textContent.includes('Kept until yes')",
    )?;
    act(
        handle,
        "opening the note",
        "document.querySelector('#personal-notes a.item-title').click()",
    )?;
    wait_for(
        handle,
        "the note is still there after no",
        &format!("{NOTE} && {DELETE}"),
        STEP,
    )?;

    act(handle, "pressing Delete", &format!("{DELETE}.click()"))?;
    asks(handle, QUESTION)?;
    say(handle, true)?;
    wait_for(
        handle,
        "the note is deleted after yes",
        "location.pathname === '/my/notes' && document.body.innerText.includes('No notes yet.')",
        STEP,
    )?;

    // A button the browser sends by itself.
    const ROTATE: &str = "document.querySelector(\"form[action$='/rotate'] button\")";
    open(
        handle,
        "/agents",
        "document.querySelector('#access-token-form')",
    )?;
    act(
        handle,
        "making a token",
        "document.querySelector('#access_token_name').value = 'Script'; \
         const f = document.querySelector('#access-token-form'); f.requestSubmit(f.querySelector('[type=submit]'))",
    )?;
    wait_for(
        handle,
        "the token is made",
        "location.pathname === '/access_tokens' && document.readyState === 'complete'",
        STEP,
    )?;
    open(handle, "/agents", ROTATE)?;
    act(
        handle,
        "pressing Rotate token",
        &format!("{ROTATE}.click()"),
    )?;
    asks(handle, TOKEN_QUESTION)?;
    say(handle, false)?;
    nothing_sent(handle)?;
    wait_for(
        handle,
        "the token is not rotated after no",
        &format!("location.pathname === '/agents' && {ROTATE}"),
        STEP,
    )?;
    act(
        handle,
        "pressing Rotate token",
        &format!("{ROTATE}.click()"),
    )?;
    asks(handle, TOKEN_QUESTION)?;
    say(handle, true)?;
    wait_for(
        handle,
        "the token is rotated after yes",
        "/access_tokens\\/\\d+\\/rotate$/.test(location.pathname) && document.title.includes('rotated')",
        STEP,
    )
}
