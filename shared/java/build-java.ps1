# Builds one Java target into -Out as a jpackage app-image (<Name>.exe, app\, runtime\ with its legal\) plus licenses\jdk
# (the JDK distribution's notice files) and its target.json. Called by
# targets\swing\build.ps1, targets\javafx\build.ps1 and targets\swt\build.ps1. Uses the JDK of $env:JAVA_HOME only (javac, jar, jlink, jpackage;
# no Maven/Gradle): a JDK 22 or later (FFM API), with the JavaFX jmods for the javafx target (Azul Zulu "jdk+fx").
# The shared protocol code (shared\java\winop\targets) is compiled into every target.
param(
    [Parameter(Mandatory)][string]$Out,
    [Parameter(Mandatory)][string]$Name,        # launcher and image name, e.g. SwingTarget
    [Parameter(Mandatory)][string]$Source,      # the target's source folder
    [Parameter(Mandatory)][string]$MainClass,
    [Parameter(Mandatory)][string[]]$Modules,   # jlink roots; their requirements come along
    [string[]]$JavaOptions = @(),
    [string[]]$ClassPath = @(),                 # library jars (not modules, e.g. SWT): compiled against, copied to app\
                                                # and put on the class path by the main jar's Class-Path
    [string[]]$AppFiles = @(),                  # other files copied to app\ (e.g. native libraries)
    [Parameter(Mandatory)][string]$TargetJson
)
$ErrorActionPreference = 'Stop'
if (-not $env:JAVA_HOME) { throw 'JAVA_HOME is not set (a JDK 22+; Zulu jdk+fx for javafx)' }
$bin = Join-Path $env:JAVA_HOME 'bin'
$jmods = Join-Path $env:JAVA_HOME 'jmods'
foreach ($m in $Modules) {
    if (-not (Test-Path (Join-Path $jmods "$m.jmod"))) { throw "$m.jmod not found in $jmods (JavaFX needs a JDK that bundles it, e.g. Zulu jdk+fx)" }
}
foreach ($f in @($ClassPath) + @($AppFiles)) {
    if (-not (Test-Path -PathType Leaf $f)) { throw "$f not found" }
}
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)

function Invoke-Tool([string]$tool) {
    & (Join-Path $bin "$tool.exe") @args
    if ($LASTEXITCODE) { throw "$tool failed ($LASTEXITCODE)" }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ("winop-$Name-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $work | Out-Null
try {
    # javac reads the source list from an argument file (forward slashes, quoted: spaces are fine)
    $sources = @(Get-ChildItem -Recurse -File -Filter *.java (Join-Path $PSScriptRoot 'winop'), $Source | ForEach-Object FullName)
    $list = Join-Path $work 'sources.txt'
    [IO.File]::WriteAllLines($list, [string[]]($sources | ForEach-Object { '"' + ($_ -replace '\\', '/') + '"' }))
    $classes = Join-Path $work 'classes'
    $cp = @(if ($ClassPath) { '-cp'; ($ClassPath -join ';') })
    Invoke-Tool javac -encoding UTF-8 '-Xlint:all' -d $classes --add-modules ($Modules -join ',') @cp "@$list"

    $jars = Join-Path $work 'input'
    New-Item -ItemType Directory -Force $jars | Out-Null
    $manifest = @()
    if ($ClassPath) {
        # Class-Path: the library jars next to the main jar in app\ (names without spaces)
        $mf = Join-Path $work 'manifest.txt'
        [IO.File]::WriteAllText($mf, 'Class-Path: ' + (($ClassPath | ForEach-Object { Split-Path $_ -Leaf }) -join ' ') + "`r`n")
        $manifest = '--manifest', $mf
    }
    Invoke-Tool jar --create --file (Join-Path $jars "$Name.jar") --main-class $MainClass @manifest -C $classes .
    foreach ($f in @($ClassPath) + @($AppFiles)) { Copy-Item $f $jars }

    # A runtime of just the modules the target needs (the jpackage defaults for a runtime)
    $runtime = Join-Path $work 'runtime'
    Invoke-Tool jlink --module-path $jmods --add-modules ($Modules -join ',') --strip-debug --no-header-files --no-man-pages `
        --strip-native-commands --output $runtime

    # app-image: a GUI-subsystem launcher <Name>.exe, app\<Name>.jar and <Name>.cfg, runtime\
    $dest = Join-Path $work 'image'
    $opts = @($JavaOptions | ForEach-Object { '--java-options'; $_ })
    Invoke-Tool jpackage --type app-image --name $Name --input $jars --main-jar "$Name.jar" --main-class $MainClass `
        --runtime-image $runtime --dest $dest @opts

    if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
    New-Item -ItemType Directory -Force $Out | Out-Null
    Copy-Item (Join-Path $dest "$Name\*") $Out -Recurse -Force
    Copy-Item $TargetJson $Out
    # runtime\legal holds the notices of the modules jlink took; licenses\jdk adds the JDK distribution's own files
    # (Zulu: DISCLAIMER, readme.txt with Azul's offer of the OpenJDK source, release; OPENJFX_LICENSE with JavaFX)
    $jdkFiles = @('DISCLAIMER', 'readme.txt', 'release', 'LICENSE') + @(if ($Modules -match '^javafx\.') { 'OPENJFX_LICENSE' })
    $jdkFiles = @($jdkFiles | ForEach-Object { Join-Path $env:JAVA_HOME $_ } | Where-Object { Test-Path -PathType Leaf $_ })
    if ($jdkFiles.Count) {
        New-Item -ItemType Directory -Force (Join-Path $Out 'licenses\jdk') | Out-Null
        Copy-Item $jdkFiles (Join-Path $Out 'licenses\jdk')
    }
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
