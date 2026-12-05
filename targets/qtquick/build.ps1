# Builds the qtquick target into -Out: QtQuickTarget.exe (Main.qml compiled in) with its Qt DLLs, plugins, QML imports and
# MSVC runtime, and target.json (shared\qt\build-qt.ps1 lists what it needs).
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\qtquick\build.ps1 -Out <targets root>\qtquick
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
# --qmldir: the QML imports Main.qml uses are found by scanning the sources
& (Join-Path $PSScriptRoot '..\..\shared\qt\build-qt.ps1') -Out $Out -Project $PSScriptRoot -Exe QtQuickTarget `
    -SkipPluginTypes generic, networkinformation, tls, qmltooling -DeployArgs '--qmldir', $PSScriptRoot
