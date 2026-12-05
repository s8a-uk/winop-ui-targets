# Builds one Qt target into -Out: <Exe>.exe (Release, MSVC, CMake + Ninja), the Qt DLLs and plugins it needs (windeployqt),
# the MSVC runtime DLLs (app-local, so the folder runs without the VC++ redistributable), licenses\qt (qt-licenses.ps1)
# and target.json. Called by
# targets\qt\build.ps1 and targets\qtquick\build.ps1.
# Windows only: needs Visual Studio (or its Build Tools) with the C++ x64 tools and CMake (the VS developer shell is entered
# here), and Qt 6 for MSVC x64 at $env:QT_ROOT_DIR (set by tools\env.ps1 locally, by install-qt-action in CI).
param(
    [Parameter(Mandatory)][string]$Out,
    [Parameter(Mandatory)][string]$Project,     # the target's folder: CMakeLists.txt and target.json
    [Parameter(Mandatory)][string]$Exe,         # the CMake executable's name, e.g. QtTarget
    [string[]]$SkipPluginTypes = @('generic', 'networkinformation', 'tls'),
    [string[]]$DeployArgs = @()                 # more windeployqt arguments, e.g. --qmldir <dir>
)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if (-not $env:QT_ROOT_DIR -or -not (Test-Path "$env:QT_ROOT_DIR\bin\windeployqt.exe")) { throw 'QT_ROOT_DIR does not point at a Qt 6 install (bin\windeployqt.exe)' }
$qt = $env:QT_ROOT_DIR
. (Join-Path $PSScriptRoot '..\..\tools\vsdevshell.ps1') -Requires Microsoft.VisualStudio.Component.VC.CMake.Project

function Invoke-Tool([string]$tool) {
    & $tool @args
    if ($LASTEXITCODE) { throw "$(Split-Path $tool -Leaf) failed ($LASTEXITCODE)" }
}

New-Item -ItemType Directory -Force $Out | Out-Null
$obj = Join-Path ([IO.Path]::GetTempPath()) "$Exe-$PID"
try {
    Invoke-Tool cmake -S $Project -B $obj -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$qt"
    Invoke-Tool cmake --build $obj
    Copy-Item "$obj\$Exe.exe" $Out -Force
} finally { if (Test-Path $obj) { Remove-Item -Recurse -Force $obj } }

Invoke-Tool "$qt\bin\windeployqt.exe" --release --no-translations --no-system-d3d-compiler --no-system-dxc-compiler --no-opengl-sw `
    --no-compiler-runtime --skip-plugin-types ($SkipPluginTypes -join ',') @DeployArgs --qtpaths "$qt\bin\qtpaths.exe" "$Out\$Exe.exe"
# The MSVC runtime the exe and the Qt DLLs link against, deployed app-local
$crt = Get-ChildItem (Join-Path $env:VCToolsRedistDir 'x64') -Directory -Filter 'Microsoft.VC*.CRT' | Select-Object -First 1
if (-not $crt) { throw "no MSVC runtime under $env:VCToolsRedistDir" }
Copy-Item "$($crt.FullName)\*.dll" $Out -Force
Copy-Item (Join-Path $Project 'target.json') $Out -Force
# licenses\qt: the LGPL-3.0/GPL-3.0 texts and the attributions of the Qt files deployed (from Qt's SBOMs)
$qtVersion = & "$qt\bin\qtpaths.exe" --query QT_VERSION
if ($LASTEXITCODE -or -not $qtVersion) { throw 'qtpaths --query QT_VERSION failed' }
& (Join-Path $PSScriptRoot 'qt-licenses.ps1') -Out $Out -QtDir $qt -QtVersion "$qtVersion".Trim()
