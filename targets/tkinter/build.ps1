# Builds the tkinter target into -Out: PyInstaller's onedir output (TkinterTarget.exe and _internal\ with the Python
# runtime and Tcl/Tk 9.0), licenses\ and target.json. The tree runs without a Python installation.
# Windows only: needs $env:WINOP_PYTHON, a Python with tkinter and PyInstaller at the versions toolchain.json pins
# ("python") (tools\env.ps1 locally, the setup action in CI). PyInstaller's work and spec folders go under the system temp folder and are removed afterwards.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\tkinter\build.ps1 -Out <targets root>\tkinter
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if (-not $env:WINOP_PYTHON) { throw 'WINOP_PYTHON is not set (tools\env.ps1 sets it): a python.exe with PyInstaller' }
if (-not (Test-Path $env:WINOP_PYTHON)) { throw "WINOP_PYTHON not found: $env:WINOP_PYTHON" }
& $env:WINOP_PYTHON -c 'import tkinter, PyInstaller'
if ($LASTEXITCODE) { throw "$env:WINOP_PYTHON lacks tkinter or PyInstaller" }

$name = 'TkinterTarget'
$work = Join-Path ([IO.Path]::GetTempPath()) "tkinter-target-$PID"
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null
try {
    $env:PYTHONHASHSEED = '0' # reproducible bytecode
    # The default PyInstaller manifest is kept: it declares no DPI awareness, so main.py's
    # SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2) takes effect
    & $env:WINOP_PYTHON -m PyInstaller --noconfirm --clean --log-level WARN --onedir --windowed --name $name `
        --distpath "$work\dist" --workpath "$work\build" --specpath "$work\spec" (Join-Path $PSScriptRoot 'main.py')
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    if (-not (Test-Path "$work\dist\$name\$name.exe")) { throw "PyInstaller produced no $name.exe" }
    New-Item -ItemType Directory -Force $Out | Out-Null
    foreach ($d in "$name.exe", '_internal') { if (Test-Path "$Out\$d") { Remove-Item -Recurse -Force "$Out\$d" } }
    Copy-Item "$work\dist\$name\*" $Out -Recurse -Force
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out

# licenses\: Python's LICENSE.txt and the Tcl/Tk license.terms from the Python installation, PyInstaller's COPYING.txt
# (GPL-2.0-or-later with its bootloader exception), and, from licenses\ here, the license files of the libraries this
# Python build links (OpenSSL, libffi, zlib, bzip2, xz, zstd, mpdecimal), which its installation does not carry
$lic = Join-Path $Out 'licenses'
if (Test-Path $lic) { Remove-Item -Recurse -Force $lic }
New-Item -ItemType Directory -Force $lic | Out-Null
# (single quotes only: Windows PowerShell passes double quotes in a native argument unescaped)
$find = @'
import sys, glob, os, importlib.metadata as m
d = m.distribution('pyinstaller')
print(os.path.join(sys.base_prefix, 'LICENSE.txt'))
print((sorted(glob.glob(os.path.join(sys.base_prefix, 'tcl', '**', 'license.terms'), recursive=True)) + [str()])[0])
print(next((str(d.locate_file(f)) for f in d.files if f.name.upper().startswith('COPYING')), str()))
'@
$python, $tcl, $pyinstaller = @(& $env:WINOP_PYTHON -c $find)
if ($LASTEXITCODE) { throw 'locating the license files failed' }
foreach ($f in @{ From = $python; To = 'Python-LICENSE.txt' }, @{ From = $tcl; To = 'Tcl-Tk-license.terms' }, @{ From = $pyinstaller; To = 'PyInstaller-COPYING.txt' }) {
    if (-not $f.From -or -not (Test-Path -PathType Leaf $f.From)) { throw "license file for $($f.To) not found ($($f.From))" }
    Copy-Item $f.From (Join-Path $lic $f.To)
}
Copy-Item (Join-Path $PSScriptRoot 'licenses\*') $lic
