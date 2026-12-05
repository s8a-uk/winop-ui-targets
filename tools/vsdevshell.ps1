# Enters the Visual Studio developer shell (x64 host and target) in the calling PowerShell session, so cl, link, rc,
# cmake and ninja are on PATH. Dot-source it from a target's build.ps1:
#   . (Join-Path $PSScriptRoot '..\..\tools\vsdevshell.ps1') -Requires Microsoft.VisualStudio.Component.VC.ATLMFC
# Always requires the C++ x64 tools; -Requires adds more component ids. Fails with the missing ids when no instance has them.
param([string[]]$Requires = @())
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw 'Visual Studio (or its Build Tools) is not installed: vswhere.exe was not found' }
$ids = @('Microsoft.VisualStudio.Component.VC.Tools.x86.x64') + $Requires
$vs = & $vswhere -latest -products * -requires $ids -property installationPath | Select-Object -First 1
if (-not $vs) { throw "no Visual Studio instance has $($ids -join ', ')" }
& (Join-Path $vs 'Common7\Tools\Launch-VsDevShell.ps1') -VsInstallationPath $vs -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null
