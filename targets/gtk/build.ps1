# Builds the GTK 4 target into -Out: bin\GtkTarget.exe with every DLL it loads, lib\ (gdk-pixbuf loaders), share\
# (GSettings schemas, icon themes, licenses: share\licenses\PACKAGES.txt) and target.json. The tree is relocatable and runs without MSYS2.
# Windows only: needs MSYS2 at $env:MSYS2_ROOT (tools\env.ps1 locally, setup-msys2 in CI) with the UCRT64 packages
# gtk4, gcc, pkgconf and ntldd (toolchain.json). MSYS2 is not put on PATH: build.sh runs in a UCRT64 login shell.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\gtk\build.ps1 -Out <targets root>\gtk
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if (-not $env:MSYS2_ROOT) { throw 'MSYS2_ROOT is not set (tools\env.ps1 sets it)' }
$bash = Join-Path $env:MSYS2_ROOT 'usr\bin\bash.exe'
if (-not (Test-Path $bash)) { throw "no MSYS2 in $env:MSYS2_ROOT ($bash not found)" }

$work = Join-Path ([IO.Path]::GetTempPath()) "gtk-target-$PID"
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null
$env:MSYSTEM = 'UCRT64'
$env:CHERE_INVOKING = '1' # the login shell stays in the current folder (this one)
$env:WINOP_GTK_WORK = $work
Push-Location $PSScriptRoot
try {
    # igncr: tolerates a CRLF checkout of build.sh
    & $bash -lc 'exec bash -o igncr ./build.sh'
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    New-Item -ItemType Directory -Force $Out | Out-Null
    foreach ($d in 'bin', 'lib', 'share') { if (Test-Path "$Out\$d") { Remove-Item -Recurse -Force "$Out\$d" } }
    Copy-Item "$work\stage\*" $Out -Recurse -Force
} finally {
    Pop-Location
    Remove-Item -Recurse -Force $work
}
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out
