# Builds the UWP target into -Out: UwpTarget.msix (unsigned), Dependencies\*.appx (VCLibs and .NET Native frameworks),
# licenses\nuget (the NuGet packages' license files) and target.json.
# Windows only: needs Visual Studio with the UWP workload. winop-mcp's tests/install-uwp.ps1 signs and installs the result (its CI only)
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\uwp\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$msbuild = & $vswhere -latest -products * -requiresAny -requires Microsoft.VisualStudio.Workload.Universal Microsoft.VisualStudio.Workload.UniversalBuildTools -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
if (-not $msbuild) { throw 'MSBuild of a Visual Studio with the UWP workload (Microsoft.VisualStudio.Workload.Universal or .UniversalBuildTools) was not found' }
$pkgDir = Join-Path $PSScriptRoot 'bin\AppPackages\'
& $msbuild (Join-Path $PSScriptRoot 'UwpTarget.csproj') -restore -m -p:Configuration=Release -p:Platform=x64 `
    -p:AppxBundle=Never -p:UapAppxPackageBuildMode=SideloadOnly -p:GenerateAppxPackageOnBuild=true "-p:AppxPackageDir=$pkgDir" |
    Tee-Object -Variable buildLog
if ($LASTEXITCODE) { exit $LASTEXITCODE }
# .NET Native compiles a P/Invoke outside the UWP API set into a stub that throws when called, and only warns (MCG0007):
# the app then crashes at run time (a stowed exception in Windows.UI.Xaml.dll), so this is an error here
$unresolved = @($buildLog | Select-String 'MCG0007' | ForEach-Object { $_.Line.Trim() } | Sort-Object -Unique)
if ($unresolved.Count) { throw "unresolved P/Invoke (MCG0007):`n$($unresolved -join "`n")" }
$pkg = @(Get-ChildItem $pkgDir -Recurse -File -Include *.msix, *.appx | Where-Object { $_.FullName -notmatch '\\Dependencies\\' })
if ($pkg.Count -ne 1) { throw "expected one package under $pkgDir, found $($pkg.Count)" }
New-Item -ItemType Directory -Force (Join-Path $Out 'Dependencies') | Out-Null
Copy-Item $pkg[0].FullName (Join-Path $Out "UwpTarget$($pkg[0].Extension)")
Get-ChildItem $pkg[0].DirectoryName -Recurse -File -Include *.appx, *.msix | Where-Object { $_.FullName -match '\\Dependencies\\x64\\' } |
    Copy-Item -Destination (Join-Path $Out 'Dependencies')
# Every framework the package depends on must be satisfiable by the appx shipped next to it: the consumer installs it
# with only Dependencies\ (a clean machine or CI runner has none of these frameworks, or older ones)
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Read-AppxManifest([string]$path) {
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try { $r = New-Object IO.StreamReader($zip.GetEntry('AppxManifest.xml').Open()); try { [xml]$r.ReadToEnd() } finally { $r.Dispose() } }
    finally { $zip.Dispose() }
}
$shipped = @{}
foreach ($f in Get-ChildItem (Join-Path $Out 'Dependencies') -File) {
    $id = (Read-AppxManifest $f.FullName).Package.Identity
    $shipped[$id.Name] = [version]$id.Version
}
foreach ($dep in (Read-AppxManifest $pkg[0].FullName).Package.Dependencies.PackageDependency) {
    if (-not $shipped.ContainsKey($dep.Name)) { throw "the package depends on $($dep.Name), which is not in Dependencies\" }
    if ([version]$dep.MinVersion -gt $shipped[$dep.Name]) {
        throw "the package needs $($dep.Name) $($dep.MinVersion), but Dependencies\ has $($shipped[$dep.Name])"
    }
    Write-Host "dependency $($dep.Name): needs $($dep.MinVersion), ships $($shipped[$dep.Name])"
}
Copy-Item (Join-Path $PSScriptRoot 'target.json') $Out
# The license and notice files of the NuGet packages it was built from, in licenses\nuget (next to the package, not in it)
$licenses = Join-Path $Out 'licenses\nuget'
if (Test-Path $licenses) { Remove-Item -Recurse -Force $licenses }
& (Join-Path $PSScriptRoot '..\..\shared\dotnet\nuget-licenses.ps1') -AssetsJson (Join-Path $PSScriptRoot 'obj\project.assets.json') -Out $licenses
