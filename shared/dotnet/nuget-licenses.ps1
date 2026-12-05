# Writes -Out (a licenses folder) for the NuGet packages a .NET target ships: each package's license and notice files
# (LICENSE*, NOTICE*, THIRD-PARTY-NOTICES*, ThirdPartyNotices*) from the NuGet package folder, each distinct text once, and
# PACKAGES.txt: every package with its version, license (expression, file or URL of its .nuspec), copyright and project
# URL. The packages come from the published <app>.deps.json (-DepsJson: packages and runtime packs) or from a
# project.assets.json (-AssetsJson, for the UWP project, which has no deps.json; runtime packages of other RIDs left out).
# Called by shared\dotnet\build-dotnet.ps1 and targets\uwp\build.ps1.
param([string]$DepsJson, [string]$AssetsJson, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
if (-not $DepsJson -and -not $AssetsJson) { throw '-DepsJson or -AssetsJson is required' }

$roots = @(
    $(if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $env:USERPROFILE '.nuget\packages' })
    $(if ($env:DOTNET_ROOT) { Join-Path $env:DOTNET_ROOT 'packs' })
    $(Get-Command dotnet -ErrorAction SilentlyContinue | ForEach-Object { Join-Path (Split-Path $_.Source) 'packs' })
) | Where-Object { $_ -and (Test-Path $_) }

$packages = if ($DepsJson) {
    $j = [IO.File]::ReadAllText($DepsJson) | ConvertFrom-Json
    foreach ($p in $j.libraries.PSObject.Properties) {
        if ($p.Value.type -notin 'package', 'runtimepack') { continue }   # not the project itself, nor its references
        $id, $version = $p.Name -split '/', 2
        [pscustomobject]@{ Id = ($id -replace '^runtimepack\.', ''); Version = $version }
    }
} else {
    $j = [IO.File]::ReadAllText($AssetsJson) | ConvertFrom-Json
    # the restore's package folders (the UWP project also uses Visual Studio's offline fallback folder)
    $roots = @($roots) + @($j.packageFolders.PSObject.Properties | ForEach-Object Name | Where-Object { Test-Path $_ })
    foreach ($p in $j.libraries.PSObject.Properties) {
        if ($p.Value.type -ne 'package') { continue }
        $id, $version = $p.Name -split '/', 2
        if ($id -match '^runtime\.win10-(arm|arm64|x86)(-aot)?\.') { continue }   # the x64 package only
        [pscustomobject]@{ Id = $id; Version = $version }
    }
}

New-Item -ItemType Directory -Force $Out | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false
$seen = @{}       # sha256 of a copied text -> its path under $Out
$mitOnly = $false
$sb = New-Object Text.StringBuilder
if ($DepsJson) {
    [void]$sb.AppendLine("The NuGet packages and .NET runtime packs whose files are in this folder's parent ($(Split-Path $DepsJson -Leaf)),")
} else {
    [void]$sb.AppendLine('The NuGet packages the UWP package was built from (its .NET Native code is compiled from them; project.assets.json),')
}
[void]$sb.AppendLine('with the license each .nuspec declares and the license and notice files each package carries (copied next to this')
[void]$sb.AppendLine('file, each distinct text once).')
[void]$sb.AppendLine()
foreach ($p in $packages | Sort-Object Id) {
    $dir = $null
    foreach ($r in $roots) {
        foreach ($c in (Join-Path $r "$($p.Id.ToLowerInvariant())\$($p.Version)"), (Join-Path $r "$($p.Id)\$($p.Version)")) {
            if (Test-Path $c) { $dir = $c; break }
        }
        if ($dir) { break }
    }
    [void]$sb.AppendLine("$($p.Id) $($p.Version)")
    if (-not $dir) { [void]$sb.AppendLine('  (package folder not found: license not determined)'); [void]$sb.AppendLine(); continue }
    $license = 'not stated in the .nuspec'; $copyright = $null; $project = $null
    $nuspec = Get-ChildItem $dir -Filter *.nuspec | Select-Object -First 1
    if ($nuspec) {
        $m = ([xml][IO.File]::ReadAllText($nuspec.FullName)).package.metadata
        if ($m.license) {
            $l = $m.license
            $text = if ($l -is [string]) { $l } else { $l.'#text' }
            $license = if ($l.type -eq 'file') { "see $text" } else { $text }
        } elseif ($m.licenseUrl) { $license = "see $($m.licenseUrl)" }
        $copyright = $m.copyright; $project = $m.projectUrl
    }
    [void]$sb.AppendLine("  License: $license")
    if ($copyright) { [void]$sb.AppendLine("  Copyright: $copyright") }
    if ($project) { [void]$sb.AppendLine("  Project: $project") }
    $files = @(Get-ChildItem $dir -File | Where-Object { $_.Name -match '^(licen[cs]e|notice|third-?party-?notices|thirdpartynotices)' })
    foreach ($f in $files) {
        $hash = (Get-FileHash $f.FullName -Algorithm SHA256).Hash
        if (-not $seen.ContainsKey($hash)) {
            $rel = "$($p.Id).$($p.Version)\$($f.Name)"
            New-Item -ItemType Directory -Force (Join-Path $Out (Split-Path $rel)) | Out-Null
            Copy-Item $f.FullName (Join-Path $Out $rel)
            $seen[$hash] = $rel
        }
        [void]$sb.AppendLine("  File: $($seen[$hash])")
    }
    if (-not $files.Count -and $license -eq 'MIT') { $mitOnly = $true; [void]$sb.AppendLine('  File: none in the package; the MIT License text is at the end of this file') }
    [void]$sb.AppendLine()
}
if ($mitOnly) {
    [void]$sb.AppendLine('-' * 78)
    [void]$sb.AppendLine('MIT License (for the packages above that declare MIT without a license file; the copyright holder is the one')
    [void]$sb.AppendLine('given for each package)')
    [void]$sb.AppendLine()
    [void]$sb.AppendLine(@'
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
'@)
}
[IO.File]::WriteAllText((Join-Path $Out 'PACKAGES.txt'), $sb.ToString().Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
