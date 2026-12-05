# Builds the wpf target into -Out (WpfTarget.exe, its self-contained runtime and target.json). Windows only: see shared\dotnet\build-dotnet.ps1
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\wpf\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'WpfTarget.csproj') -Out $Out
