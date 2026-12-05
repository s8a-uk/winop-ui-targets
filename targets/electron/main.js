// The standard screen of the WinOp test targets (protocol 1: PROTOCOL.md) in Electron: the main process.
// Command line: --state <path> --x <px> --y <px>. The page (shared/web, copied to web\) reports its state and its rects in
// physical px relative to the client area through preload.js; this process adds the client area's screen origin and
// writes the state file.
'use strict';
const { app, BrowserWindow, Menu, ipcMain, screen } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');

const TITLE = 'WinOp Test Target - Electron';

// Every argument is a "--name value" pair; unknown names are ignored. A name without a value (the last argument, or
// followed by another "--name") or an argument in a name's place that is not "--name" is a usage error, as in
// shared/dotnet. A value may be negative ("-5"). Run as `electron <folder>` (process.defaultApp), argv[1] is the app folder
function parseArgs(argv) {
  const a = argv.slice(process.defaultApp ? 2 : 1);
  if (a.length % 2) return null;
  const d = {};
  for (let i = 0; i < a.length; i += 2) {
    const m = /^--(.+)$/.exec(a[i]);
    if (!m || a[i + 1].startsWith('--')) return null;
    d[m[1]] = a[i + 1];
  }
  const int = s => (/^-?\d+$/.test(s ?? '') ? Number(s) : NaN);
  if (!d.state || Number.isNaN(int(d.x)) || Number.isNaN(int(d.y))) return null;
  return { state: path.resolve(d.state), x: int(d.x), y: int(d.y) };
}

const args = parseArgs(process.argv);
if (!args) {
  console.error('usage: --state <path> --x <px> --y <px> [--name value ...]');
  app.exit(2);
  return;
}

// A Chromium profile per process under %TEMP% (never %APPDATA%): concurrent instances must not share one.
// Profiles of processes that are gone are removed at startup
const profiles = path.join(os.tmpdir(), 'winop-electron-target');
try {
  for (const n of fs.readdirSync(profiles)) {
    const p = Number(n);
    if (!(p > 0) || p === process.pid) continue;
    try { process.kill(p, 0); } catch (e) {
      if (e.code === 'ESRCH') fs.rmSync(path.join(profiles, n), { recursive: true, force: true });
    }
  }
} catch { /* no profiles yet */ }
app.setPath('userData', path.join(profiles, String(process.pid)));
// Occlusion by another window must not throttle the page's timers
app.commandLine.appendSwitch('disable-features', 'CalculateNativeWinOcclusion');
Menu.setApplicationMenu(null);

let win = null, hwnd = '0', report = null, last = '', seq = 0;

ipcMain.on('winop-report', (e, m) => { if (win && e.sender === win.webContents) report = m; });

// Writes when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM. ready=true once the window is
// shown (at its final place and size) and the page has reported
function write() {
  if (!win || win.isDestroyed() || !win.isVisible() || !report) return;
  const origin = screen.dipToScreenRect(win, win.getContentBounds()); // the page fills the client area
  const rects = {};
  for (const [n, r] of Object.entries(report.rects)) rects[n] = [origin.x + r[0], origin.y + r[1], r[2], r[3]];
  const body = JSON.stringify({ ready: true, state: report.state, rects });
  if (body === last) return;
  const text = `{"protocol":1,"target":"electron","pid":${process.pid},"hwnd":${hwnd},"seq":${seq + 1},${body.slice(1)}`;
  try {
    fs.writeFileSync(args.state + '.tmp', text, 'utf8');
    fs.renameSync(args.state + '.tmp', args.state); // MoveFileEx with MOVEFILE_REPLACE_EXISTING
  } catch {
    return; // a reader holds it; retried on the next tick
  }
  last = body;
  seq++;
}

app.whenReady().then(() => {
  app.setAccessibilitySupportEnabled(true); // the full UIA tree from the start
  // --x --y are physical px for the window's top-left; Electron places windows in integer DIP only, so this is the
  // nearest DIP point. Limitation: at a fractional scale (125 %, 175 %, ...) not every physical px is reachable, and the
  // window and the client origin (converted back from DIP) may be off by up to 1 px. The client area is 420x560 DIP
  const at = screen.screenToDipPoint({ x: args.x, y: args.y });
  win = new BrowserWindow({
    x: Math.round(at.x), y: Math.round(at.y), width: 420, height: 560, useContentSize: true,
    title: TITLE, show: false, backgroundColor: '#f0f0f0',
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true, sandbox: true, nodeIntegration: false,
      backgroundThrottling: false, spellcheck: false,
    },
  });
  hwnd = win.getNativeWindowHandle().readBigUInt64LE(0).toString();
  win.on('page-title-updated', e => e.preventDefault()); // keep TITLE, not the page's <title>
  // show:false + showInactive(): SW_SHOWNOACTIVATE, the user's typing must not go to a test window
  win.once('ready-to-show', () => win.showInactive());
  win.on('closed', () => { win = null; });
  win.loadFile(path.join(__dirname, 'web', 'index.html'));
  setInterval(write, 100);
});

// WM_CLOSE closes the window; the process ends with it
app.on('window-all-closed', () => app.quit());
