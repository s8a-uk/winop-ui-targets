# Builds the Electron target into -Out: Electron's prebuilt dist with electron.exe renamed to WinOpElectronTarget.exe, the
# app (main.js, preload.js, package.json and shared\web as web\) in resources\app, and target.json. Windows only: needs
# Node.js (npm) on PATH. `npm ci` installs the electron package of package-lock.json; since Electron 4x it has no install
# script, so its install.js is run here to download and unpack the dist (checked against the package's checksums.json).
# Download cache: %electron_config_cache% (tools\env.ps1 points it into .tools\), else @electron/get's default.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\electron\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
Push-Location $PSScriptRoot
try {
    npm ci --no-audit --no-fund
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    node (Join-Path $PSScriptRoot 'node_modules\electron\install.js')
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
} finally { Pop-Location }
$dist = Join-Path $PSScriptRoot 'node_modules\electron\dist'
if (-not (Test-Path (Join-Path $dist 'electron.exe'))) { throw "no electron.exe in $dist" }

# A clean folder: a previous build's app or exe must not survive
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force $Out | Out-Null
Copy-Item (Join-Path $dist '*') $Out -Recurse -Force
Rename-Item (Join-Path $Out 'electron.exe') 'WinOpElectronTarget.exe'
Remove-Item (Join-Path $Out 'resources\default_app.asar') -ErrorAction SilentlyContinue # Electron's demo app
$app = Join-Path $Out 'resources\app'
New-Item -ItemType Directory -Force $app | Out-Null
foreach ($f in 'package.json', 'main.js', 'preload.js') { Copy-Item (Join-Path $PSScriptRoot $f) $app }
Copy-Item (Join-Path $PSScriptRoot '..\..\shared\web') (Join-Path $app 'web') -Recurse
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out
