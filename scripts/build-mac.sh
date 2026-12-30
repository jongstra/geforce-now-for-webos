#!/usr/bin/env bash
# Build the installer locally. Optional inputs must come from a trusted local build.
set -euo pipefail
umask 077
export COPYFILE_DISABLE=1
root="$(cd "$(dirname "$0")/.." && pwd -P)"
dir="$root/build"
name=local.gfn.c9test_1.4.12_arm.ipk
ipk="${1:-$dir/$name}"
tools="${2:-$dir/webOS-tools.tar.gz}"
styles=(eclipse swirl sunset orbit fold racing ribbon)
mkdir -p "$dir"
if [[ ! -s "$tools" ]]; then "$root/scripts/prepare-tools.sh" "$tools"; fi
stage="$(mktemp -d "$dir/.mac.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/GFN Installer.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS" "$app/Contents/Helpers"
cp "$root/LICENSE" "$res/Installer-LICENSE.txt"
for art in "${styles[@]}"; do
    src="$(dirname "$ipk")/$art/$name"
    dest="$res/$art"
    if [[ "$art" == eclipse ]]; then
        src="$ipk"
        dest="$res"
    fi
    if [[ ! -s "$src" ]]; then echo "Missing $art. Run scripts/build-tv.sh first." >&2; exit 1; fi
    mkdir -p "$dest"
    cp "$src" "$dest/$name"
    cp "$root/tv/icons/$art/130.png" "$res/$art.png"
    ar -p "$dest/$name" data.tar.gz | tar -xzOf - ./usr/palm/applications/local.gfn.c9test/appinfo.json > "$stage/$art.json"
done
cp "$tools" "$res/webOS-tools.tar.gz"
cp "$root/Resources/Info.plist" "$app/Contents/"
node - "$res" "$name" "$stage" "${styles[@]}" > "$dir/BuildInfo.swift" <<'NODE'
const fs = require('node:fs'), crypto = require('node:crypto')
const [dir, name, stage, ...styles] = process.argv.slice(2)
function digest(file) {
    return crypto.createHash('sha256').update(fs.readFileSync(dir+'/'+file)).digest('hex')
}
if (/[\x00-\x1f]/.test(process.execPath)) throw Error('Unsupported Node.js location')
console.log('enum BuildInfo {')
console.log('    static let node =', JSON.stringify(process.execPath))
console.log('    static let iconDigests: [LauncherIcon: String] = [')
for (const art of styles) {
    const app = JSON.parse(fs.readFileSync(stage+'/'+art+'.json'))
    if (app.id !== 'local.gfn.c9test' || app.version !== '1.4.12' || app.title !== 'GFN' || app.main !== 'gfn-app' ||
        app.icon !== 'c9-'+art+'-80.png' || app.largeIcon !== 'c9-'+art+'-130.png' ||
        app.extraLargeIcon !== 'c9-'+art+'-256.png') throw Error('Wrong TV build for '+art)
    const file = art === 'eclipse' ? name : art+'/'+name
    console.log('        .'+art+': '+JSON.stringify(digest(file))+',')
}
console.log('    ]')
console.log('    static let toolsDigest =', JSON.stringify(digest('webOS-tools.tar.gz')))
console.log('}')
NODE
cd "$root"
swiftc -module-cache-path "$dir/modules" scripts/Icon.swift -o "$stage/icon"
"$stage/icon" "$stage/C9.iconset" "$root/tv/icons/eclipse/1024.png"
iconutil -c icns "$stage/C9.iconset" -o "$res/C9.icns"
compiler=(swiftc -module-cache-path "$dir/modules" -parse-as-library -swift-version 5 -O)
# Compatible installers ship the same universal helper. A shared installation
# can be managed without swapping the binary that owns the Keychain entry.
for arch in arm64 x86_64; do
    mkdir -p "$stage/$arch"
    "${compiler[@]}" -target "$arch-apple-macosx15.0" Sources/Worker.swift -o "$stage/$arch/WebOSRenewal"
done
lipo -create "$stage/arm64/WebOSRenewal" "$stage/x86_64/WebOSRenewal" -output "$app/Contents/Helpers/webOS Renewal"
"${compiler[@]}" Sources/{Setup,Renewal,Pairing,MacUnlock,Window}.swift "$dir/BuildInfo.swift" -o "$app/Contents/MacOS/C9Setup"
# Use a stable signing identity when provided. Local builds default to ad hoc signing.
identity="${GFN_SIGNING_IDENTITY:--}"
codesign --force --sign "$identity" --timestamp=none "$app/Contents/Helpers/webOS Renewal"
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --deep --strict "$app"
dest="$dir/GFN Installer.app"
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
mv "$app" "$dest"
echo "$dest"
