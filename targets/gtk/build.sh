#!/usr/bin/env bash
# Run by build.ps1 in an MSYS2 UCRT64 login shell, in this folder, with WINOP_GTK_WORK = an empty work folder.
# Writes $WINOP_GTK_WORK/stage: the relocatable bin/ lib/ share/ tree of GtkTarget.exe. GLib, GTK and gdk-pixbuf find
# their data relative to the folder above the bin/ that holds their DLLs, so the tree runs from anywhere, without MSYS2.
# share/licenses holds the licenses of the MSYS2 packages the tree comes from (PACKAGES.txt lists them).
set -euo pipefail
[ "${MSYSTEM:-}" = UCRT64 ] || { echo "run in MSYS2 UCRT64 (MSYSTEM=$MSYSTEM)" >&2; exit 1; }
work=$(cygpath -u "$WINOP_GTK_WORK")
prefix=$MINGW_PREFIX # /ucrt64
stage=$work/stage
obj=$work/obj
mkdir -p "$stage/bin" "$obj"

# The exe, with app.manifest (PerMonitorV2) as its manifest resource
windres app.rc -O coff -o "$obj/app.res.o"
gcc -std=gnu17 -O2 -Wall -mwindows -I../../shared/native -o "$stage/bin/GtkTarget.exe" main.c "$obj/app.res.o" \
    $(pkg-config --cflags --libs gtk4) -lcomctl32

# gdk-pixbuf loaders and their cache (its paths are relative to the prefix; the LoaderDir comment is an absolute path).
# Not the SVG loader: GTK 4.24 renders SVG (icons included) itself, and the loader would add librsvg and libxml2 (13 MB)
pixbuf=lib/gdk-pixbuf-2.0/2.10.0
mkdir -p "$stage/$pixbuf/loaders"
for l in "$prefix/$pixbuf"/loaders/*.dll; do
    case "$(basename "$l")" in *svg*) ;; *) cp "$l" "$stage/$pixbuf/loaders/" ;; esac
done
grep -v '^# LoaderDir' "$prefix/$pixbuf/loaders.cache" | awk -v RS= -v ORS='\n\n' '!/svg\.dll"/' > "$stage/$pixbuf/loaders.cache"

# Every DLL the exe and the loaders load, recursively, that comes from the UCRT64 prefix (not Windows' own).
# ntldd's output is read whole before copying: a DLL it finds next to the module has an empty path
deps=$(ntldd -R "$stage/bin/GtkTarget.exe" "$stage/$pixbuf"/loaders/*.dll | tr -d '\r')
while IFS= read -r dll; do
    [ -n "$dll" ] || continue
    u=$(cygpath -u "$dll")
    case "${u,,}" in "${prefix,,}"/bin/*) cp -u "$u" "$stage/bin/" ;; esac
done < <(sed -n 's/^[[:space:]]*[^[:space:]]* => \(.*\) (0x[0-9a-fA-F]*)$/\1/p' <<< "$deps")
missing=$(grep -i '^[[:space:]]*lib[^[:space:]]* => not found' <<< "$deps" || true)
[ -z "$missing" ] || { echo "unresolved DLLs: $missing" >&2; exit 1; }

# GTK's GSettings schemas, compiled (GLib reads share/glib-2.0/schemas/gschemas.compiled)
mkdir -p "$obj/schemas" "$stage/share/glib-2.0/schemas"
cp "$prefix"/share/glib-2.0/schemas/org.gtk.gtk4.*.gschema.xml "$obj/schemas/"
glib-compile-schemas --strict --targetdir="$stage/share/glib-2.0/schemas" "$obj/schemas"

# Icon themes: hicolor (the required fallback, index only) and Adwaita without its cursors (GDK uses the Windows
# cursors), each with a fresh icon cache
icons=$stage/share/icons
mkdir -p "$icons/hicolor" "$icons/Adwaita"
cp "$prefix/share/icons/hicolor/index.theme" "$icons/hicolor/"
cp "$prefix/share/icons/Adwaita/index.theme" "$icons/Adwaita/"
cp -r "$prefix/share/icons/Adwaita"/{16x16,scalable,symbolic} "$icons/Adwaita/"
gtk4-update-icon-cache -q -f -t "$icons/hicolor"
gtk4-update-icon-cache -q -f -t "$icons/Adwaita"

# Licenses, in share/licenses: every MSYS2 package a file of the tree comes from (pacman -Qo), with its version, license,
# where its source is, and the license folder it installs (share/licenses/<name>, copied), listed in PACKAGES.txt
lic=$stage/share/licenses
mkdir -p "$lic"
cp ../../shared/licenses/LGPL-2.1.txt "$lic/"
from=()
for f in "$stage"/bin/*.dll "$stage/$pixbuf"/loaders/*.dll; do from+=("$prefix/${f#"$stage"/}"); done
from+=("$prefix/share/icons/hicolor/index.theme" "$prefix/share/icons/Adwaita/index.theme" "$prefix"/share/glib-2.0/schemas/org.gtk.gtk4.*.gschema.xml)
pkgs=$(pacman -Qqo "${from[@]}" | sort -u)
{
    echo "The MSYS2 UCRT64 packages the files of this tree come from (bin/*.dll, the gdk-pixbuf loaders, the icon themes and"
    echo "GSettings schemas), unmodified binaries. For each: its version, license (SPDX), upstream URL, the exact source"
    echo "(MSYS2 source package of that version, with the upstream source and MSYS2's build recipe and patches), the recipe"
    echo "in MSYS2's MINGW-packages repository, and the folder here with the license files the package installs."
    echo "LGPL-2.1.txt here is the GNU LGPL version 2.1 text, for the LGPL-2.1 packages that install no license files."
    echo
    for p in $pkgs; do
        desc=$(echo /var/lib/pacman/local/"$p"-"$(pacman -Q "$p" | cut -d' ' -f2)"/desc)
        field() { awk -v k="%$1%" '$0 == k { f = 1; next } /^$/ { f = 0 } f' "$desc"; }
        name=${p#"$MINGW_PACKAGE_PREFIX"-}
        version=$(field VERSION); base=$(field BASE)
        echo "$p $version"
        echo "  License: $(field LICENSE | sed 's/^spdx://' | paste -sd ';' - | sed 's/;/; /g')"
        echo "  Upstream: $(field URL)"
        echo "  Source: https://repo.msys2.org/mingw/sources/$base-$version.src.tar.zst"
        echo "  Recipe: https://github.com/msys2/MINGW-packages/tree/master/$base"
        if [ -d "$prefix/share/licenses/$name" ]; then
            cp -r "$prefix/share/licenses/$name" "$lic/"
            echo "  License files: share/licenses/$name/"
        else
            echo "  License files: none installed by the package (see its source)"
        fi
        echo
    done
} > "$lic/PACKAGES.txt"
