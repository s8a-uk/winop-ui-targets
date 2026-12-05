# Protocol 1

The contract between a test target and the tests. This file is its source of truth; every target implements it in its own
language (`shared/dotnet/TargetProtocol.cs` for the C# targets).

winop-mcp depends on it without compiling anything from this repository: `tests/WinOp.Scenarios/TargetHost.cs` reads
`target.json` and the state files, and `tests/mcp/mcp-tests.ps1` reads `winforms\target.json` and launches that target.
A change here must keep them working, and must be announced to winop-mcp.

## Discovery

`<targets root>\<name>\target.json`, next to what it runs:

```
{ "name", "kind": "standard" | "special", "framework",
  "command",          relative to the manifest's folder; a packaged app has "aumid" instead
  "args",
  "startupTimeoutMs",
  "ids",              standard name -> AutomationId, where they differ
  "skip" }            scenario -> reason it cannot hold for this framework
```

## Launch

```
command args... --state <path> --x <px> --y <px> [--mode <m> ...]
```

A packaged app gets a file name for `--state` and writes it in its LocalState folder.

Every argument is a `--name value` pair (`args` of target.json included); unknown names are ignored. When `--state`,
`--x` or `--y` is missing or invalid, or a name has no value, the target prints a usage line to stderr if it has one and
exits with code 2, without showing a window or a dialog.

## Duties

- Show the window at `--x` `--y` (physical px) without taking the foreground, and not TopMost (the special occluder excepted).
- PerMonitorV2 DPI awareness.
- Every 100 ms, when something changed, write the state file as `<path>.tmp` and rename it over `<path>` (UTF-8 without BOM).
- End the process with exit code 0 when the window gets WM_CLOSE (the tests kill it after 3 s).

`ready` is false (or the file is not written yet) until the window is visible at its final position and size and the
state and rects describe it; from then on it stays true. A test waits for `ready` before it looks at the window.

`focused` is the standard name of the part holding the keyboard focus only while the target's window is the active
window; otherwise it is "" (as Win32 GetFocus would answer), even if the framework remembers a focused control.

A rect is rounded edge by edge: left = round(x), top = round(y), right = round(x + w), bottom = round(y + h), then
w = right - left and h = bottom - top, so neighbouring rects never overlap or gap by rounding.

## State file

```
{ "protocol": 1, "target", "pid",
  "hwnd",             the top-level window
  "seq",              +1 per write
  "ready",
  "state": { "singleLine", "multiLine" (newlines as \n), "counter", "listTop", "slider" (0-100),
             "focused" (standard name or "") },
  "rects": { <standard name>: [x, y, w, h] in physical screen px, ..., "sliderThumb" }
           or null when the framework cannot tell }
```

## Standard screen

Every framework. Title `WinOp Test Target - <framework>`, client area 420x560 at 96 DPI. Top to bottom and in tab order:

| Standard name | Control |
|---|---|
| `singleLine` | label "Single line" |
| `multiLine` | label "Multi line", 4 rows, Enter is a newline, Tab moves on |
| `incrementButton` | "Increment", counter + 1 |
| `counterLabel` | "Count: &lt;n&gt;" |
| `itemList` | label "Items", Item 001 - Item 200, about 8 rows visible |
| `slider` | label "Value", horizontal 0-100, starts at 0 |

### Layout

The parts aim at the same rectangles in every framework, in 96-DPI px relative to the client area's top left, scaled by
DPI / 96 on other monitors. This is a target, not a rule to force: each framework uses its own natural layout and
styling and matches the table as far as that goes (a control may keep its framework's natural minimum height, for
example). The tests never assume these numbers: they read `rects`, which is each part's real outer box (border and
scroll bar included). Text is Segoe UI 9 pt (12 px at 96 DPI) where the framework lets the font be chosen.

| Part | x | y | w | h |
|---|---|---|---|---|
| label "Single line" | 10 | 10 | 200 | 20 |
| `singleLine` | 10 | 30 | 400 | 24 |
| label "Multi line" | 10 | 64 | 200 | 20 |
| `multiLine` | 10 | 84 | 400 | 72 |
| `incrementButton` | 10 | 166 | 120 | 30 |
| `counterLabel` | 10 | 206 | 200 | 20 |
| label "Items" | 10 | 236 | 200 | 20 |
| `itemList` | 10 | 256 | 400 | 140 |
| label "Value" | 10 | 406 | 200 | 20 |
| `slider` | 10 | 426 | 400 | 45 |

`sliderThumb` is wherever the framework draws the thumb inside `slider`. The space below y = 471 stays empty.

## Checking a target

`tools/check-targets.ps1 -Targets <targets root>` launches each built target and checks the rules above:

- the usage error: started without `--state`, `--x`, `--y`, it exits with code 2 within 10 s and shows no window;
- the window position and client size, that it does not take the foreground and is not TopMost;
- the state file: UTF-8 without BOM, `protocol` 1, `target` is the manifest's `name`, `pid` is the process that owns
  `hwnd` (a launcher may start another process), `hwnd` is top-level, `seq` is a positive integer that does not go
  backwards, every state key is present, `focused` is "" (the target is never the active window during the check), and
  a rect for every part;
- the parts through UI Automation, by AutomationId (unless `skip` has `uia`);
- that WM_CLOSE ends the process within 3 s, with exit code 0.

Differences from the layout table are reported as notes, not failures. It also saves a screenshot of each target's own
window (PrintWindow; nothing else on the screen is captured) and `report.json`, and exits with 1 when a target failed.

`-AllowMissingIds <name>,...` reports missing AutomationIds of the named targets as a note instead of a failure. It is
for a known gap that is tracked elsewhere and that the target cannot fix on its own (CI passes `javafx`: JavaFX assigns
its own numeric AutomationIds, and winop-mcp finds JavaFX elements by name), so the rest of the target stays checked;
unlike `skip`, it says nothing about the target itself and does not change `target.json`. The check notes when a listed
target no longer needs it.

## Release

A release publishes one `<name>.zip` per entry of `targets.json`, and `SHA256SUMS`. Every zip extracts into the targets
root: `<name>\` (win32.zip also holds `win32-qtclass\` and `win32-chromeclass\`). uwp.zip holds the unsigned package,
`Dependencies\` and `target.json`; the consumer signs and installs it. winop-mcp pins the zip names and their sha256.
