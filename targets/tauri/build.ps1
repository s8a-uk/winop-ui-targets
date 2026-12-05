# Builds the Tauri target into -Out: WinOpTauriTarget.exe (shared\web embedded by tauri-build and generate_context!,
# WebView2Loader linked statically by webview2-com-sys, no DLLs next to it), licenses\ (crate-licenses.ps1 and the
# WebView2 SDK license) and target.json. A plain `cargo build --release`
# (no Tauri CLI, no bundler). Windows only: needs Rust (cargo, MSVC host) on PATH and Visual Studio (or its Build Tools)
# with the C++ x64 tools for link.exe; the VS developer shell is entered here. Running it needs the WebView2 Runtime
# (Evergreen), which Windows 11 ships; building does not. Cargo's target dir: %CARGO_TARGET_DIR% if set, else
# targets\tauri\target (ignored by git).
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\tauri\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
. (Join-Path $PSScriptRoot '..\..\tools\vsdevshell.ps1')

$target = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $PSScriptRoot 'target' }
cargo build --release --locked --manifest-path (Join-Path $PSScriptRoot 'Cargo.toml') --target-dir $target
if ($LASTEXITCODE) { exit $LASTEXITCODE }

# A clean folder: a previous build's files must not survive
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force $Out | Out-Null
Copy-Item (Join-Path $target 'release\WinOpTauriTarget.exe') $Out
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out
# licenses\: the crates' and the Rust standard library's licenses, and the WebView2 SDK's (its WebView2LoaderStatic.lib,
# shipped in webview2-com-sys, is linked in)
& (Join-Path $PSScriptRoot 'crate-licenses.ps1') -Out (Join-Path $Out 'licenses')
Copy-Item (Join-Path $PSScriptRoot 'WebView2-SDK-LICENSE.txt') (Join-Path $Out 'licenses')
