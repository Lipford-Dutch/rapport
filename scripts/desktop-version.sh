#!/usr/bin/env bash
# Fails unless a finished installer, the app in it and the server in that app
# are all the version this repository is at, and the app and the server were
# built from its very commit: a build cache can hold older files.
#
#   desktop-version.sh <label> <installer> [<the installed app>]
#
# The label is the release tag, or "dryrun". On macOS and Windows the installer
# has been installed already; the Linux packages are unpacked here.
set -euo pipefail
label="$1" installer="$2" installed="${3:-}"

server_version() { grep -a -o 'VERSION = "[^"]*"' "$1/lib/rapport/version.rb" | cut -d '"' -f 2; }
version="$(server_version .)"
commit="$(git rev-parse HEAD)"
wrong=0
same() {
  local expected="${3:-$version}"
  if [ "$2" = "$expected" ]; then
    echo "PASS $1 is $2"
  else
    echo "FAIL $1 is ${2:-without a version}, not $expected"
    wrong=1
  fi
}

[ "$label" = dryrun ] || same "the release tag" "${label#v}"
[ -f "$installer" ] || { echo "FAIL there is no $installer"; exit 1; }
case "$installer" in
  *.dmg)
    same "the Mac app" "$(plutil -extract CFBundleShortVersionString raw "$installed/Contents/Info.plist")"
    app="$installed/Contents/Resources/resources/app"
    program="$installed/Contents/MacOS/rapport-desktop"
    ;;
  *.exe)
    product_version() { powershell.exe -NoProfile -Command "(Get-Item '$1').VersionInfo.ProductVersion" | tr -d ' \r\n'; }
    same "the Windows installer" "$(product_version "$installer")"
    program="$installed/rapport-desktop.exe"
    same "the Windows app" "$(product_version "$program")"
    app="$installed/resources/app"
    ;;
  *.deb)
    folder="$(mktemp -d)"
    dpkg-deb -x "$installer" "$folder"
    same "the .deb" "$(dpkg-deb -f "$installer" Version)"
    app="$folder/usr/lib/Rapport/resources/app"
    program="$folder/usr/bin/rapport-desktop"
    ;;
  *.AppImage)
    image="$(realpath "$installer")"
    chmod +x "$image"
    folder="$(mktemp -d)"
    (cd "$folder" && "$image" --appimage-extract > /dev/null)
    app="$folder/squashfs-root/usr/lib/Rapport/resources/app"
    program="$folder/squashfs-root/usr/bin/rapport-desktop"
    ;;
esac
same "the server in it" "$(server_version "$app")"
same "the server's commit" "$(tr -d '\r\n' 2> /dev/null < "$app/REVISION" || true)" "$commit"
same "the app's program" "$(grep -a -o 'Rapport [0-9.]* (commit [0-9a-z]*)' "$program" | sort -u || true)" "Rapport $version (commit $commit)"
exit "$wrong"
