<#
.SYNOPSIS
Builds the UI test targets into -Out, in the layout the tests read: <Out>\<output>\target.json next to what it runs.

.DESCRIPTION
Windows only. The targets, what each needs and the folders each writes are listed in targets.json; a target with
"enabled": false is built only when -Only names it. Before a target is built, each of its needs is checked (the table
below); a target whose needs are not met fails at once with what is missing. Each target is built by its own
targets\<name>\build.ps1 in a child PowerShell, so one target's build environment (the VS developer shell) does not leak
into the next; afterwards every one of its outputs must have a target.json, and gets licenses\ with this repository's
LICENSE (as winop-ui-targets-LICENSE.txt) and THIRD-PARTY-NOTICES.md. A failed target does not stop the others;
the script fails at the end with the list of failed targets.

What the needs mean (versions: global.json and toolchain.json; tools\setup.ps1 installs all but Visual Studio into
.tools\ and tools\env.ps1 sets PATH and the variables below for one session):
  dotnet   dotnet on PATH with an SDK that global.json accepts
  msvc     Visual Studio (or its Build Tools) with the C++ x64 tools (VC.Tools.x86.x64)
  mfc      ... and the C++ ATL/MFC component (VC.ATLMFC)
  uwp      ... and the UWP workload (Workload.Universal, or Workload.UniversalBuildTools in the Build Tools). Output is
           an unsigned package, not an exe
  flutter  Flutter (flutter) on PATH
  node     Node.js (npm) on PATH
  rust     Rust (cargo) on PATH, MSVC host
  jdk      a JDK with jpackage and the JavaFX jmods (Zulu jdk+fx) at $env:JAVA_HOME
  qt       Qt for MSVC at $env:QT_ROOT_DIR (windeployqt), and CMake in Visual Studio (VC.CMake.Project)
  swt      the SWT jar (win32 x86_64) at $env:SWT_JAR
  python   a Python with tkinter and PyInstaller at $env:WINOP_PYTHON
  msys2    MSYS2 at $env:MSYS2_ROOT with the UCRT64 packages of toolchain.json (GTK 4, gcc)

A release (.github/workflows/release.yml) zips each target's outputs as <name>.zip; every zip extracts into the targets
root (win32.zip holds win32\, win32-qtclass\ and win32-chromeclass\).

.PARAMETER Out
The targets root to write. Each target writes <Out>\<output>\ for each of its outputs.

.PARAMETER Only
Comma-separated target names to build (default: every enabled target).

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1 -Out out

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1 -Out out -Only win32,winforms
#>
param([Parameter(Mandatory)][string]$Out, [string[]]$Only)
$ErrorActionPreference = 'Stop'
$targets = @((Get-Content (Join-Path $PSScriptRoot 'targets.json') -Raw | ConvertFrom-Json).targets)
$all = @($targets | ForEach-Object name)
$enabled = @($targets | Where-Object { $_.enabled -ne $false } | ForEach-Object name)
# -File passes "a,b" as one string, so split here. -Only may name a disabled target
$names = if ($Only) { @($Only -split ',' | ForEach-Object Trim | Where-Object { $_ }) } else { $enabled }
$unknown = @($names | Where-Object { $_ -notin $all })
if ($unknown.Count) { throw "unknown target(s): $($unknown -join ', '). Known: $($all -join ', ')" }
if (-not $names.Count) { Write-Host 'no enabled targets in targets.json: nothing to build'; exit 0 }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)

