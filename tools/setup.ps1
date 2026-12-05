<#
.SYNOPSIS
Installs the pinned build tools into a project-local folder (default: .tools\ at the repository root). Nothing is installed
machine-wide and no environment variable is persisted; tools\env.ps1 puts the tools on PATH for one PowerShell session.
CI runs it too (.github/actions/setup-toolchain), so local and CI builds use the same tools.

.DESCRIPTION
  dotnet   the .NET SDK of global.json (dotnet-install.ps1 -JSonFile)
  git      MinGit (Flutter and aqtinstall need git; sha256 pinned in toolchain.json). -Tools flutter or qt adds it when
           git is neither installed here nor on PATH
  flutter  Flutter SDK (zip from the Flutter release list, sha256 checked)
  node     Node.js (zip, sha256 from nodejs.org)
  jdk      Azul Zulu JDK with JavaFX (zip, sha256 pinned in toolchain.json)
  swt      the SWT jar for win32 x86_64 (Maven Central, sha256 pinned in toolchain.json)
  qt       Qt for MSVC, installed with aqtinstall (which checks the Qt archives), run by uv
  python   CPython (uv's build, with tkinter) in a venv with PyInstaller
  rust     Rust (rustup, minimal profile, MSVC host)
  msys2    MSYS2 (base archive, sha256 pinned in toolchain.json) and its UCRT64 packages (GTK 4, gcc, pkgconf, ntldd;
           rolling: pacman installs their latest build)
Versions: global.json and toolchain.json.

Visual Studio is not installed here: win32, mfc, uwp, flutter, qt, qtquick and tauri need Visual Studio or its Build
Tools with the C++ x64 tools; mfc also ATL/MFC, qt and qtquick also CMake, uwp also the UWP workload (Workload.Universal
or Workload.UniversalBuildTools).
Running it again skips what is already installed at the pinned version (a marker per tool in <tools>\.installed\).

.PARAMETER Tools
Comma-separated subset of dotnet, git, flutter, node, jdk, swt, qt, python, rust, msys2 (default: all).

.PARAMETER ToolsDir
Where to install. Default: $env:WINOP_TOOLS if set, else .tools\ at the repository root.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup.ps1 -Tools dotnet,node
#>
param([string[]]$Tools, [string]$ToolsDir)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = Split-Path $PSScriptRoot -Parent
if (-not $ToolsDir) { $ToolsDir = if ($env:WINOP_TOOLS) { $env:WINOP_TOOLS } else { Join-Path $repo '.tools' } }
$ToolsDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ToolsDir)
$chain = Get-Content (Join-Path $repo 'toolchain.json') -Raw | ConvertFrom-Json
$global = Join-Path $repo 'global.json'

# The version each tool is installed at (its marker holds this), and what to print. Order: install order
$want = [ordered]@{
    dotnet  = (Get-Content $global -Raw | ConvertFrom-Json).sdk.version
    git     = $chain.mingit.version
    flutter = $chain.flutter.version
    node    = $chain.node.version
    jdk     = $chain.jdk.zip
    swt     = $chain.swt.version
    qt      = "$($chain.qt.version) $($chain.qt.arch) $($chain.qt.aqtinstall)"
    python  = "$($chain.python.version) pyinstaller $($chain.python.pyinstaller)"
    rust    = $chain.rust.version
    msys2   = "$($chain.msys2.base) $($chain.msys2.packages -join ' ')"
}
$show = @{ git = "(MinGit) $($chain.mingit.version)"; qt = "$($chain.qt.version) $($chain.qt.arch)"; msys2 = $chain.msys2.base }
$all = @($want.Keys)
$names = if ($Tools) { @($Tools -split ',' | ForEach-Object Trim | Where-Object { $_ }) } else { $all }
$unknown = @($names | Where-Object { $_ -notin $all })
if ($unknown.Count) { throw "unknown tool(s): $($unknown -join ', '). Known: $($all -join ', ')" }

$marks = Join-Path $ToolsDir '.installed'
$dl = Join-Path $ToolsDir 'dl'
New-Item -ItemType Directory -Force $marks, $dl | Out-Null

# A marker file per tool holds the installed version
function Test-Installed($name) {
    $m = Join-Path $marks $name
    (Test-Path $m) -and ((Get-Content $m -Raw).Trim() -eq $want[$name])
}
function Set-Installed($name) { Set-Content -Encoding ascii (Join-Path $marks $name) $want[$name] }

# Flutter needs git at run time and aqtinstall (qt) to fetch its pinned source: add MinGit when there is no git
if (($names -contains 'flutter' -or $names -contains 'qt') -and $names -notcontains 'git' -and
    -not (Test-Installed git) -and -not (Get-Command git -ErrorAction SilentlyContinue)) { $names += 'git' }
