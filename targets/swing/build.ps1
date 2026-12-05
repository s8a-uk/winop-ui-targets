# Builds the Swing target into -Out: SwingTarget.exe (jpackage launcher), app\, runtime\ (jlink: java.desktop and
# jdk.accessibility, the Java Access Bridge) and target.json. Windows only; needs a JDK 22+ in $env:JAVA_HOME.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\swing\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '..\..\shared\java\build-java.ps1') -Out $Out -Name SwingTarget `
    -Source (Join-Path $PSScriptRoot 'src') -MainClass winop.targets.swing.SwingTarget `
    -Modules java.desktop, jdk.accessibility `
    -JavaOptions '--enable-native-access=ALL-UNNAMED', '--add-opens=java.desktop/javax.swing.plaf.basic=ALL-UNNAMED' `
    -TargetJson (Join-Path $PSScriptRoot 'target.json')
