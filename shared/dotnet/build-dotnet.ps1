# Publishes a .NET target into -Out (its exe, the self-contained runtime, the target.json next to the project and
# licenses\nuget: the license files of the runtime packs and packages published, nuget-licenses.ps1).
# Windows only: needs the .NET SDK of the repository's global.json. A target's build.ps1 calls it:
#   & (Join-Path $PSScriptRoot '..\..\shared\dotnet\build-dotnet.ps1') -Project (Join-Path $PSScriptRoot 'X.csproj') -Out $Out
param([Parameter(Mandatory)][string]$Project, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Project = (Resolve-Path $Project).Path
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
# The SDK version is pinned by global.json at the repository root, which dotnet looks up from the current folder
Push-Location $PSScriptRoot
try {
    dotnet publish $Project -c Release -r win-x64 --self-contained true -o $Out
    if ($LASTEXITCODE) { throw "dotnet publish $(Split-Path $Project -Leaf) failed ($LASTEXITCODE)" }
} finally { Pop-Location }
Copy-Item (Join-Path (Split-Path $Project) 'target.json') $Out
# The license and notice files of the runtime packs and packages published with it, in licenses\nuget
$deps = Join-Path $Out "$([IO.Path]::GetFileNameWithoutExtension($Project)).deps.json"
if (-not (Test-Path $deps)) { $deps = (Get-ChildItem $Out -Filter *.deps.json | Select-Object -First 1).FullName }
if (-not $deps) { throw "no .deps.json in $Out" }
$licenses = Join-Path $Out 'licenses\nuget'
if (Test-Path $licenses) { Remove-Item -Recurse -Force $licenses }
& (Join-Path $PSScriptRoot 'nuget-licenses.ps1') -DepsJson $deps -Out $licenses
