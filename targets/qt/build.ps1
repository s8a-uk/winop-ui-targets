# Builds the qt target into -Out: QtTarget.exe with its Qt DLLs, plugins and MSVC runtime, and target.json
# (shared\qt\build-qt.ps1 lists what it needs).
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\qt\build.ps1 -Out <targets root>\qt
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '..\..\shared\qt\build-qt.ps1') -Out $Out -Project $PSScriptRoot -Exe QtTarget
