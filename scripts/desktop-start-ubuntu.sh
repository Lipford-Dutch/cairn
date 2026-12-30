#!/usr/bin/env bash
# Installs one finished package on a minimal Ubuntu and opens it. Run as root in
# a new container, with this repository at /cairn and the package in its dist/:
#
#   RECOMMENDED=false desktop-start-ubuntu.sh deb
#
# RECOMMENDED=false leaves out the packages that apt only recommends.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
install=(apt-get install -y -qq -o "APT::Install-Recommends=${RECOMMENDED:-true}")
apt-get update -qq

case "$1" in
  deb)
    "${install[@]}" /cairn/dist/*.deb > /dev/null
    program=/usr/bin/cairn-desktop
    ;;
  AppImage)
    # It brings its own GTK and WebKit, and expects what a desktop has (docs/DESKTOP.md).
    "${install[@]}" libgtk-3-0t64 libgl1 libegl1 libgles2 tzdata > /dev/null
    # A container has no FUSE to mount it with.
    cp /cairn/dist/*.AppImage /tmp/Cairn.AppImage
    chmod +x /tmp/Cairn.AppImage
    (cd /tmp && ./Cairn.AppImage --appimage-extract > /dev/null)
    program=/tmp/squashfs-root/AppRun
    ;;
esac
if [ "$1" = deb ] && ldd "$program" | grep 'not found'; then
  echo "FAIL the package does not ask for a library it needs"
  exit 1
fi

# Only for the test: a screen.
apt-get install -y -qq --no-install-recommends xvfb xauth dbus > /dev/null
xvfb-run -a dbus-run-session -- bash /cairn/scripts/desktop-start.sh \
  "$HOME/.local/share/com.lipforddutch.cairn" "$program"
