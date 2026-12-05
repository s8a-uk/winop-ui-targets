# Writes -Out (a licenses folder) for WinOpTauriTarget.exe, which links its Rust crates and the Rust standard library
# statically: RUST-CRATES.txt, every crate the exe depends on (cargo metadata of Cargo.lock: normal dependencies, for
# x86_64-pc-windows-msvc, transitively; the proc-macro crates among them run at build time only) with its version,
# license expression, repository and license files, the distinct license texts following the list; and rust-std\, the
# copyright notices and license texts of the Rust standard library from the toolchain (rustc --print sysroot).
# Called by targets\tauri\build.ps1; needs cargo and rustc on PATH and the crates downloaded (cargo build did that).
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$manifest = Join-Path $PSScriptRoot 'Cargo.toml'
$json = cargo metadata --format-version 1 --locked --filter-platform x86_64-pc-windows-msvc --manifest-path $manifest | Out-String
if ($LASTEXITCODE) { throw "cargo metadata failed ($LASTEXITCODE)" }
$meta = $json | ConvertFrom-Json
$byId = @{}; foreach ($p in $meta.packages) { $byId[$p.id] = $p }
$nodes = @{}; foreach ($n in $meta.resolve.nodes) { $nodes[$n.id] = $n }

# The root's normal dependencies, transitively (not build or dev dependencies)
$seen = @{}; $todo = New-Object Collections.Generic.Queue[string]; $todo.Enqueue($meta.resolve.root)
while ($todo.Count) {
    $id = $todo.Dequeue()
    foreach ($d in $nodes[$id].deps) {
        if (-not @($d.dep_kinds | Where-Object { $null -eq $_.kind }).Count) { continue }
        if (-not $seen.ContainsKey($d.pkg)) { $seen[$d.pkg] = $true; $todo.Enqueue($d.pkg) }
    }
}

if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force $Out | Out-Null
$texts = [ordered]@{}   # sha256 -> @{ Text; Users }
$sb = New-Object Text.StringBuilder
[void]$sb.AppendLine('The Rust crates WinOpTauriTarget.exe is built from (Cargo.lock; linked statically), with the license each declares')
[void]$sb.AppendLine('and the license files each carries. The distinct license texts follow the list, each naming the crates that carry it.')
[void]$sb.AppendLine('The Rust standard library, also linked in: rust-std\COPYRIGHT-library.html and rust-std\licenses.')
[void]$sb.AppendLine()
$crates = @($seen.Keys | ForEach-Object { $byId[$_] } | Where-Object { $_ } | Sort-Object name, version)
foreach ($p in $crates) {
    $kind = if (@($p.targets | Where-Object { $_.kind -contains 'proc-macro' }).Count) { ' (proc-macro: build time only)' } else { '' }
    [void]$sb.AppendLine("$($p.name) $($p.version)$kind")
    $license = if ($p.license) { $p.license } elseif ($p.license_file) { "see $($p.license_file)" } else { 'not declared in Cargo.toml' }
    [void]$sb.AppendLine("  License: $license")
    if ($p.repository) { [void]$sb.AppendLine("  Repository: $($p.repository)") }
    $dir = Split-Path $p.manifest_path
    $files = @(Get-ChildItem $dir -File | Where-Object { $_.Name -match '^(licen[cs]e|copying|notice|copyright|unlicense)' })
    foreach ($f in $files) {
        $hash = (Get-FileHash $f.FullName -Algorithm SHA256).Hash
        if (-not $texts.Contains($hash)) { $texts[$hash] = @{ Text = [IO.File]::ReadAllText($f.FullName); Users = New-Object Collections.Generic.List[string]; N = $texts.Count + 1 } }
        $texts[$hash].Users.Add("$($p.name) $($p.version) ($($f.Name))")
        [void]$sb.AppendLine("  License file: $($f.Name) = text $($texts[$hash].N)")
    }
    if (-not $files.Count) { [void]$sb.AppendLine('  License file: none in the crate') }
    [void]$sb.AppendLine()
}
foreach ($t in $texts.Values) {
    [void]$sb.AppendLine('=' * 78)
    [void]$sb.AppendLine("Text $($t.N), carried by: $($t.Users -join ', ')")
    [void]$sb.AppendLine('=' * 78)
    [void]$sb.AppendLine($t.Text.TrimEnd())
    [void]$sb.AppendLine()
}
$utf8 = New-Object Text.UTF8Encoding $false
[IO.File]::WriteAllText((Join-Path $Out 'RUST-CRATES.txt'), ($sb.ToString() -replace "`r?`n", "`r`n"), $utf8)

# The standard library's notices, from the toolchain that built the exe
$sysroot = (rustc --print sysroot | Out-String).Trim()
if ($LASTEXITCODE -or -not $sysroot) { throw 'rustc --print sysroot failed' }
$doc = Join-Path $sysroot 'share\doc\rust'
New-Item -ItemType Directory -Force (Join-Path $Out 'rust-std') | Out-Null
foreach ($f in 'COPYRIGHT-library.html', 'licenses') {
    if (-not (Test-Path (Join-Path $doc $f))) { throw "$doc\$f not found (the rust-docs component's license files)" }
    Copy-Item (Join-Path $doc $f) (Join-Path $Out 'rust-std') -Recurse
}
