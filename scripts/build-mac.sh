#!/usr/bin/env bash
# Build the installer locally. Optional inputs must come from a trusted local build.
set -euo pipefail
umask 077
export COPYFILE_DISABLE=1
root="$(cd "$(dirname "$0")/.." && pwd -P)"
dir="$root/build"
name=local.gfn.c9test_1.4.5_arm.ipk
ipk="${1:-$dir/$name}"
tools="${2:-$dir/webOS-tools.tar.gz}"
alt="$(dirname "$ipk")/gfn/$name"
if [[ ! -s "$ipk" || ! -s "$alt" ]]; then echo "Run scripts/build-tv.sh first." >&2; exit 1; fi
mkdir -p "$dir"
if [[ ! -s "$tools" ]]; then "$root/scripts/prepare-tools.sh" "$tools"; fi
stage="$(mktemp -d "$dir/.mac.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/GFN C9 Installer.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS" "$app/Contents/Helpers"
mkdir -p "$res/gfn"
cp "$ipk" "$res/$name"
cp "$alt" "$res/gfn/$name"
cp "$root/LICENSE" "$res/Installer-LICENSE.txt"
for art in swirl gfn; do
    cp "$root/tv/icons/$art/130.png" "$res/$art.png"
done
cp "$tools" "$res/webOS-tools.tar.gz"
cp "$root/Resources/Info.plist" "$app/Contents/"
ar -p "$res/$name" data.tar.gz | tar -xzOf - ./usr/palm/applications/local.gfn.c9test/appinfo.json > "$stage/metadata.json"
ar -p "$res/gfn/$name" data.tar.gz | tar -xzOf - ./usr/palm/applications/local.gfn.c9test/appinfo.json > "$stage/gfn.json"
node - "$res" "$name" "$stage/metadata.json" "$stage/gfn.json" > "$dir/BuildInfo.swift" <<'NODE'
const fs = require('node:fs'), crypto = require('node:crypto')
const [dir, name, metadata, alternate] = process.argv.slice(2)
for (const [file, art] of [[metadata,'swirl'], [alternate,'gfn']]) {
    const app = JSON.parse(fs.readFileSync(file))
    if (app.id !== 'local.gfn.c9test' || app.version !== '1.4.5' || app.main !== 'gfn-app' || app.icon !== 'c9-'+art+'-80.png')
        throw Error('Wrong TV build')
}
function digest(file) {
    return crypto.createHash('sha256').update(fs.readFileSync(dir+'/'+file)).digest('hex')
}
if (/[\x00-\x1f]/.test(process.execPath)) throw Error('Unsupported Node.js location')
console.log('enum BuildInfo {')
console.log('    static let node =', JSON.stringify(process.execPath))
console.log('    static let tvDigest =', JSON.stringify(digest(name)))
console.log('    static let gfnDigest =', JSON.stringify(digest('gfn/'+name)))
console.log('    static let toolsDigest =', JSON.stringify(digest('webOS-tools.tar.gz')))
console.log('}')
NODE
cd "$root"
swiftc -module-cache-path "$dir/modules" scripts/Icon.swift -o "$stage/icon"
"$stage/icon" "$stage/C9.iconset" "$root/tv/icons/swirl/1024.png"
iconutil -c icns "$stage/C9.iconset" -o "$res/C9.icns"
compiler=(swiftc -module-cache-path "$dir/modules" -parse-as-library -swift-version 5 -O)
"${compiler[@]}" Sources/Worker.swift -o "$app/Contents/Helpers/GFNRefresh"
"${compiler[@]}" Sources/{Setup,Renewal,Pairing,Window}.swift "$dir/BuildInfo.swift" -o "$app/Contents/MacOS/C9Setup"
codesign --force --sign - --timestamp=none "$app/Contents/Helpers/GFNRefresh"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
dest="$dir/GFN C9 Installer.app"
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
mv "$app" "$dest"
echo "$dest"
