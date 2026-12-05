# Puts the project-local tools of tools\setup.ps1 on PATH for the current PowerShell session only. Dot-source it:
#   . tools\env.ps1
# Nothing is written to the user's or the machine's environment. The tools folder is $env:WINOP_TOOLS if set, else .tools\
# at the repository root. Caches and settings (NuGet, pub, npm, Electron, Flutter/Dart's %APPDATA% state) also go under it.
# It sets the variables the target builds read (root build.ps1 lists them) for each tool that is installed, and leaves
# them alone for one that is not (CI sets MSYS2_ROOT from setup-msys2): JAVA_HOME, QT_ROOT_DIR, MSYS2_ROOT, SWT_JAR,
# WINOP_PYTHON; also DOTNET_ROOT, RUSTUP_HOME and CARGO_HOME.
$t = if ($env:WINOP_TOOLS) { $env:WINOP_TOOLS } else { Join-Path (Split-Path $PSScriptRoot -Parent) '.tools' }
if (-not (Test-Path $t)) { throw "no tools in ${t}: run tools\setup.ps1 first" }
$chain = Get-Content (Join-Path (Split-Path $PSScriptRoot -Parent) 'toolchain.json') -Raw | ConvertFrom-Json
$env:DOTNET_CLI_HOME = "$t\home"
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'
$env:NUGET_PACKAGES = "$t\nuget"
$env:PUB_CACHE = "$t\pub-cache"
$env:npm_config_cache = "$t\npm-cache"
$env:electron_config_cache = "$t\electron-cache" # read by @electron/get when it downloads Electron
$env:APPDATA = "$t\appdata" # keeps Flutter/Dart settings and analytics state out of the real %APPDATA%
New-Item -ItemType Directory -Force $env:DOTNET_CLI_HOME, $env:NUGET_PACKAGES, $env:PUB_CACHE, $env:npm_config_cache, $env:electron_config_cache, $env:APPDATA | Out-Null
if (Test-Path "$t\dotnet\dotnet.exe") { $env:DOTNET_ROOT = "$t\dotnet"; $env:DOTNET_MULTILEVEL_LOOKUP = '0' }
if (Test-Path "$t\jdk\bin") { $env:JAVA_HOME = "$t\jdk" }
# aqtinstall lays Qt out as <version>\<arch without the win64_ prefix>, e.g. 6.12.1\msvc2022_64
$qt = Join-Path $t "qt\$($chain.qt.version)\$($chain.qt.arch -replace '^win64_', '')"
if (Test-Path $qt) { $env:QT_ROOT_DIR = $qt }
if (Test-Path "$t\msys64\usr\bin\bash.exe") { $env:MSYS2_ROOT = "$t\msys64" } # not on PATH: its tools would shadow Git's and Windows' own
if (Test-Path "$t\swt\swt.jar") { $env:SWT_JAR = "$t\swt\swt.jar" }
if (Test-Path "$t\python\Scripts\python.exe") { $env:WINOP_PYTHON = "$t\python\Scripts\python.exe" } # the venv with PyInstaller
if (Test-Path "$t\cargo\bin") { $env:RUSTUP_HOME = "$t\rustup"; $env:CARGO_HOME = "$t\cargo" }
$add = @("$t\dotnet", "$t\git\cmd", "$t\flutter\bin", "$t\node", "$t\jdk\bin", "$t\cargo\bin") | Where-Object { Test-Path $_ }
if ($add) { $env:PATH = (@($add) -join ';') + ";$env:PATH" }
