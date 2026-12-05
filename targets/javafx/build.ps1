# Builds the JavaFX target into -Out: JavaFxTarget.exe (jpackage launcher), app\, runtime\ (jlink: javafx.controls and
# what it requires) and target.json. Windows only; needs a JDK 22+ with the JavaFX jmods in $env:JAVA_HOME
# (Azul Zulu "jdk+fx": toolchain.json).
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\javafx\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '..\..\shared\java\build-java.ps1') -Out $Out -Name JavaFxTarget `
    -Source (Join-Path $PSScriptRoot 'src') -MainClass 'winop.targets.javafx.JavaFxTarget$Main' `
    -Modules javafx.controls `
    -JavaOptions '--enable-native-access=javafx.graphics,ALL-UNNAMED' `
    -TargetJson (Join-Path $PSScriptRoot 'target.json')
