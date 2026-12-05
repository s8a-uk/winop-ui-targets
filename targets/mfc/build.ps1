# Builds MfcTarget.exe into -Out (MSVC cl, static CRT and static MFC, app.manifest embedded) with target.json.
# Windows only: needs Visual Studio (or its Build Tools) with the C++ x64 tools and C++ ATL/MFC; the VS developer shell is entered here.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\mfc\build.ps1 -Out <targets root>\mfc
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
. (Join-Path $PSScriptRoot '..\..\tools\vsdevshell.ps1') -Requires Microsoft.VisualStudio.Component.VC.ATLMFC

New-Item -ItemType Directory -Force $Out | Out-Null
$obj = Join-Path ([IO.Path]::GetTempPath()) "mfc-target-$PID"
New-Item -ItemType Directory -Force $obj | Out-Null
try {
    rc /nologo /DUNICODE /D_UNICODE "/fo$obj\app.res" (Join-Path $PSScriptRoot 'app.rc')
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    # MFC's headers pick the static Unicode MFC libraries (uafxcw.lib) themselves: /MT without _AFXDLL.
    # Its WinMain is wWinMain (Unicode), so the entry point is named
    cl /nologo /O2 /W4 /EHsc /std:c++17 /MT /DUNICODE /D_UNICODE /DWINVER=0x0A00 /D_WIN32_WINNT=0x0A00 "/I$(Join-Path $PSScriptRoot '..\..\shared\native')" `
        "/Fo$obj\main.obj" "/Fe$Out\MfcTarget.exe" (Join-Path $PSScriptRoot 'main.cpp') "$obj\app.res" `
        /link /subsystem:windows /entry:wWinMainCRTStartup shell32.lib `
        /manifest:embed "/manifestinput:$(Join-Path $PSScriptRoot 'app.manifest')" /manifestuac:no
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
} finally { Remove-Item -Recurse -Force $obj }
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out
