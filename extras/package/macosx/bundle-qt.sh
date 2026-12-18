#!/bin/bash
# Turns an installed Qt build of VLC into "VLC Redesign.app" and a disk image
# holding it. The app is signed ad hoc, so macOS asks before the first start.
#
# Usage: bundle-qt.sh PREFIX QTDIR VERSION OUTDIR DMG

set -eo pipefail

prefix=$1
qtdir=$2
version=$3
out=$4
dmg=$5
src=$(cd "$(dirname "$0")/../../.." && pwd)

name="VLC Redesign"
app=$out/$name.app
contents=$app/Contents
frameworks=$contents/Frameworks
bundled=@executable_path/../Frameworks

die() { echo "$*" >&2; exit 1; }
macho() { file -b "$1" | grep -q 'Mach-O'; }
rpaths() { otool -l "$1" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }'; }

rm -rf "$app"
mkdir -p "$contents/MacOS" "$frameworks/plugins" "$contents/Resources/share"

# Where VLC looks inside a bundle (src/darwin/dirs.m): helpers next to the
# executable, libraries and plugins in Frameworks, data in Resources/share.
# The compiled Lua scripts go with the data, since anything in MacOS that is
# not a program breaks the app's signature.
# Autotools installs the executable as vlc-osx, Meson as vlc.
exe=$prefix/bin/vlc
[ -x "$exe" ] || exe=$prefix/bin/vlc-osx
cp "$exe" "$contents/MacOS/VLC"
# The Qt interface starts vlc-qt-check first and quietly steps aside when
# it is missing.
for helper in vlc-qt-check vlc-preparser; do
    [ -x "$prefix/libexec/vlc/$helper" ] || die "$helper was not installed"
    cp "$prefix/libexec/vlc/$helper" "$contents/MacOS/"
done
cp -R "$prefix/lib/vlc/plugins/." "$frameworks/plugins/"
find "$frameworks/plugins" -type f ! -name '*.dylib' -delete
[ -f "$frameworks/plugins/gui/libqt_plugin.dylib" ] || die "the Qt interface plugin is missing"
cp -R "$prefix/share/vlc/." "$contents/Resources/share/"
if [ -d "$prefix/libexec/vlc/lua" ]; then
    mkdir -p "$contents/Resources/share/lua"
    cp -R "$prefix/libexec/vlc/lua/." "$contents/Resources/share/lua/"
fi
if [ -d "$prefix/share/locale" ]; then
    cp -R "$prefix/share/locale" "$contents/Resources/share/"
fi
cp "$src/modules/gui/macosx/Resources/App-Icons/VLC.icns" "$contents/Resources/"

cat > "$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleAllowMixedLocalizations</key>
	<true/>
	<key>CFBundleExecutable</key>
	<string>VLC</string>
	<key>CFBundleIconFile</key>
	<string>VLC.icns</string>
	<key>CFBundleIdentifier</key>
	<string>io.github.junkerderprovinz.VLCRedesign</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$name</string>
	<key>CFBundleDisplayName</key>
	<string>$name</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$version</string>
	<key>CFBundleVersion</key>
	<string>$version</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.video</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSRequiresAquaSystemAppearance</key>
	<false/>
	<key>NSSupportsAutomaticGraphicsSwitching</key>
	<true/>
	<key>NSLocalNetworkUsageDescription</key>
	<string>$name looks for media servers and shared media on your local network.</string>
	<key>NSCameraUsageDescription</key>
	<string>$name uses the camera when you open it as a capture device.</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>$name uses the microphone when you open it as a capture device.</string>
	<key>NSDesktopFolderUsageDescription</key>
	<string>$name opens and lists media in this folder when you ask it to.</string>
	<key>NSDocumentsFolderUsageDescription</key>
	<string>$name opens and lists media in this folder when you ask it to.</string>
	<key>NSDownloadsFolderUsageDescription</key>
	<string>$name opens and lists media in this folder when you ask it to.</string>
	<key>NSNetworkVolumesUsageDescription</key>
	<string>$name opens and lists media on network volumes when you ask it to.</string>
	<key>NSRemovableVolumesUsageDescription</key>
	<string>$name opens and lists media on removable volumes when you ask it to.</string>
</dict>
</plist>
EOF
plutil -lint "$contents/Info.plist" > /dev/null
printf 'APPL????' > "$contents/PkgInfo"

# Copy every library outside the system into Frameworks and point the
# binaries at the copies. Each queue line holds a bundled file and the path
# it came from, which @loader_path and @rpath in its load commands refer to.
# A build configured for / names its libraries by their final path, which
# lies under PREFIX here.
# Qt is left to macdeployqt, which also brings its plugins and QML modules.
queue=$(mktemp)
qt_users=$(mktemp)
enqueue() { printf '%s\t%s\n' "$1" "$2" >> "$queue"; }

