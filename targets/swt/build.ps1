# Builds the SWT target into -Out: SwtTarget.exe (jpackage launcher), app\ (SwtTarget.jar, swt.jar and SWT's native
# libraries), runtime\ (jlink: java.base; SWT needs java.desktop only for SWT_AWT, which is not used) and target.json.
# Windows only; needs a JDK 22+ in $env:JAVA_HOME and the pinned SWT (win32 x86_64) swt.jar in $env:SWT_JAR
# (toolchain.json; tools\env.ps1 and CI set it).
# usage: powershell -NoProfile -ExecutionPolicy Bypass -File targets\swt\build.ps1 -Out <dir>
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
if (-not $env:SWT_JAR) { throw 'SWT_JAR is not set: the path of the pinned SWT swt.jar (win32 x86_64, toolchain.json)' }
if (-not (Test-Path -PathType Leaf $env:SWT_JAR)) { throw "SWT_JAR: $env:SWT_JAR not found" }
$swt = (Resolve-Path $env:SWT_JAR).Path

# SWT's native libraries, next to the jars in app\ and loaded from there (swt.library.path), so that SWT does not
# extract them from swt.jar into the user's profile (~\.swt). Not WebView2Loader (Browser), swt-wgl (OpenGL), swt-awt
$natives = Join-Path ([IO.Path]::GetTempPath()) ('winop-swt-natives-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $natives | Out-Null
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($swt)
    try {
        $dlls = foreach ($e in $zip.Entries) {
            if ($e.FullName -match '^swt-(win32|gdip-win32|osversion-win32)-\d+r\d+\.dll$') {
                $f = Join-Path $natives $e.FullName
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $f)
                $f
            }
        }
    } finally {
        $zip.Dispose()
    }
    if (@($dlls).Count -ne 3) { throw "${swt}: expected swt-win32, swt-gdip-win32 and swt-osversion-win32 DLLs (is it the win32 x86_64 swt.jar?)" }

    & (Join-Path $PSScriptRoot '..\..\shared\java\build-java.ps1') -Out $Out -Name SwtTarget `
        -Source (Join-Path $PSScriptRoot 'src') -MainClass winop.targets.swt.SwtTarget `
        -Modules java.base -ClassPath $swt -AppFiles $dlls `
        -JavaOptions '--enable-native-access=ALL-UNNAMED', '-Dswt.library.path=$APPDIR', '-Dswt.autoScale.updateOnRuntime=true' `
        -TargetJson (Join-Path $PSScriptRoot 'target.json')

    # licenses\swt: SWT's about.html (EPL-2.0, where its source is) and the about_files it refers to, from swt.jar
    $lic = Join-Path ([IO.Path]::GetFullPath($Out)) 'licenses\swt'
    New-Item -ItemType Directory -Force $lic | Out-Null
    $zip = [IO.Compression.ZipFile]::OpenRead($swt)
    try {
        foreach ($e in $zip.Entries) {
            if ($e.FullName -notmatch '^(about\.html|about_files/[^/]+)$') { continue }
            $f = Join-Path $lic ($e.FullName -replace '/', '\')
            New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $f, $true)
        }
    } finally {
        $zip.Dispose()
    }
} finally {
    Remove-Item -Recurse -Force $natives -ErrorAction SilentlyContinue
}
