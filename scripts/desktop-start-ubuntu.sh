#!/usr/bin/env bash
# Installs one finished package on a minimal Ubuntu and opens it. Run as root in
# a new container, with this repository at /cairn and the package in it:
#
#   RECOMMENDED=false desktop-start-ubuntu.sh dist/Cairn-v1.2.3-Linux-amd64.deb
#
# RECOMMENDED=false leaves out the packages that apt only recommends.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
install=(apt-get install -y -qq -o "APT::Install-Recommends=${RECOMMENDED:-true}")
apt-get update -qq
package="/cairn/$1"

case "$package" in
  *.deb)
    "${install[@]}" "$package" > /dev/null
    program=/usr/bin/cairn-desktop
    folder=/usr/lib/Cairn
    ;;
  *.AppImage)
    # It brings its own GTK and WebKit, and expects what a desktop has (docs/DESKTOP.md).
    "${install[@]}" libgtk-3-0t64 libgl1 libegl1 libgles2 tzdata > /dev/null
    # A container has no FUSE to mount it with.
    cp "$package" /tmp/Cairn.AppImage
    chmod +x /tmp/Cairn.AppImage
    (cd /tmp && ./Cairn.AppImage --appimage-extract > /dev/null)
    folder=/tmp/squashfs-root
    program=$folder/AppRun
    ;;
  *)
    echo "FAIL not a package: $package"
    exit 1
    ;;
esac
if [[ "$package" = *.deb ]] && ldd "$program" | grep 'not found'; then
  echo "FAIL the package does not ask for a library it needs"
  exit 1
fi

# Only for the test: a screen.
apt-get install -y -qq --no-install-recommends xvfb xauth dbus > /dev/null
xvfb-run -a dbus-run-session -- bash /cairn/scripts/desktop-start.sh \
  "$HOME/.local/share/com.lipforddutch.cairn" "$folder" "$program"
