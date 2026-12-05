# Builds the special target into -Out (SpecialTarget.exe, its self-contained runtime and target.json). Windows only: see shared\dotnet\build-dotnet.ps1
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\special\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'SpecialTarget.csproj') -Out $Out
