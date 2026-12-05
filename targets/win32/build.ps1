# Builds Win32Target.exe into -Out (MSVC cl, static CRT, app.manifest embedded) with target.json, and writes win32-qtclass
# and win32-chromeclass next to -Out: only a target.json each, made from target.json here, that runs ..\win32\Win32Target.exe
# with another window class (--class) and its own name (--target).
# Windows only: needs Visual Studio (or its Build Tools) with the C++ x64 tools; the VS developer shell is entered here.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\win32\build.ps1 -Out <targets root>\win32
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
. (Join-Path $PSScriptRoot '..\..\tools\vsdevshell.ps1')

New-Item -ItemType Directory -Force $Out | Out-Null
$obj = Join-Path ([IO.Path]::GetTempPath()) "win32-target-$PID"
New-Item -ItemType Directory -Force $obj | Out-Null
try {
    cl /nologo /O2 /W4 /MT /DUNICODE /D_UNICODE "/I$(Join-Path $PSScriptRoot '..\..\shared\native')" `
        "/Fo$obj\main.obj" "/Fe$Out\Win32Target.exe" (Join-Path $PSScriptRoot 'main.c') `
        /link /subsystem:windows user32.lib gdi32.lib comctl32.lib shell32.lib `
        /manifest:embed "/manifestinput:$(Join-Path $PSScriptRoot 'app.manifest')" /manifestuac:no
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
} finally { Remove-Item -Recurse -Force $obj }
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out

# The variants: the same exe under the window class of Qt and of Chromium
$root = Split-Path $Out -Parent
$utf8 = New-Object Text.UTF8Encoding $false
foreach ($v in @(@{ Name = 'win32-qtclass'; Class = 'Qt000QWindowIcon' }, @{ Name = 'win32-chromeclass'; Class = 'Chrome_WidgetWin_1' })) {
    $t = Get-Content (Join-Path $PSScriptRoot 'target.json') -Raw | ConvertFrom-Json
    $t.name = $v.Name
    $t.command = '..\win32\Win32Target.exe'
    $t.args = @('--class', $v.Class, '--target', $v.Name)
    New-Item -ItemType Directory -Force "$root\$($v.Name)" | Out-Null
    [IO.File]::WriteAllText("$root\$($v.Name)\target.json", ($t | ConvertTo-Json -Depth 5), $utf8)
}
