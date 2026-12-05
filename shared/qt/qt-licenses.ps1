# Writes <Out>\licenses\qt for a windeployqt'ed Qt target: the LGPL-3.0 and GPL-3.0 texts (Qt is used under LGPL-3.0,
# which builds on GPL-3.0; shared\licenses) and Qt-attributions.txt, made from the SBOMs Qt installs ($QtDir\sbom\*.spdx.json):
# the Qt modules and plugins whose files are in -Out, the third-party code inside them (version, license, copyright,
# where it comes from) and the texts of the custom (LicenseRef-) licenses among them. Called by shared\qt\build-qt.ps1.
param([Parameter(Mandatory)][string]$Out, [Parameter(Mandatory)][string]$QtDir, [Parameter(Mandatory)][string]$QtVersion)
$ErrorActionPreference = 'Stop'
$dest = Join-Path $Out 'licenses\qt'
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
New-Item -ItemType Directory -Force $dest | Out-Null
$shared = Join-Path $PSScriptRoot '..\licenses'
Copy-Item (Join-Path $shared 'LGPL-3.0.txt'), (Join-Path $shared 'GPL-3.0.txt') $dest

# The deployed files as the SBOMs name them: DLLs next to the exe come from bin\, the folders from plugins\ or qml\
$wanted = @{}
foreach ($f in Get-ChildItem $Out -Recurse -File -Filter *.dll) {
    $rel = $f.FullName.Substring($Out.TrimEnd('\').Length + 1) -replace '\\', '/'
    if ($rel -notmatch '/') { $wanted["./bin/$rel".ToLowerInvariant()] = $rel }
    elseif ($rel -match '^qml/') { $wanted["./$rel".ToLowerInvariant()] = $rel }
    else { $wanted["./plugins/$rel".ToLowerInvariant()] = $rel }
}

$modules = New-Object Collections.Generic.List[object]
$thirdParty = [ordered]@{}
$refs = @{}            # LicenseRef id -> text
$found = @{}
$sbomDir = Join-Path $QtDir 'sbom'
$sboms = @(if (Test-Path $sbomDir) { Get-ChildItem $sbomDir -Filter *.spdx.json })
if (-not $sboms.Count) { Write-Warning "no SBOMs in ${sbomDir}: Qt-attributions.txt lists no third-party code" }
foreach ($sbom in $sboms) {
    $moduleName = $sbom.Name.Substring(0, $sbom.Name.Length - ".spdx.json".Length) -replace "-$([regex]::Escape($QtVersion))$", ''
    $doc = [IO.File]::ReadAllText($sbom.FullName) | ConvertFrom-Json
    $files = @{}
    foreach ($file in $doc.files) {
        $key = $file.fileName.ToLowerInvariant()
        if ($wanted.ContainsKey($key)) { $files[$file.SPDXID] = $wanted[$key]; $found[$key] = $true }
    }
    if (-not $files.Count) { continue }
    $pkgs = @{}; foreach ($p in $doc.packages) { $pkgs[$p.SPDXID] = $p }
    $deps = @{}; $todo = New-Object Collections.Generic.Queue[string]; $seen = @{}
    foreach ($r in $doc.relationships) {
        if ($r.relationshipType -eq 'CONTAINS' -and $files.ContainsKey($r.relatedSpdxElement) -and $pkgs.ContainsKey($r.spdxElementId)) {
            if (-not $seen.ContainsKey($r.spdxElementId)) { $seen[$r.spdxElementId] = $true; $todo.Enqueue($r.spdxElementId) }
        }
        if ($r.relationshipType -eq 'DEPENDS_ON') {
            if (-not $deps.ContainsKey($r.spdxElementId)) { $deps[$r.spdxElementId] = New-Object Collections.Generic.List[string] }
            $deps[$r.spdxElementId].Add($r.relatedSpdxElement)
        }
    }
    # The packages of the deployed files and, transitively, what they depend on in the same SBOM
    while ($todo.Count) {
        $id = $todo.Dequeue()
        if ($deps.ContainsKey($id)) {
            foreach ($d in $deps[$id]) { if ($pkgs.ContainsKey($d) -and -not $seen.ContainsKey($d)) { $seen[$d] = $true; $todo.Enqueue($d) } }
        }
    }
    foreach ($id in $seen.Keys) {
        $p = $pkgs[$id]
        $license = if ($p.licenseConcluded -and $p.licenseConcluded -ne 'NOASSERTION') { $p.licenseConcluded } else { $p.licenseDeclared }
        if (-not $license -or $license -eq 'NOASSERTION') { continue }   # internal and system packages
        if ($p.name -match '_Attribution_|^Bundled') {
            $name = $p.name -replace '^.*_Attribution_', '' -replace '^Bundled', ''
            $key = "$license|$($p.versionInfo)|$($p.copyrightText)|$($p.downloadLocation)"
            if (-not $thirdParty.Contains($key)) {
                $thirdParty[$key] = [pscustomobject]@{ Name = $name; Version = $p.versionInfo; License = $license
                    Copyright = $p.copyrightText; Source = $p.downloadLocation; Module = $moduleName }
            }
        } elseif ($license -match 'LGPL') {
            $modules.Add([pscustomobject]@{ Name = $p.name; Version = $p.versionInfo; License = $license; Module = $moduleName })
        }
    }
    foreach ($x in $doc.hasExtractedLicensingInfos) { $refs[$x.licenseId] = $x.extractedText }
}
$missing = @($wanted.Keys | Where-Object { -not $found.ContainsKey($_) } | ForEach-Object { $wanted[$_] } | Where-Object { $_ -match '^(Qt6|qml/|[^/]+/)' })

$sb = New-Object Text.StringBuilder
[void]$sb.AppendLine("Qt $QtVersion in this folder: attributions, made from the SBOMs of the Qt $QtVersion install (sbom\*.spdx.json)")
[void]$sb.AppendLine()
[void]$sb.AppendLine("Qt is used under the GNU Lesser General Public License version 3 (LGPL-3.0.txt here, which builds on GPL-3.0.txt).")
[void]$sb.AppendLine("Its Qt libraries are unmodified DLLs from the Qt Company's binary release for MSVC 2022 x64 and can be replaced.")
$series = $QtVersion -replace '\.\d+$', ''
[void]$sb.AppendLine("Source code of this exact version: qt-everywhere-src-$QtVersion at https://download.qt.io/official_releases/qt/$series/$QtVersion/single/")
[void]$sb.AppendLine("(moved to https://download.qt.io/archive/qt/$series/$QtVersion/single/ once superseded), or per module at")
[void]$sb.AppendLine("https://code.qt.io/cgit/qt/<module>.git/ (tag v$QtVersion).")
[void]$sb.AppendLine()
[void]$sb.AppendLine('Qt modules and plugins in this folder')
[void]$sb.AppendLine('-------------------------------------')
foreach ($m in $modules | Sort-Object Module, Name -Unique) { [void]$sb.AppendLine("$($m.Module): $($m.Name) $($m.Version) -- $($m.License)") }
if ($missing.Count) {
    [void]$sb.AppendLine()
    [void]$sb.AppendLine("Not found in the SBOMs (also Qt $QtVersion, LGPL-3.0): $($missing -join ', ')")
}
[void]$sb.AppendLine()
[void]$sb.AppendLine('Third-party code in these modules and plugins')
[void]$sb.AppendLine('---------------------------------------------')
[void]$sb.AppendLine('The full texts of the SPDX licenses named below: https://spdx.org/licenses/<id>.html. The custom (LicenseRef-)')
[void]$sb.AppendLine('licenses follow at the end of this file.')
[void]$sb.AppendLine()
$used = @{}
foreach ($t in $thirdParty.Values | Sort-Object Name) {
    [void]$sb.AppendLine("$($t.Name) $($t.Version) (in $($t.Module))")
    [void]$sb.AppendLine("  License: $($t.License)")
    if ($t.Copyright -and $t.Copyright -ne 'NOASSERTION') {
        foreach ($line in $t.Copyright -split "`r?`n") { [void]$sb.AppendLine("  $line") }
    }
    if ($t.Source -and $t.Source -ne 'NOASSERTION') { [void]$sb.AppendLine("  Source: $($t.Source)") }
    [void]$sb.AppendLine()
    foreach ($r in [regex]::Matches($t.License, 'LicenseRef-[A-Za-z0-9.\-]+')) { $used[$r.Value] = $true }
}
foreach ($id in $used.Keys | Sort-Object) {
    if (-not $refs.ContainsKey($id)) { continue }
    [void]$sb.AppendLine('-' * 78)
    [void]$sb.AppendLine($id)
    [void]$sb.AppendLine()
    [void]$sb.AppendLine($refs[$id])
    [void]$sb.AppendLine()
}
$utf8 = New-Object Text.UTF8Encoding $false
[IO.File]::WriteAllText((Join-Path $dest 'Qt-attributions.txt'), ($sb.ToString() -replace "`r?`n", "`r`n"), $utf8)
