#!/bin/bash
# Builds VLC with the Qt interface the way build.sh builds the Cocoa one, on
# VideoLAN's prebuilt contribs for this tree, and installs it into PREFIX.
#
# Usage: build-qt.sh QTDIR PREFIX

set -eo pipefail

qtdir=$1
prefix=$2
root=$(cd "$(dirname "$0")/../../.." && pwd)
build=$root/build-macos
jobs=$(sysctl -n hw.ncpu)
# The revision whose contribs this fork keeps, as in the Windows build.
contrib_sha=c4e7f2201a42fa886ee3748f8acad6f639161afd
# Qt 6.8 runs on macOS 12 and later.
min_macos=12.0

# VideoLAN names its contrib archives after this kernel version.
export VLC_FORCE_KERNELVERSION=19
source "$root/extras/package/macosx/env.build.sh" none
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
BUILD_TRIPLET=$(vlcGetBuildTriplet)
HOST_TRIPLET=$(vlcGetHostTriplet)
vlcSetBaseEnvironment

# ftpmirror.gnu.org hands out a random mirror, some with expired
# certificates, and ftp.gnu.org at times does not answer the runners. The
# first server that has the tools' m4 is used; every download is checked
# against its SHA-512 sum either way.
m4=m4/m4-$(sed -n 's/^M4_VERSION=//p' "$root/extras/tools/packages.mak").tar.gz
for GNU in https://mirrors.kernel.org/gnu https://ftp.gnu.org/gnu https://ftpmirror.gnu.org/gnu; do
    curl -fsIL --connect-timeout 20 --max-time 60 -o /dev/null "$GNU/$m4" && break
done
echo "GNU packages from $GNU"
export GNU
(cd "$root/extras/tools" && ./bootstrap && make -j"$jobs" GNU="$GNU")

vlcSetSymbolEnvironment
vlcSetContribEnvironment "$min_macos"
mkdir -p "$build/contrib/contrib-$HOST_TRIPLET"
cd "$build/contrib/contrib-$HOST_TRIPLET"
"$root/contrib/bootstrap" --build="$BUILD_TRIPLET" --host="$HOST_TRIPLET" --enable-sections
make prebuilt PREBUILT_URL="https://artifacts.videolan.org/vlc/macos-$ACTUAL_HOST_ARCH/vlc-contrib-$HOST_TRIPLET-$contrib_sha.tar.zst"
# The archive's pkg-config and libtool files name the SDK of the machine that
# built it, and linking against a missing SDK finds no libm.
find "$build/contrib/$HOST_TRIPLET/lib" \( -name '*.pc' -o -name '*.la' \) -type f -exec \
    sed -E -i '' "s#/Applications/Xcode[^ ]*\.app/Contents/Developer/Platforms/MacOSX\.platform/Developer/SDKs/MacOSX[0-9.]*\.sdk#$SDKROOT#g" {} +
make -j"$jobs" tools
vlcUnsetContribEnvironment
vlcSetLibVLCEnvironment

cd "$root"
./bootstrap
mkdir -p "$build/vlc"
cd "$build/vlc"
# libtool sets OBJC and OBJCXX back to the compilers configure found first,
# without the SDK and minimum version configure added to them, so Objective-C
# would be built for the runner's own macOS. Passed here, the flags are part
# of what configure found.
apple_flags="-isysroot $SDKROOT -mmacosx-version-min=$min_macos"
# The Cocoa interface would win over Qt by priority, and Sparkle would offer
# VideoLAN's VLC as an update. Branch protection marks return addresses as
# signed in the unwind tables, which the macOS unwinder refuses, so no C++
# exception would be caught on Apple silicon.
"$root/extras/package/macosx/configure.sh" \
    --build="$BUILD_TRIPLET" --host="$HOST_TRIPLET" \
    --with-contrib="$build/contrib/$HOST_TRIPLET" \
    --with-macosx-sdk="$SDKROOT" --with-macosx-version-min="$min_macos" \
    --disable-debug --disable-branch-protection \
    --disable-macosx --disable-sparkle --disable-skins2 --disable-ncurses \
    --enable-qt --enable-nls \
    QMAKE6="$qtdir/bin/qmake6" \
    OBJC="$OBJC $apple_flags" OBJCXX="$OBJCXX $apple_flags"
grep -q "^ENABLE_QT_TRUE=''" config.log || { echo "configure left the Qt interface out" >&2; exit 1; }
make -j"$jobs"
make install DESTDIR="$prefix"
