# Checks that the built UWP package installs with nothing but the Dependencies\ next to it, the way a consumer installs
# it, and that it then starts: signs a copy with a throwaway self-signed certificate, trusts that certificate, installs,
# launches it by AUMID and waits for ready=true in its state file, then uninstalls and removes the certificate. For CI (a clean runner, run as administrator): it changes the machine's certificate stores and installs
# frameworks, so do not run it on a machine you care about.
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-uwp-install.ps1 -Target <targets root>\uwp
param([Parameter(Mandatory)][string]$Target)
$ErrorActionPreference = 'Stop'
$Target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Target)
$pkg = @(Get-ChildItem -Path "$Target\*" -File -Include *.msix, *.appx)
if ($pkg.Count -ne 1) { throw "expected one package in $Target, found $($pkg.Count)" }
$deps = @(Get-ChildItem (Join-Path $Target 'Dependencies') -File)

Add-Type -AssemblyName System.IO.Compression.FileSystem
# IApplicationActivationManager: starts a packaged app by AUMID with arguments, as winop-mcp's tests do
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
[ComImport, Guid("2e941141-7f97-4756-ba1d-9decde894a3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IApplicationActivationManager {
    [PreserveSig] int ActivateApplication([MarshalAs(UnmanagedType.LPWStr)] string aumid, [MarshalAs(UnmanagedType.LPWStr)] string args, int options, out uint pid);
}
[ComImport, Guid("45BA127D-10A8-46EA-8AB7-56EA9078943C")] class ApplicationActivationManager { }
public static class UwpActivation {
    public static int Launch(string aumid, string args) {
        uint pid;
        int hr = ((IApplicationActivationManager)new ApplicationActivationManager()).ActivateApplication(aumid, args, 0, out pid);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        return (int)pid;
    }
}
'@
$zip = [IO.Compression.ZipFile]::OpenRead($pkg[0].FullName)
try { $r = New-Object IO.StreamReader($zip.GetEntry('AppxManifest.xml').Open()); try { $manifest = [xml]$r.ReadToEnd() } finally { $r.Dispose() } }
finally { $zip.Dispose() }
$identity = $manifest.Package.Identity

$sdkBin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
$signtool = Get-ChildItem $sdkBin -Directory -Filter '10.*' | Sort-Object { [version]$_.Name } -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $signtool) { throw "signtool.exe was not found under $sdkBin" }

$work = Join-Path ([IO.Path]::GetTempPath()) "uwp-install-$PID"
New-Item -ItemType Directory -Force $work | Out-Null
$signed = Join-Path $work $pkg[0].Name
Copy-Item $pkg[0].FullName $signed
$cert = $null; $trusted = $null; $installed = $false
try {
    $cert = New-SelfSignedCertificate -Type Custom -Subject $identity.Publisher -KeyUsage DigitalSignature -FriendlyName 'winop-ui-targets install check' `
        -CertStoreLocation Cert:\CurrentUser\My -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
    $cer = Join-Path $work 'check.cer'
    Export-Certificate -Cert $cert -FilePath $cer | Out-Null
    $trusted = Import-Certificate -FilePath $cer -CertStoreLocation Cert:\LocalMachine\TrustedPeople
    & $signtool sign /fd SHA256 /sha1 $cert.Thumbprint /s My $signed
    if ($LASTEXITCODE) { throw "signtool failed with $LASTEXITCODE" }

    Write-Host "installing $($identity.Name) $($identity.Version) with $(($deps.Name) -join ', ')"
    Add-AppxPackage -Path $signed -DependencyPath @($deps.FullName)
    $installed = $true
    $app = Get-AppxPackage -Name $identity.Name
    if (-not $app) { throw "$($identity.Name) is not installed after Add-AppxPackage" }
    foreach ($dep in $manifest.Package.Dependencies.PackageDependency) {
        $have = Get-AppxPackage -Name $dep.Name | Where-Object { $_.Architecture -eq 'X64' } | Sort-Object { [version]$_.Version } -Descending | Select-Object -First 1
        Write-Host "  $($dep.Name): needs $($dep.MinVersion), installed $($have.Version)"
    }
    Write-Host "ok   uwp installs from its own Dependencies\ ($($app.PackageFullName))"

    # Launch it as the tests do (by AUMID, protocol arguments) and wait for ready=true in its LocalState
    $manifestJson = Get-Content (Join-Path $Target 'target.json') -Raw | ConvertFrom-Json
    $local = Join-Path $env:LOCALAPPDATA "Packages\$($app.PackageFamilyName)\LocalState"
    $state = Join-Path $local 'install-check.json'
    Remove-Item $state -ErrorAction SilentlyContinue
    $appPid = [UwpActivation]::Launch($manifestJson.aumid, '--state install-check.json --x 100 --y 100')
    $sw = [Diagnostics.Stopwatch]::StartNew(); $s = $null
    while ($sw.ElapsedMilliseconds -lt $manifestJson.startupTimeoutMs) {
        try { $s = Get-Content $state -Raw -ErrorAction Stop | ConvertFrom-Json; if ($s.ready) { break } } catch { $s = $null }
        if (-not (Get-Process -Id $appPid -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $s -or -not $s.ready) {
        $crash = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error'; StartTime = (Get-Date).AddMinutes(-2) } -ErrorAction SilentlyContinue |
            Where-Object { $_.Message -match 'UwpTarget' } | Select-Object -First 1
        throw "uwp did not write ready=true within $($manifestJson.startupTimeoutMs) ms$(if ($crash) { ":`n$($crash.Message)" })"
    }
    if ($s.protocol -ne 1 -or $s.target -ne 'uwp' -or -not $s.hwnd -or $s.pid -ne $appPid) { throw "unexpected state file: $($s | ConvertTo-Json -Compress -Depth 5)" }
    Write-Host "ok   uwp launches and is ready after $($sw.ElapsedMilliseconds) ms (pid $appPid, hwnd $($s.hwnd))"
    Stop-Process -Id $appPid -Force -ErrorAction SilentlyContinue
}
finally {
    if ($installed) { Get-AppxPackage -Name $identity.Name | Remove-AppxPackage }
    if ($trusted) { Remove-Item "Cert:\LocalMachine\TrustedPeople\$($trusted.Thumbprint)" }
    if ($cert) { Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey }
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
