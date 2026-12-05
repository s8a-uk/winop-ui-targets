# Third-party notices

The source code in this repository is licensed under the MIT License ([LICENSE](LICENSE)). The release zips
(`<name>.zip`, one per target) are not just this code: each holds a built target with the runtimes and libraries it
needs, and those stay under their own licenses. This file lists, per zip, what third-party software it bundles, its
version where known, its license (SPDX identifier) and where its license texts are in the zip. For the components
under the GPL or LGPL (and other licenses that ask for it) it says where their source code is.

Every output folder of every zip has a `licenses\` folder with this file and `winop-ui-targets-LICENSE.txt` (this
repository's MIT License); the third-party license texts are in the places named below, written by the target's build.
Versions come from [toolchain.json](toolchain.json), [global.json](global.json) and the lock and project files at the
time of writing; the files generated at build time (`PACKAGES.txt`, `RUST-CRATES.txt`, `Qt-attributions.txt`) list
what a given build actually bundled.

## Microsoft runtimes (several zips)

| Zip | Component | License | Notes |
|---|---|---|---|
| `win32`, `mfc` | MSVC C runtime (and MFC for `mfc`), linked statically | Microsoft Visual Studio license terms (Distributable Code) | No separate notice file |
| `qt`, `qtquick` | MSVC runtime DLLs (`vcruntime140*.dll`, `msvcp140*.dll`, `concrt140.dll`, `vccorlib140.dll`), app-local | Microsoft Visual C++ Redistributable, distributable under the Visual Studio license terms | From the Visual Studio used to build |
| `tkinter` | `VCRUNTIME140.dll`, `ucrtbase.dll`, `api-ms-win-*.dll` (Universal CRT), collected by PyInstaller | Microsoft Distributable Code / Windows SDK redistributable terms | See also `licenses\Python-LICENSE.txt` ("Additional Conditions for this Windows binary build") |
| `electron` | `d3dcompiler_47.dll` | Microsoft redistributable (Windows SDK) | Shipped in Electron's prebuilt dist |
| `uwp` | `Dependencies\Microsoft.VCLibs.x64.14.00.appx` | Microsoft Visual C++ runtime framework package, Visual Studio license terms | From Visual Studio's UWP tooling |

## .NET targets: `winforms`, `wpf`, `special`, `avalonia`, `webview2`, `winui3`

Self-contained publishes: the .NET runtime is in the folder. `licenses\nuget\PACKAGES.txt` lists every runtime pack and
NuGet package of the published `.deps.json` with its version, license, copyright and the license files copied next to it.

| Component | Version | License | Zips | Texts in the zip |
|---|---|---|---|---|
| .NET runtime (Microsoft.NETCore.App) | 10.0.15 (SDK 10.0.404 line, global.json) | MIT | all six | `licenses\nuget\Microsoft.NETCore.App.Runtime.win-x64.*\LICENSE.TXT`, `THIRD-PARTY-NOTICES.TXT` |
| Windows Desktop runtime (WinForms, WPF) | 10.0.15 | MIT | `winforms`, `wpf`, `special`, `webview2` | `licenses\nuget\Microsoft.WindowsDesktop.App.Runtime.win-x64.*\LICENSE`. The runtime pack has no third-party notices file; see [dotnet/winforms](https://github.com/dotnet/winforms/blob/main/THIRD-PARTY-NOTICES.TXT) and [dotnet/wpf](https://github.com/dotnet/wpf/blob/main/THIRD-PARTY-NOTICES.TXT) |
| Avalonia (and Avalonia.Desktop, .Skia, .Win32, .Themes.Fluent, ...) | 12.2.1 | MIT | `avalonia` | No license file in the packages: `PACKAGES.txt` has the MIT text and copyright |
| SkiaSharp, HarfBuzzSharp (with native Skia, HarfBuzz) | 3.119.4, 8.3.1.3 | MIT (third-party notices included) | `avalonia` | `licenses\nuget\SkiaSharp.*\`, `HarfBuzzSharp.*\` |
| ANGLE (`av_libglesv2.dll`, Avalonia.Angle.Windows.Natives) | 2.1.27548.20260419 | BSD-3-Clause | `avalonia` | `licenses\nuget\Avalonia.Angle.Windows.Natives.*\LICENSE` |
| MicroCom.Runtime, Tmds.DBus.Protocol | 0.11.7, 0.94.1 | MIT | `avalonia` | In `PACKAGES.txt` |
| WebView2 SDK (`WebView2Loader.dll`, .NET wrappers) | 1.0.4370.26 (`webview2`), 1.0.3719.77 (`winui3`) | Microsoft BSD-style license (LicenseRef) | `webview2`, `winui3` | `licenses\nuget\Microsoft.Web.WebView2.*\LICENSE.txt`, `NOTICE.txt` |
| Windows App SDK (WinUI 3 and Foundation, self-contained) | 2.7.0 | Microsoft Software License Terms (LicenseRef) | `winui3` | `licenses\nuget\Microsoft.WindowsAppSDK.*\license.txt`, `NOTICE.txt` |
| Microsoft.Windows.AI.MachineLearning, System.Numerics.Tensors | 2.5.96, 9.0.0 | Microsoft license (LicenseRef); MIT | `winui3` | `licenses\nuget\...` |
| C#/WinRT projection of the Windows SDK (Microsoft.Windows.SDK.NET.Ref) | 10.0.26100.87 | Windows SDK license (https://aka.ms/WinSDKLicenseURL) | `winui3` | The package carries no license file; `PACKAGES.txt` names the URL |

The WebView2 Runtime itself is not bundled (Windows provides it).

## `uwp`

An unsigned MSIX compiled with .NET Native, plus the framework packages it depends on. `licenses\nuget\PACKAGES.txt`
lists the NuGet packages it was built from: Microsoft.NETCore.UniversalWindowsPlatform 6.2.15 and the packages it
brings (MIT; their `LICENSE.TXT` and `THIRD-PARTY-NOTICES.TXT` are copied, each distinct text once) and the .NET
Native compiler and shared library packages (license:
https://github.com/Microsoft/dotnet/blob/master/releases/UWP/LICENSE.TXT; these packages carry no license file). The
license files sit next to the package, not inside it. `Dependencies\Microsoft.NET.Native.Framework.2.3.appx` and
`Microsoft.NET.Native.Runtime.2.3.appx` are Microsoft's .NET Native framework packages under the same terms.

## `flutter`

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| Flutter engine (`flutter_windows.dll`, with Skia, ICU, Dart VM, BoringSSL, ...) and framework | Flutter 3.50.1 (engine 4d35714800b9), Dart 3.14.0 | BSD-3-Clause and the licenses of its third-party code | `data\flutter_assets\NOTICES.Z` (gzip; what the app's license page reads) and the same text in `licenses\flutter-NOTICES.txt` |
| Dart package `ffi` | 2.2.0 (pubspec.yaml) | BSD-3-Clause | In the same NOTICES |
| Windows runner (generated by `flutter create`, patched) | Flutter 3.50.1 | BSD-3-Clause (Flutter's template) | In the same NOTICES (Flutter's license) |

## `qt`, `qtquick`

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| Qt (qtbase; `qtquick` also qtdeclarative; both qtsvg) | 6.12.1, the Qt Company's MSVC 2022 x64 binaries, unmodified | LGPL-3.0-only (Qt is offered as LicenseRef-Qt-Commercial OR LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only; used here under LGPL-3.0) | `licenses\qt\LGPL-3.0.txt`, `licenses\qt\GPL-3.0.txt` |
| Third-party code inside the Qt DLLs and plugins (PCRE2, zlib, libpng, libjpeg-turbo, FreeType, HarfBuzz, double-conversion, md4c, Unicode data, ...) | As listed | BSD-3-Clause, MIT, Zlib, FTL, IJG, Unicode-3.0, Apache-2.0 and others | `licenses\qt\Qt-attributions.txt`, generated from Qt's SBOMs (`sbom\*.spdx.json` of the Qt install): each component's version, license, copyright and origin, and the texts of the custom (LicenseRef-) licenses. Standard license texts: https://spdx.org/licenses/ |

Source code of Qt 6.12.1: `qt-everywhere-src-6.12.1` at https://download.qt.io/official_releases/qt/6.12/6.12.1/single/
(moved to https://download.qt.io/archive/qt/6.12/6.12.1/single/ once superseded), or per module at
https://code.qt.io/cgit/qt/ (tag `v6.12.1`). The Qt DLLs are separate files and can be replaced by the user.

## `electron`

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| Electron (prebuilt dist, `electron.exe` renamed `WinOpElectronTarget.exe`) | 45.6.1 (package-lock.json) | MIT | `LICENSE` (Electron's, next to the exe) |
| Chromium 156.0.8078.129, Node.js 24.23.0, V8 and their third-party code (SwiftShader, Vulkan loader, DirectX Shader Compiler, ICU, ...) | As built into Electron 45.6.1 | BSD-3-Clause, MIT and others | `LICENSES.chromium.html` (next to the exe) |
| FFmpeg (`ffmpeg.dll`, Chromium's FFmpeg build without proprietary codecs) | Chromium's third_party/ffmpeg for 156.0.8078.129 | LGPL-2.1-or-later | `LICENSES.chromium.html` (section "ffmpeg") |

The app in `resources\app` is this repository's code; no npm packages are bundled besides Electron itself. Source
code: Electron https://github.com/electron/electron/tree/v45.6.1; Chromium
https://chromium.googlesource.com/chromium/src/+/refs/tags/156.0.8078.129; FFmpeg
https://chromium.googlesource.com/chromium/third_party/ffmpeg at the revision Chromium's `DEPS` pins for that tag.

## `tauri`

One exe; everything is linked statically.

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| Rust crates of Cargo.lock: tauri 2.13.0, tauri-build 2.8.0, serde_json 1.0.154 and their dependencies (230 crates, 21 of them proc-macros used at build time only) | Cargo.lock | Mostly MIT OR Apache-2.0; also MIT, Unicode-3.0 (ICU4X crates), Unlicense OR MIT, Zlib, BSD-3-Clause, MPL-2.0 (cssparser, selectors, dtoa-short, option-ext) | `licenses\RUST-CRATES.txt`: each crate with version, license and repository, then the license texts the crates carry |
| Rust standard library | Rust 1.100.1 | MIT OR Apache-2.0, with third-party parts | `licenses\rust-std\COPYRIGHT-library.html`, `licenses\rust-std\licenses\` |
| WebView2 loader (`WebView2LoaderStatic.lib` of the WebView2 SDK 1.0.3800.47, shipped in the crate webview2-com-sys 0.39.1) | 1.0.3800.47 | Microsoft BSD-style license (LicenseRef) | `licenses\WebView2-SDK-LICENSE.txt` |

The MPL-2.0 crates are unmodified; their source is on crates.io (and in each crate's repository in `RUST-CRATES.txt`).
Five crates (alloc-stdlib, selectors, webview2-com, webview2-com-macros, webview2-com-sys) carry no license file;
`RUST-CRATES.txt` gives their declared license. The WebView2 Runtime is not bundled.

## `swing`, `javafx`, `swt`

jpackage app-images with a jlink'ed runtime of Azul Zulu 27.30+201 (OpenJDK 27.0.1.1; `javafx`: also OpenJFX 27.0.1).

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| OpenJDK runtime modules (and the jpackage launcher) | 27.0.1.1 (Zulu 27.30+201) | GPL-2.0-only WITH Classpath-exception-2.0, with third-party parts per module | `runtime\legal\<module>\` (LICENSE, ASSEMBLY_EXCEPTION, ADDITIONAL_LICENSE_INFO and the third-party notices); Azul's `DISCLAIMER`, `readme.txt` and `release` in `licenses\jdk\` |
| OpenJFX modules (`javafx` only) | 27.0.1 | GPL-2.0-only WITH Classpath-exception-2.0 | `runtime\legal\javafx.*\`, `licenses\jdk\OPENJFX_LICENSE` |
| Eclipse SWT (`swt` only; `app\swt.jar` and its three native DLLs) | 3.135.0 (Maven Central, toolchain.json) | EPL-2.0, with third-party parts (IJG, PuTTY-derived code) | `licenses\swt\about.html` and `licenses\swt\about_files\` (from swt.jar). The EPL-2.0 text: https://www.eclipse.org/legal/epl-2.0/ |

Source code: Azul offers the source of the OpenJDK-based parts on request (`licenses\jdk\readme.txt`); the upstream
projects are https://openjdk.org and https://openjdk.org/projects/openjfx/. SWT 3.135.0:
https://repo1.maven.org/maven2/org/eclipse/platform/org.eclipse.swt.win32.win32.x86_64/3.135.0/ (sources jar) and
https://github.com/eclipse-platform/eclipse.platform.swt.

## `tkinter`

PyInstaller onedir output with the Python runtime.

| Component | Version | License | Texts in the zip |
|---|---|---|---|
| CPython (python-build-standalone build installed by uv) | 3.15.2 | PSF-2.0 | `licenses\Python-LICENSE.txt` |
| Tcl/Tk (`tcl90.dll`, `tcl9tk90.dll`) | 9.0.4 | TCL | `licenses\Tcl-Tk-license.terms` |
| libtommath (`libtommath.dll`, used by Tcl) | Not recorded in the DLL | Unlicense (public domain dedication) | None needed |
| OpenSSL (`libcrypto-3-x64.dll`, `libssl-3-x64.dll`) | 3.5.10 | Apache-2.0 | `licenses\OpenSSL-LICENSE.txt` |
| libffi (`libffi-8.dll`) | Not recorded in the DLL | MIT | `licenses\libffi-LICENSE.txt` |
| zlib (`zlib1.dll`) | 1.3.2 | Zlib | `licenses\zlib-LICENSE.txt` |
| bzip2, xz/liblzma, zstd, mpdecimal (linked into `_bz2.pyd`, `_lzma.pyd`, `_zstd.pyd`, `_decimal.pyd`) | Not recorded in the build | bzip2-1.0.6, 0BSD, BSD-3-Clause, BSD-2-Clause | `licenses\bzip2-LICENSE.txt`, `xz-COPYING.txt`, `xz-COPYING.0BSD.txt`, `zstd-LICENSE.txt`, `mpdecimal-LICENSE.txt` |
| PyInstaller bootloader (`TkinterTarget.exe`) and runtime hooks | 6.22.3 | GPL-2.0-or-later WITH the PyInstaller bootloader exception (which allows distributing the bundled program under any terms) | `licenses\PyInstaller-COPYING.txt` |

The Python installation this build uses carries only CPython's own `LICENSE.txt`, so the texts of OpenSSL, libffi,
zlib, bzip2, xz, zstd and mpdecimal are kept in this repository (`targets\tkinter\licenses\`, the upstream projects'
license files) and copied by the build; their exact versions in this Python build are not recorded where noted.
PyInstaller source: https://github.com/pyinstaller/pyinstaller/tree/v6.22.3.

## `gtk`

GTK 4 and its dependencies as unmodified DLLs (plus gdk-pixbuf loaders, icon themes and GSettings schemas) from the
MSYS2 UCRT64 packages. MSYS2's packages are rolling releases, so `share\licenses\PACKAGES.txt` (generated at build time
with `pacman -Qo`) is the authoritative list: each package's exact version, license, the URL of its MSYS2 source package
of that exact version, its build recipe and the license folder it installs (copied to `share\licenses\<name>\`;
`share\licenses\LGPL-2.1.txt` serves the LGPL packages that install none). At the time of writing:

| Packages (MSYS2 `mingw-w64-ucrt-x86_64-*`) | Version | License |
|---|---|---|
| gtk4 | 4.24.2 | LGPL-2.1-or-later |
| glib2, gdk-pixbuf2, pango, fribidi, graphite2, libthai, libdatrie, gstreamer, gst-plugins-base, gst-plugins-bad-libs | 2.90.2, 2.44.8, 1.58.2, 1.0.18, 1.3.15, 0.1.30, 0.2.14, 1.28.9 ... | LGPL-2.1-or-later (pango: LGPL-2.1) |
| cairo | 1.18.6 | LGPL-2.1-or-later OR MPL-1.1 |
| gettext-runtime (libintl), libiconv | 1.0, 1.19.1 | LGPL-2.1-or-later (libraries) |
| harfbuzz, freetype, fontconfig, pixman, libpng, libjpeg-turbo, libtiff, libwebp, libdeflate, lerc, jbigkit, zlib, xz, zstd, bzip2, brotli, expat, libffi, pcre2, graphene, libepoxy, orc, vulkan-loader | Per PACKAGES.txt | MIT, FTL OR GPL-2.0-or-later, BSD-3-Clause, Zlib, Apache-2.0, custom permissive; jbigkit GPL-2.0 |
| lzo2 (used by cairo) | 2.10 | GPL-2.0-or-later |
| adwaita-icon-theme, hicolor-icon-theme | 51.0, 0.18 | LGPL-3.0-or-later OR CC-BY-SA-3.0; GPL-2.0-or-later |
| GCC runtime (libgcc, libstdc++), winpthreads | 16.2.0, 14.0.0 | GPL-3.0-or-later WITH GCC-exception-3.1; MIT AND BSD-3-Clause |

Source code: every package's exact source (upstream source, MSYS2's build recipe and patches) is
`https://repo.msys2.org/mingw/sources/<base>-<version>.src.tar.zst`, as `PACKAGES.txt` spells out per package; the
recipes are in https://github.com/msys2/MINGW-packages. lzo2 and jbigkit are under the GPL: their source is available
the same way, and the source of this repository's own code (MIT, GPL-compatible) is this repository.

## `win32`, `mfc`

No third-party code besides the statically linked Microsoft runtime above.
