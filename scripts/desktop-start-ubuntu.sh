#!/usr/bin/env bash
# Installs one finished package on a minimal Ubuntu and opens it. Run as root in
# a new container, with this repository at /rapport and the package in its dist/:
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
    "${install[@]}" /rapport/dist/*.deb > /dev/null
    program=/usr/bin/rapport-desktop
    ;;
  AppImage)
    # It brings its own GTK and WebKit. These it expects of the system, as
    # docs/reference/desktop-technical.md says.
    "${install[@]}" libgtk-3-0t64 libgl1 libegl1 libgles2 tzdata > /dev/null
    # A container has no FUSE to mount it with.
    cp /rapport/dist/*.AppImage /tmp/Rapport.AppImage
    chmod +x /tmp/Rapport.AppImage
    (cd /tmp && ./Rapport.AppImage --appimage-extract > /dev/null)
    program=/tmp/squashfs-root/AppRun
    ;;
esac
if [ "$1" = deb ] && ldd "$program" | grep 'not found'; then
  echo "FAIL the package does not ask for a library it needs"
  exit 1
fi

# Only for the test: a screen.
apt-get install -y -qq --no-install-recommends xvfb xauth dbus > /dev/null
xvfb-run -a dbus-run-session -- bash /rapport/scripts/desktop-start.sh \
  "$HOME/.local/share/com.lipforddutch.rapport" "$program"
