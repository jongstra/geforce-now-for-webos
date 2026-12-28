#!/usr/bin/env bash
# Build the isolated runtime used by TVSession. Requires Node.js 22+, npm,
# curl and tar. No global installation or npm lifecycle scripts.
set -euo pipefail
umask 077
export LC_ALL=C COPYFILE_DISABLE=1
if [[ $# != 1 || -z "$1" ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi
here="$(cd "$(dirname "$0")/tools" && pwd -P)"
case "$1" in
    /*) output="$1" ;;
    *)  output="$PWD/$1" ;;
esac
case "$output" in
    *.tar.gz) ;;
    *) output="${output%/}/webOS-tools.tar.gz" ;;
esac
if [[ -d "$output" ]]; then
    echo "Archive destination is a directory" >&2
    exit 2
fi
mkdir -p "$(dirname "$output")"
stage="$(mktemp -d "$(dirname "$output")/.webos-tools.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
cd "$stage"
mkdir runtime
cp "$here"/{package.json,package-lock.json,NOTICE.md} runtime/
node - <<'JS'
const {packages, lockfileVersion} = require('./runtime/package-lock.json')
const assert = require('node:assert/strict')
assert(Number(process.versions.node.split('.')[0]) >= 22, 'Use Node.js 22 or later')
assert.equal(lockfileVersion, 3)
assert.equal(packages[''].name, '@webos-tools/cli')
assert.equal(packages[''].version, '3.2.6')
for (const [path, dep] of Object.entries(packages)) {
  if (!path) continue
  assert(/^https:\/\/registry\.npmjs\.org\//.test(dep.resolved), 'Expected only npm registry packages')
  assert(/^sha512-[A-Za-z0-9+/]{86}==$/.test(dep.integrity), 'Missing SHA-512 lock for ' + path)
}
JS

# Match the published integrity of @webos-tools/cli@3.2.6 *before* extracting.
curl -q --fail --silent --show-error --proto '=https' --retry 2 --max-time 120 \
    --output cli.tgz 'https://registry.npmjs.org/@webos-tools/cli/-/cli-3.2.6.tgz'
node - <<'JS'
const actual = require('node:crypto').createHash('sha512')
  .update(require('node:fs').readFileSync('cli.tgz')).digest('base64')
const pinned = 'VkCV8oBycgd0UTT3n8xOCUKjzIFaJM5MzJWr9BqmHfplUemtMsTBx+1GNOyxio6Ky1mj/iyqAUx4VcUy2nQu3Q=='
require('node:assert/strict').equal(actual, pinned, 'Unexpected webOS CLI download')
JS
tar -xzf cli.tgz
cp -R package/{bin,lib,LICENSE} runtime/
mkdir -p runtime/files runtime/.ssh
cp -R package/files/{conf,conf-base,help,schema} runtime/files/
cp package/LICENSES*/LicenseRef-3rd_party_licenses.txt runtime/LG-THIRD-PARTY-NOTICES.txt

# Keep registry configuration, logs and the installation local to this build.
touch npmrc global-npmrc
(
    cd runtime
    npm ci --ignore-scripts --omit=dev --include=optional --no-bin-links \
        --no-audit --no-fund --no-update-notifier --strict-ssl \
        --userconfig="$stage/npmrc" --globalconfig="$stage/global-npmrc" \
        --cache="$stage/cache" --registry=https://registry.npmjs.org/
)
node "$here/pack.cjs" "$stage/runtime" "$stage/webOS-tools.tar.gz"
mv -f "$stage/webOS-tools.tar.gz" "$output"
printf 'Prepared %s\n' "$output"