$names = @($all | Where-Object { $_ -in $names })

function Get-File($url, $path, $sha256) {
    Write-Host "  download $url"
    Invoke-WebRequest $url -OutFile $path -UseBasicParsing
    $actual = (Get-FileHash $path -Algorithm SHA256).Hash
    if ($sha256 -and $actual -ne $sha256.ToUpperInvariant()) {
        Remove-Item $path
        throw "sha256 mismatch: $url"
    }
    $actual
}

# The sha256 from a published checksum file: the first word of a .sha256 file, or the line naming -File in a list
function Get-Sha256($url, $file) {
    $res = Invoke-WebRequest $url -UseBasicParsing
    $text = if ($res.Content -is [byte[]]) { [Text.Encoding]::ASCII.GetString($res.Content) } else { $res.Content }
    $line = if ($file) { $text -split "`n" | Where-Object { $_ -match "\s\*?$([regex]::Escape($file))\s*$" } | Select-Object -First 1 } else { $text.Trim() }
    $sha = ("$line".Trim() -split '\s+')[0]
    if ($sha -notmatch '^[0-9a-fA-F]{64}$') { throw "no sha256$(if ($file) { " for $file" }) in $url" }
    $sha
}

# Replaces <dest> with the single top-level folder of an extracted archive
function Expand-Into($archive, $dest) {
    $tmp = Join-Path $dl 'x'
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    New-Item -ItemType Directory $tmp | Out-Null
    tar -xf $archive -C $tmp
    if ($LASTEXITCODE) { throw "extracting $archive failed" }
    $top = @(Get-ChildItem $tmp)
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    if ($top.Count -eq 1 -and $top[0].PSIsContainer) { Move-Item $top[0].FullName $dest; Remove-Item $tmp } else { Move-Item $tmp $dest }
    Remove-Item $archive
}

# uv (pinned) for aqtinstall and Python; its Python builds, cache and tools stay under the tools folder. Returns uv.exe
function Install-Uv {
    $uvDir = Join-Path $ToolsDir 'uv'
    $uv = Join-Path $uvDir 'uv.exe'
    $v = $chain.uv.version
    $m = Join-Path $marks 'uv'
    if (-not ((Test-Path $m) -and (Get-Content $m -Raw).Trim() -eq $v)) {
        $base = "https://github.com/astral-sh/uv/releases/download/$v/uv-x86_64-pc-windows-msvc.zip"
        $zip = Join-Path $dl 'uv.zip'
        Get-File $base $zip (Get-Sha256 "$base.sha256") | Out-Null
        if (Test-Path $uvDir) { Remove-Item -Recurse -Force $uvDir }
        Expand-Archive $zip $uvDir
        Remove-Item $zip
        Set-Content -Encoding ascii $m $v
    }
    $env:UV_CACHE_DIR = Join-Path $ToolsDir 'uv-cache'
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $ToolsDir 'uv-python'
    $git = Join-Path $ToolsDir 'git\cmd'
    if (Test-Path $git) { $env:PATH = "$git;$env:PATH" }   # uv needs git for a git+ source
    $uv
}