resolve() {
    local dep=$1 from=$2 dir r
    dir=$(dirname "$from")
    case $dep in
        @loader_path/*)
            echo "$dir/${dep#@loader_path/}"
            return ;;
        @rpath/*)
            for r in $(rpaths "$from") "$prefix/lib"; do
                r=${r/#@loader_path/$dir}
                [ -e "$r/${dep#@rpath/}" ] && { echo "$r/${dep#@rpath/}"; return; }
                [ -e "$prefix$r/${dep#@rpath/}" ] && { echo "$prefix$r/${dep#@rpath/}"; return; }
            done ;;
        *)
            [ -e "$dep" ] && { echo "$dep"; return; }
            [ -e "$prefix$dep" ] && { echo "$prefix$dep"; return; } ;;
    esac
    die "cannot find $dep, which $from loads"
}

enqueue "$contents/MacOS/VLC" "$exe"
for helper in vlc-qt-check vlc-preparser; do
    enqueue "$contents/MacOS/$helper" "$prefix/libexec/vlc/$helper"
done
while IFS= read -r -d '' f; do
    enqueue "$f" "$prefix/lib/vlc/plugins/${f#"$frameworks/plugins/"}"
done < <(find "$frameworks/plugins" -name '*.dylib' -print0)

n=1
while line=$(sed -n "${n}p" "$queue") && [ -n "$line" ]; do
    n=$((n + 1))
    file=${line%%	*}
    from=${line#*	}
    chmod u+w "$file"
    id=$(otool -D "$file" | tail -n +2)
    case $id in
        /*)
            id=@rpath/$(basename "$id")
            install_name_tool -id "$id" "$file" ;;
    esac
    for dep in $(otool -L "$file" | tail -n +2 | awk '{ print $1 }'); do
        [ "$dep" = "$id" ] && continue
        case $dep in
            /usr/lib/*|/System/*|@executable_path/*) continue ;;
            *Qt*.framework/*)
                echo "$file" >> "$qt_users"
                continue ;;
        esac
        real=$(resolve "$dep" "$from")
        base=$(basename "$dep")
        if [ ! -e "$frameworks/$base" ]; then
            cp -L "$real" "$frameworks/$base"
            chmod u+w "$frameworks/$base"
            install_name_tool -id "$bundled/$base" "$frameworks/$base"
            enqueue "$frameworks/$base" "$real"
        fi
        install_name_tool -change "$dep" "$bundled/$base" "$file"
    done
    for r in $(rpaths "$file"); do
        install_name_tool -delete_rpath "$r" "$file"
    done
done

executables=()
while IFS= read -r f; do
    executables+=("-executable=$f")
done < <(sort -u "$qt_users")
rm -f "$queue" "$qt_users"
for f in "${executables[@]#-executable=}"; do
    install_name_tool -add_rpath "$qtdir/lib" "$f"
done
"$qtdir/bin/macdeployqt" "$app" -qmldir="$src/modules/gui/qt" "${executables[@]}" \
    -libpath="$qtdir/lib" -always-overwrite -verbose=1
[ -d "$frameworks/QtQuick.framework" ] || die "macdeployqt did not deploy Qt Quick"
# The SQL drivers link libraries of the build machine, and the interface
# uses none of them.
rm -rf "$contents/PlugIns/sqldrivers"

# Whatever still names Qt's download gets the bundled framework instead.
while IFS= read -r -d '' f; do
    macho "$f" || continue
    for dep in $(otool -L "$f" | tail -n +2 | awk '{ print $1 }'); do
        case $dep in
            "$qtdir"/lib/*)
                [ -e "$frameworks/${dep#"$qtdir"/lib/}" ] || die "$dep was not deployed"
                install_name_tool -change "$dep" "@rpath/${dep#"$qtdir"/lib/}" "$f" ;;
        esac
    done
    for r in $(rpaths "$f"); do
        case $r in @*) ;; *) install_name_tool -delete_rpath "$r" "$f" ;; esac
    done
done < <(find "$contents" -type f \( -perm -u+x -o -name '*.dylib' \) -print0)
for f in "$contents/MacOS/VLC" "${executables[@]#-executable=}"; do
    rpaths "$f" | grep -qxF "$bundled" || install_name_tool -add_rpath "$bundled" "$f"
done

leaks=$(find "$contents" -type f \( -perm -u+x -o -name '*.dylib' \) -print0 \
        | xargs -0 otool -L 2>/dev/null | awk '/^\t/ { print $1 }' \
        | grep -E "^($prefix|$qtdir|/lib/|/opt/homebrew|/usr/local)" | sort -u || true)
[ -z "$leaks" ] || die "binaries still load libraries from outside the app: $leaks"

# The app runs where its most demanding library runs.
minos=$(mktemp)
while IFS= read -r -d '' f; do
    if macho "$f"; then
        otool -l "$f" | awk -v f="${f#"$contents/"}" '$1 == "minos" { print $2 "\t" f }'
    fi
done < <(find "$contents" -type f \( -perm -u+x -o -name '*.dylib' \) -print0) > "$minos"
minimum=$(cut -f1 "$minos" | sort -V | tail -n 1)
[ -n "$minimum" ] || die "no minimum macOS version in the app's binaries"
plutil -insert LSMinimumSystemVersion -string "$minimum" "$contents/Info.plist"
echo "macOS $minimum or later, as for:"
awk -F '\t' -v m="$minimum" '$1 == m && n++ < 20 { print "  " $2 }' "$minos"
rm -f "$minos"

# Changing load commands breaks the signatures, and Apple silicon runs no
# unsigned code, so every binary is signed again before the app itself.
while IFS= read -r -d '' f; do
    macho "$f" && codesign --force --sign - "$f"
done < <(find "$contents" -type f \( -perm -u+x -o -name '*.dylib' \) ! -path "$contents/MacOS/VLC" -print0)
for f in "$frameworks"/*.framework; do
    codesign --force --sign - "$f"
done
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
du -sh "$app"

stage=$(mktemp -d)
ditto "$app" "$stage/$name.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
# hdiutil now and then fails with "Resource busy" on CI machines.
for attempt in 1 2 3; do
    hdiutil create -volname "$name" -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg" && break
    [ "$attempt" = 3 ] && die "hdiutil failed"
    sleep 5
done
rm -rf "$stage"
