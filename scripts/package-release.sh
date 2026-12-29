#!/usr/bin/env bash
# Stage only release files. Keep the public IPK names stable across releases.
set -euo pipefail
cd "$(dirname "$0")/../build"
zip=GFN-Installer-macOS.zip
shasum -a 256 -c "$zip.sha256"
stage="$(mktemp -d .release.XXXXXXXX)"
trap 'rm -rf -- "$stage"' EXIT
ditto -x -k "$zip" "$stage"
app="$stage/GFN Installer.app"
codesign --verify --deep --strict "$app"
resources="$app/Contents/Resources"
packages=("$resources"/local.gfn.c9test_*_arm.ipk)
[[ ${#packages[@]} == 1 && -f "${packages[0]}" ]] || { echo "Expected one default IPK" >&2; exit 1; }
file="${packages[0]##*/}"
version="${file#local.gfn.c9test_}"
version="${version%_arm.ipk}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
mkdir "$stage/files"
cp "$zip" "GFNwebOS-$version-source.tar.gz" "$stage/files/"
cp "$resources/$file" "$stage/files/GFN-webOS.ipk"
for icon in swirl sunset orbit fold racing ribbon; do
    cp "$resources/$icon/$file" "$stage/files/GFN-webOS-$icon.ipk"
done
(cd "$stage/files" && shasum -a 256 *.zip *.ipk *.tar.gz > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
out="$(mktemp -d "release-$version.XXXXXXXX")"
mv "$stage/files/"* "$out/"
echo "Release files in build/$out"
