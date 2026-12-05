# Builds the WebView2 target into -Out (WebView2Target.exe, its self-contained .NET runtime, WebView2Loader.dll, web\ with
# shared\web, and target.json). Windows only: see shared\dotnet\build-dotnet.ps1. Running it needs the WebView2 Runtime
# (Evergreen), which Windows 11 ships; building does not.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\webview2\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'WebView2Target.csproj') -Out $Out
