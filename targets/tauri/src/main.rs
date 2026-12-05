// The standard screen of the WinOp test targets (protocol 1: PROTOCOL.md) in Tauri 2: shared/web (embedded at build time
// as the frontendDist of tauri.conf.json) in WebView2. Command line: --state <path> --x <px> --y <px> [--name value ...].
// The page reports its state and its rects (physical px relative to the client area) through
// window.__TAURI__.core.invoke('report') (app.withGlobalTauri); this process adds the client area's screen origin and
// writes the state file every 100 ms when it changed, from the first report on (so "ready" means the page is loaded, and
// the window was placed and sized before that in setup).
//
// Window: tao (Tauri's windowing) makes the process PerMonitorV2 aware when the event loop is created
// (SetProcessDpiAwarenessContext), and app.manifest declares it too. The window is created visible with focused(false):
// tao then shows it with SW_SHOWNOACTIVATE. A window created hidden and shown later with show() would get SW_SHOW and
// take the foreground, and showing it with a Win32 ShowWindow call behind tao's back would leave tao believing it hidden
// (tao hides such a window on its next style update, e.g. on WM_DPICHANGED). It stays activatable by a click.
#![windows_subsystem = "windows"]

use serde_json::{Map, Value, json};
use std::path::PathBuf;
use std::sync::Mutex;
use std::time::Duration;
use tauri::{LogicalSize, Manager, PhysicalPosition, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

const TITLE: &str = "WinOp Test Target - Tauri";
const USAGE: &str = "usage: --state <path> --x <px> --y <px> [--name value ...]";

struct Args {
    state: PathBuf,
    x: i32,
    y: i32,
}

// Every argument is a "--name value" pair; unknown names are ignored. A name without a value (the last argument, or
// followed by another "--name") or an argument in a name's place that is not "--name" is a usage error, as in
// shared/dotnet. A value may be negative ("-5")
fn parse_args() -> Option<Args> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if a.len() % 2 != 0 {
        return None;
    }
    let (mut state, mut x, mut y) = (None, None, None);
    for p in a.chunks(2) {
        if p[1].starts_with("--") {
            return None;
        }
        match p[0].strip_prefix("--").filter(|n| !n.is_empty())? {
            "state" => state = Some(std::path::absolute(&p[1]).ok()?),
            "x" => x = Some(p[1].parse().ok()?),
            "y" => y = Some(p[1].parse().ok()?),
            _ => {}
        }
    }
    Some(Args { state: state?, x: x?, y: y? })
}

// The page's last report: { state, rects, dpr }
#[derive(Default)]
struct Report(Mutex<Option<Value>>);

#[tauri::command]
fn report(m: Value, last: tauri::State<'_, Report>) {
    *last.0.lock().unwrap() = Some(m);
}

// Writes the state file when something changed: <path>.tmp, then rename over <path> (MoveFileEx with
// MOVEFILE_REPLACE_EXISTING), UTF-8 without BOM
struct StateFile {
    path: PathBuf,
    tmp: PathBuf,
    hwnd: isize,
    last: String,
    seq: u64,
}

impl StateFile {
    fn update(&mut self, win: &WebviewWindow, r: &Value) {
        // The page fills the client area: its origin in physical screen px (ClientToScreen)
        let Ok(o) = win.inner_position() else { return }; // the window is gone
        let px = |v: &Value| v.as_i64().unwrap_or(0);
        let mut rects = Map::new();
        if let Some(m) = r["rects"].as_object() {
            for (n, v) in m {
                let Some(v) = v.as_array().filter(|v| v.len() == 4) else { continue };
                rects.insert(n.clone(), json!([o.x as i64 + px(&v[0]), o.y as i64 + px(&v[1]), px(&v[2]), px(&v[3])]));
            }
        }
        let body = json!({ "ready": true, "state": r["state"], "rects": rects }).to_string();
        if body == self.last {
            return;
        }
        let text = format!(
            "{{\"protocol\":1,\"target\":\"tauri\",\"pid\":{},\"hwnd\":{},\"seq\":{},{}",
            std::process::id(), self.hwnd, self.seq + 1, &body[1..]
        );
        if std::fs::write(&self.tmp, text).and_then(|_| std::fs::rename(&self.tmp, &self.path)).is_err() {
            return; // a reader holds it; retried on the next tick
        }
        self.last = body;
        self.seq += 1;
    }
}

fn main() {
    let Some(args) = parse_args() else {
        eprintln!("{USAGE}");
        std::process::exit(2);
    };
    tauri::Builder::default()
        .manage(Report::default())
        .invoke_handler(tauri::generate_handler![report])
        .setup(move |app| {
            // --x --y are physical px for the window's top-left; the builder takes logical px, converted with the scale
            // of the monitor holding the point. set_position then places it exactly (before the first paint), and
            // set_size makes the client area 420x560 DIP at the window's final scale
            let scale = app.monitor_from_point(args.x as f64, args.y as f64).ok().flatten().map_or(1.0, |m| m.scale_factor());
            let built = WebviewWindowBuilder::new(app, "main", WebviewUrl::App("index.html".into()))
                .title(TITLE)
                .inner_size(420.0, 560.0)
                .position(args.x as f64 / scale, args.y as f64 / scale)
                .decorations(true)
                .always_on_top(false)
                .focused(false)
                .visible(true)
                // One user data folder under %TEMP% for every instance, like the webview2 target (not the default under
                // %LOCALAPPDATA%\<identifier>). Instances with the same folder and options share one browser process.
                .data_directory(std::env::temp_dir().join("winop-tauri-target"))
                // wry's default arguments, plus: occlusion by another window must not throttle the page's timers (the
                // background_throttling setting is not implemented for WebView2)
                .additional_browser_args(
                    "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection,CalculateNativeWinOcclusion",
                )
                .build();
            // No WebView2 Runtime or a failed start: end without a dialog, exit code 1
            let Ok(win) = built else { std::process::exit(1) };
            win.set_position(PhysicalPosition::new(args.x, args.y))?;
            win.set_size(LogicalSize::new(420.0, 560.0))?;

            let mut tmp = args.state.clone().into_os_string();
            tmp.push(".tmp");
            let mut file = StateFile {
                tmp: tmp.into(),
                path: args.state.clone(),
                hwnd: win.hwnd()?.0 as isize,
                last: String::new(),
                seq: 0,
            };
            let handle = app.handle().clone();
            std::thread::spawn(move || {
                loop {
                    std::thread::sleep(Duration::from_millis(100));
                    let r = handle.state::<Report>().0.lock().unwrap().clone();
                    if let Some(r) = r {
                        file.update(&win, &r);
                    }
                }
            });
            Ok(())
        })
        // WM_CLOSE closes the window; with the last window closed the app exits
        .run(tauri::generate_context!())
        .expect("error while running the Tauri application");
}
