#!/usr/bin/env bash
# Fails unless a finished installer, the app in it and the server in that app
# are all the version this repository is at: a build cache can hold older files.
#
#   desktop-version.sh <label> <installer> [<the installed app>]
#
# The label is the release tag, or "dryrun". On macOS and Windows the installer
# has been installed already; the Linux packages are unpacked here.
set -euo pipefail
label="$1" installer="$2" installed="${3:-}"

server_version() { grep -o 'VERSION = "[^"]*"' "$1/lib/rapport/version.rb" | cut -d '"' -f 2; }
version="$(server_version .)"
wrong=0
same() {
  if [ "$2" = "$version" ]; then
    echo "PASS $1 is $2"
  else
    echo "FAIL $1 is ${2:-without a version}, not $version"
    wrong=1
  fi
}

[ "$label" = dryrun ] || same "the release tag" "${label#v}"
[ -f "$installer" ] || { echo "FAIL there is no $installer"; exit 1; }
case "$installer" in
  *.dmg)
    same "the Mac app" "$(plutil -extract CFBundleShortVersionString raw "$installed/Contents/Info.plist")"
    app="$installed/Contents/Resources/resources/app"
    ;;
  *.exe)
    product_version() { powershell.exe -NoProfile -Command "(Get-Item '$1').VersionInfo.ProductVersion" | tr -d ' \r\n'; }
    same "the Windows installer" "$(product_version "$installer")"
    same "the Windows app" "$(product_version "$installed/rapport-desktop.exe")"
    app="$installed/resources/app"
    ;;
  *.deb)
    folder="$(mktemp -d)"
    dpkg-deb -x "$installer" "$folder"
    same "the .deb" "$(dpkg-deb -f "$installer" Version)"
    app="$folder/usr/lib/Rapport/resources/app"
    ;;
  *.AppImage)
    image="$(realpath "$installer")"
    chmod +x "$image"
    folder="$(mktemp -d)"
    (cd "$folder" && "$image" --appimage-extract > /dev/null)
    app="$folder/squashfs-root/usr/lib/Rapport/resources/app"
    ;;
esac
same "the server in it" "$(server_version "$app")"
exit "$wrong"
