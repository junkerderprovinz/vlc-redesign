#!/bin/sh
# Runs inside a clean Debian, Ubuntu or Fedora container: installs PACKAGE
# with the distribution's package manager, so only its declared dependencies
# bring in the libraries, adds Xvfb and the test tools, then plays VIDEO as
# an unprivileged user.
#
#   test-package.sh NAME PACKAGE VIDEO
#
# Writes /out/NAME.png and /out/NAME.log.
set -e
name=$1 pkg=$2 video=$3
tests=$(dirname "$(readlink -f "$0")")/../appimage

case $pkg in
*.deb)
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -qq
	apt-get install -y -qq --no-install-recommends "$pkg" \
		xvfb xdotool imagemagick procps util-linux libgl1-mesa-dri fonts-dejavu-core > /dev/null
	;;
*.rpm)
	dnf install -y -q "$pkg" \
		xorg-x11-server-Xvfb xdotool ImageMagick procps-ng util-linux shadow-utils \
		mesa-dri-drivers dejavu-sans-fonts > /dev/null
	;;
*)
	echo "not a deb or rpm: $pkg" >&2
	exit 1
	;;
esac
useradd -m tester
chown tester /out
runuser -u tester -- "$tests/test-appimage.sh" /usr/bin/vlc-redesign "$video" "/out/$name" 10
