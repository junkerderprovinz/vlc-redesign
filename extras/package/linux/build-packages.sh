#!/bin/bash
# Builds the deb, rpm and Flatpak packages from a finished AppImage, so every
# Linux package ships the bundle the AppImage tests have run.
#
#   build-packages.sh APPIMAGE OUTDIR [deb] [rpm] [flatpak]
#
# Without a format all three are built. deb and rpm install the bundle to
# /opt/vlc-redesign and start it as vlc-redesign, so a VLC from the
# distribution stays untouched. They need nfpm on PATH, the Flatpak needs
# flatpak-builder with the Flathub remote added for the user.
#
# Environment:
#   VERSION  package version (default 1.0.0)
set -euo pipefail

app=$(realpath "$1")
out=$(realpath -m "$2")
shift 2
formats=${*:-deb rpm flatpak}
VERSION=${VERSION:-1.0.0}

NAME=vlc-redesign
APP_ID=io.github.junkerderprovinz.VLCRedesign
RUNTIME_VERSION=25.08
HOMEPAGE=https://github.com/junkerderprovinz/vlc-redesign

case $(uname -m) in
	x86_64) arch=amd64 ;;
	aarch64) arch=arm64 ;;
	*) echo "no packages for $(uname -m)" >&2; exit 1 ;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"

# Runs the AppImage's own runtime, so it has to be built for this machine.
(cd "$work" && "$app" --appimage-extract > /dev/null)
bundle=$work/squashfs-root
# The runtime extracts directories as 0700, which only suits the user who
# ran it.
chmod -R u+rwX,go+rX,go-w "$bundle"
icons=$bundle/usr/share/icons/hicolor

# desktop_entry ICON COMMAND
desktop_entry() {
	sed -e "s/^Name=.*/Name=VLC Redesign/" \
		-e "s|^Exec=vlc |Exec=$2 |" \
		-e "s/^Icon=.*/Icon=$1/" \
		"$bundle/usr/share/applications/vlc.desktop"
}

# Every library the bundle takes from the host, by the package names that
# Debian 12 and Ubuntu 22.04 use. The 64-bit time_t packages of later
# releases still provide these names. JACK and PipeWire are only needed by
# their output plugins.
build_deb() {
	nfpm_package deb "
depends:
  - libc6 (>= 2.35)
  - libstdc++6
  - libgcc-s1
  - libgl1
  - libegl1
  - libopengl0
  - libgbm1
  - libdrm2
  - libx11-6
  - libx11-xcb1
  - libxcb1
  - libice6
  - libsm6
  - libwayland-client0
  - libfontconfig1
  - libfreetype6
  - libharfbuzz0b
  - libfribidi0
  - libasound2
  - libusb-1.0-0
  - libgmp10
  - libgpg-error0
  - libcom-err2
  - zlib1g
recommends:
  - libgl1-mesa-dri
  - libpipewire-0.3-0
  - libjack-jackd2-0"
}

# rpm distributions name their packages differently, so the libraries are
# required by soname, which every one of them resolves.
build_rpm() {
	local libs=(
		libstdc++.so.6 libgcc_s.so.1 libGL.so.1 libEGL.so.1 libOpenGL.so.0
		libgbm.so.1 libdrm.so.2 libX11.so.6 libX11-xcb.so.1 libxcb.so.1
		libICE.so.6 libSM.so.6 libwayland-client.so.0 libfontconfig.so.1
		libfreetype.so.6 libharfbuzz.so.0 libfribidi.so.0 libasound.so.2
		libusb-1.0.so.0 libgmp.so.10 libgpg-error.so.0 libcom_err.so.2 libz.so.1
	)
	local deps="depends:
  - libc.so.6(GLIBC_2.35)(64bit)"
	local lib
	for lib in "${libs[@]}"; do
		deps+=$'\n'"  - $lib()(64bit)"
	done
	nfpm_package rpm "$deps"
}

# nfpm_package FORMAT DEPENDENCIES, the latter as a block of nfpm YAML.
nfpm_package() {
	local root=$work/$1
	rm -rf "$root"
	mkdir -p "$root"
	desktop_entry "$NAME" "$NAME" > "$root/$NAME.desktop"

	local icon_lines= size
	for size in 16x16 32x32 48x48 128x128 256x256; do
		icon_lines+="
  - src: $icons/$size/apps/vlc.png
    dst: /usr/share/icons/hicolor/$size/apps/$NAME.png"
	done

	cat > "$root/nfpm.yaml" <<-EOF
	name: $NAME
	arch: $arch
	version: $VERSION
	maintainer: junkerderprovinz <noreply@github.com>
	description: VLC media player with a redesigned interface
	homepage: $HOMEPAGE
	license: GPL-2.0-or-later
	section: video
	$2
	contents:
	  - src: $bundle
	    dst: /opt/$NAME
	    type: tree
	  - src: /opt/$NAME/AppRun
	    dst: /usr/bin/$NAME
	    type: symlink
	  - src: $root/$NAME.desktop
	    dst: /usr/share/applications/$NAME.desktop$icon_lines
	EOF
	nfpm package --config "$root/nfpm.yaml" --packager "$1" --target "$out/$NAME-linux-$arch.$1"
}

build_flatpak() {
	local root=$work/flatpak
	local files=$root/files
	mkdir -p "$files/lib" "$files/bin" "$files/share/applications"
	cp -a "$bundle" "$files/lib/$NAME"
	ln -s "../lib/$NAME/AppRun" "$files/bin/$NAME"
	desktop_entry "$APP_ID" "$NAME" > "$files/share/applications/$APP_ID.desktop"
	local size
	for size in 16x16 32x32 48x48 128x128 256x256; do
		install -Dm644 "$icons/$size/apps/vlc.png" "$files/share/icons/hicolor/$size/apps/$APP_ID.png"
	done

	cat > "$root/$APP_ID.yml" <<-EOF
	app-id: $APP_ID
	runtime: org.freedesktop.Platform
	runtime-version: '$RUNTIME_VERSION'
	sdk: org.freedesktop.Sdk
	command: $NAME
	finish-args:
	  - --share=ipc
	  - --share=network
	  - --socket=x11
	  - --socket=wayland
	  - --socket=pulseaudio
	  - --device=all
	  - --filesystem=host
	  - --filesystem=xdg-run/pipewire-0
	  - --talk-name=org.freedesktop.ScreenSaver
	  - --talk-name=org.freedesktop.PowerManagement.Inhibit
	  - --own-name=org.mpris.MediaPlayer2.vlc
	modules:
	  - name: $NAME
	    buildsystem: simple
	    # The AppImage's binaries are stripped already.
	    build-options:
	      no-debuginfo: true
	      strip: false
	    build-commands:
	      - cp -a . /app/
	    sources:
	      - type: dir
	        path: files
	EOF
	(cd "$root" && flatpak-builder --user --install-deps-from=flathub --disable-rofiles-fuse \
		--force-clean --repo=repo build "$APP_ID.yml")
	flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
		"$root/repo" "$out/$NAME-linux-$arch.flatpak" "$APP_ID"
}

for format in $formats; do
	"build_$format"
done
ls -l "$out"
