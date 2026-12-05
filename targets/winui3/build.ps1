# Builds the WinUI 3 target into -Out (WinUI3Target.exe, its self-contained runtime and target.json). Windows only: see shared\dotnet\build-dotnet.ps1
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\winui3\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'WinUI3Target.csproj') -Out $Out
