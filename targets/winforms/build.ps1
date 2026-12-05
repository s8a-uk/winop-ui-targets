# Builds the winforms target into -Out (WinFormsTarget.exe, its self-contained runtime and target.json). Windows only: see shared\dotnet\build-dotnet.ps1
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\winforms\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'WinFormsTarget.csproj') -Out $Out
