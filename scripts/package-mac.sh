#!/usr/bin/env bash
# Package the existing local build. Never publish or change Git history here.
set -euo pipefail
cd "$(dirname "$0")/../build"
app="GFN Installer.app"
zip="GFN-Installer-macOS.zip"
stage="$(mktemp -d .package.XXXXXXXX)"
trap 'rm -rf -- "$stage"' EXIT

codesign --verify --deep --strict "$app"
for exe in "$app/Contents/MacOS/C9Setup" "$app/Contents/Helpers/webOS Renewal"; do
    if LC_ALL=C grep -aqF -e '/Users/' -e '/var/folders/' "$exe"; then
        echo "Local paths found in $exe. Build with a system-wide Node installation." >&2
        exit 1
    fi
done
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$stage/$zip"
ditto -x -k "$stage/$zip" "$stage/verify"
codesign --verify --deep --strict "$stage/verify/$app"
diff -qr "$app" "$stage/verify/$app"
mv "$stage/$zip" "$zip"
shasum -a 256 "$zip" > "$zip.sha256"
cat "$zip.sha256"