foreach ($n in $names) {
    $label = if ($show[$n]) { $show[$n] } else { $want[$n] }
    if (Test-Installed $n) { Write-Host "$n ${label}: installed"; continue }
    Write-Host "$n $label"
    switch ($n) {
        'dotnet' {
            $script = Join-Path $dl 'dotnet-install.ps1'
            Get-File 'https://dot.net/v1/dotnet-install.ps1' $script $null | Out-Null
            & $script -JSonFile $global -InstallDir (Join-Path $ToolsDir 'dotnet') -NoPath
        }
        'git' {
            $v = $chain.mingit.version
            $zip = Join-Path $dl 'mingit.zip'
            Get-File "https://github.com/git-for-windows/git/releases/download/$($chain.mingit.tag)/MinGit-$v-64-bit.zip" $zip $chain.mingit.sha256 | Out-Null
            $dest = Join-Path $ToolsDir 'git'
            if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
            Expand-Archive $zip $dest
            Remove-Item $zip
        }
        'flutter' {
            $v = $chain.flutter.version
            $list = Invoke-RestMethod 'https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json'
            $rel = $list.releases | Where-Object { $_.version -eq $v -and $_.channel -eq $chain.flutter.channel } | Select-Object -First 1
            if (-not $rel) { throw "Flutter $v ($($chain.flutter.channel)) is not in the release list" }
            $zip = Join-Path $dl 'flutter.zip'
            Get-File "$($list.base_url)/$($rel.archive)" $zip $rel.sha256 | Out-Null
            Expand-Into $zip (Join-Path $ToolsDir 'flutter')   # tar: far faster than Expand-Archive for the Flutter SDK
        }
        'node' {
            $v = $chain.node.version
            $name = "node-v$v-win-x64.zip"
            $zip = Join-Path $dl 'node.zip'
            Get-File "https://nodejs.org/dist/v$v/$name" $zip (Get-Sha256 "https://nodejs.org/dist/v$v/SHASUMS256.txt" $name) | Out-Null
            Expand-Into $zip (Join-Path $ToolsDir 'node')
        }
        'jdk' {
            $zip = Join-Path $dl 'jdk.zip'
            Get-File "https://cdn.azul.com/zulu/bin/$($chain.jdk.zip).zip" $zip $chain.jdk.sha256 | Out-Null
            Expand-Into $zip (Join-Path $ToolsDir 'jdk')
        }
        'swt' {
            $v = $chain.swt.version
            $dir = Join-Path $ToolsDir 'swt'
            New-Item -ItemType Directory -Force $dir | Out-Null
            $a = 'org.eclipse.swt.win32.win32.x86_64'
            Get-File "https://repo1.maven.org/maven2/org/eclipse/platform/$a/$v/$a-$v.jar" (Join-Path $dir 'swt.jar') $chain.swt.sha256 | Out-Null
        }
        'qt' {
            $uv = Install-Uv   # runs aqtinstall from its pinned source
            $work = Join-Path $ToolsDir 'aqt'
            New-Item -ItemType Directory -Force $work | Out-Null
            Push-Location $work   # aqt writes its log to the current folder
            try {
                & $uv tool run --from $chain.qt.aqtinstall aqt install-qt windows desktop $chain.qt.version $chain.qt.arch -O (Join-Path $ToolsDir 'qt')
                if ($LASTEXITCODE) { throw "aqt install-qt failed ($LASTEXITCODE)" }
            } finally { Pop-Location }
        }
        'python' {
            $uv = Install-Uv
            $venv = Join-Path $ToolsDir 'python'
            # uv's CPython builds include Tcl/Tk (tkinter); the venv holds PyInstaller
            & $uv python install $chain.python.version
            if ($LASTEXITCODE) { throw "uv python install failed ($LASTEXITCODE)" }
            & $uv venv --clear --python $chain.python.version $venv
            if ($LASTEXITCODE) { throw "uv venv failed ($LASTEXITCODE)" }
            & $uv pip install --python (Join-Path $venv 'Scripts\python.exe') "pyinstaller==$($chain.python.pyinstaller)"
            if ($LASTEXITCODE) { throw "uv pip install failed ($LASTEXITCODE)" }
        }
        'rust' {
            # rustup and the toolchain live under the tools folder; --no-modify-path leaves the user's PATH alone
            $env:RUSTUP_HOME = Join-Path $ToolsDir 'rustup'
            $env:CARGO_HOME = Join-Path $ToolsDir 'cargo'
            $base = 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe'
            $init = Join-Path $dl 'rustup-init.exe'
            Get-File $base $init (Get-Sha256 "$base.sha256") | Out-Null
            & $init -y --no-modify-path --profile minimal --default-host x86_64-pc-windows-msvc --default-toolchain $chain.rust.version
            if ($LASTEXITCODE) { throw "rustup-init failed ($LASTEXITCODE)" }
            Remove-Item $init
        }
        'msys2' {
            $root = Join-Path $ToolsDir 'msys64'
            if (-not (Test-Path (Join-Path $root 'usr\bin\bash.exe'))) {
                $tar = Join-Path $dl 'msys2.tar.xz'
                $sha = Get-File "https://repo.msys2.org/distrib/x86_64/msys2-base-x86_64-$($chain.msys2.base).tar.xz" $tar $chain.msys2.sha256
                if (-not $chain.msys2.sha256) { Write-Warning "msys2: no sha256 pinned in toolchain.json; this archive is $sha" }
                Expand-Into $tar $root
            }
            $bash = Join-Path $root 'usr\bin\bash.exe'
            $env:MSYSTEM = 'UCRT64'; $env:CHERE_INVOKING = '1'
            # The first login sets up the keyring; a core update can end pacman, so update twice
            & $bash -lc 'pacman -Syuu --noconfirm'
            & $bash -lc 'pacman -Syuu --noconfirm'
            & $bash -lc "pacman -S --needed --noconfirm $($chain.msys2.packages -join ' ')"
            if ($LASTEXITCODE) { throw "pacman failed ($LASTEXITCODE)" }
        }
    }
    Set-Installed $n
}
Write-Host "tools in $ToolsDir. Use them in this session with: . $(Join-Path $PSScriptRoot 'env.ps1')"