# Each need: a check that returns $null when met, else what is missing
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
function Test-Vs([string[]]$ids) {
    if (-not (Test-Path $vswhere)) { return 'Visual Studio (or its Build Tools) is not installed: no vswhere.exe' }
    $ids = @('Microsoft.VisualStudio.Component.VC.Tools.x86.x64') + $ids
    if (& $vswhere -latest -products * -requires $ids -property installationPath) { return $null }
    "no Visual Studio instance has $($ids -join ' + ')"
}
function Test-Command($name, $what) { if (Get-Command $name -ErrorAction SilentlyContinue) { $null } else { "$what ($name) is not on PATH" } }
function Test-EnvFile($var, $rel, $what) {
    $dir = [Environment]::GetEnvironmentVariable($var)
    if (-not $dir) { return "`$env:$var is not set ($what)" }
    $f = if ($rel) { Join-Path $dir $rel } else { $dir }
    if (Test-Path -LiteralPath $f -PathType Leaf) { $null } else { "$f not found (`$env:${var}: $what)" }
}
$checks = @{
    dotnet  = {
        if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { return 'dotnet is not on PATH' }
        # dotnet --version resolves the SDK through global.json (in the repository root) and fails when none matches
        $ErrorActionPreference = 'Continue'   # its stderr must not stop this script (Windows PowerShell wraps it as errors)
        Push-Location $PSScriptRoot
        try { & dotnet --version 2>&1 | Out-Null; $code = $LASTEXITCODE } finally { Pop-Location }
        if (-not $code) { return $null }
        $sdk = (Get-Content (Join-Path $PSScriptRoot 'global.json') -Raw | ConvertFrom-Json).sdk
        $have = @(& dotnet --list-sdks 2>&1 | ForEach-Object { "$_".Split(' ')[0] })
        "no .NET SDK matching global.json ($($sdk.version), rollForward $($sdk.rollForward)); installed: $(if ($have) { $have -join ', ' } else { 'none' })"
    }
    msvc    = { Test-Vs @() }
    mfc     = { Test-Vs @('Microsoft.VisualStudio.Component.VC.ATLMFC') }
    uwp     = {
        $a = Test-Vs @('Microsoft.VisualStudio.Workload.Universal')
        if ($a) { $b = Test-Vs @('Microsoft.VisualStudio.Workload.UniversalBuildTools'); if ($b) { "$a; $b" } }
    }
    flutter = { Test-Command flutter 'Flutter' }
    node    = { Test-Command npm 'Node.js' }
    rust    = { Test-Command cargo 'Rust' }
    jdk     = { Test-EnvFile JAVA_HOME 'bin\jpackage.exe' 'a JDK with jpackage and the JavaFX jmods' }
    qt      = {
        $q = Test-EnvFile QT_ROOT_DIR 'bin\windeployqt.exe' 'Qt for MSVC'
        $c = Test-Vs @('Microsoft.VisualStudio.Component.VC.CMake.Project')
        @($q, $c | Where-Object { $_ }) -join '; '
    }
    swt     = { Test-EnvFile SWT_JAR $null 'the SWT jar' }
    python  = { Test-EnvFile WINOP_PYTHON $null 'a Python with tkinter and PyInstaller' }
    msys2   = { Test-EnvFile MSYS2_ROOT 'usr\bin\bash.exe' 'MSYS2 with the UCRT64 GTK 4 packages' }
}
$unchecked = @($targets | ForEach-Object needs | Where-Object { -not $checks.ContainsKey($_) } | Select-Object -Unique)
if ($unchecked.Count) { throw "targets.json has needs without a check in build.ps1: $($unchecked -join ', ')" }
$met = @{}   # each need is checked once

$failed = @()
foreach ($n in $names) {
    Write-Host "=== $n"
    $t = $targets | Where-Object name -eq $n
    $missing = @(foreach ($need in @($t.needs)) {
        if (-not $met.ContainsKey($need)) { $met[$need] = (& $checks[$need]) }
        if ($met[$need]) { "${need}: $($met[$need])" }
    })
    if ($missing.Count) {
        $missing | ForEach-Object { Write-Host "  missing $_" }
        Write-Host "=== $n failed: needs not met (tools\setup.ps1 and tools\env.ps1 provide all but Visual Studio)"
        $failed += $n; continue
    }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "targets\$n\build.ps1") -Out (Join-Path $Out $n)
    if ($LASTEXITCODE) { Write-Host "=== $n failed ($LASTEXITCODE)"; $failed += $n; continue }
    $noManifest = @($t.outputs | Where-Object { -not (Test-Path (Join-Path $Out "$_\target.json")) })
    if ($noManifest.Count) { Write-Host "=== $n failed: no target.json in $($noManifest -join ', ')"; $failed += $n; continue }
    # Every output carries this repository's license and THIRD-PARTY-NOTICES.md in its licenses\ (next to what the
    # target's own build put there: the licenses of what it bundles)
    foreach ($o in $t.outputs) {
        $lic = Join-Path $Out "$o\licenses"
        New-Item -ItemType Directory -Force $lic | Out-Null
        Copy-Item (Join-Path $PSScriptRoot 'LICENSE') (Join-Path $lic 'winop-ui-targets-LICENSE.txt') -Force
        Copy-Item (Join-Path $PSScriptRoot 'THIRD-PARTY-NOTICES.md') $lic -Force
    }
}
if ($failed.Count) { throw "failed: $($failed -join ', ')" }
Write-Host "built: $($names -join ', ') -> $Out"
