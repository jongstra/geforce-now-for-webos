#!/bin/bash
# Run after building the installer. Everything except the bundled LG CLI is
# simulated. The fixture binds only to localhost and never executes client input.
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
root="$(dirname "$here")"
resources="${1:-$root/build/GFN Installer.app/Contents/Resources}"
info="$root/build/BuildInfo.swift"
if [[ ! -s "$info" || ! -s "$resources/webOS-tools.tar.gz" ]]; then
    echo "Build the Mac installer before running Tests/test.sh." >&2
    exit 1
fi
scratch="$(mktemp -d "${TMPDIR:-/tmp}/gfn-tests.XXXXXXXX")"
scratch="$(cd "$scratch" && pwd -P)"
server=""
cleanup() {
    if [[ -n "$server" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export TMPDIR="$scratch" HOME="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/modules"
export GFN_TEST_RESPONSE=success
"$here/worker-tests.sh"
swiftc -parse-as-library -swift-version 5 -D TEST "$root/Sources/Worker.swift" -o "$scratch/worker"
swiftc -parse-as-library -swift-version 5 -D TEST "$root/Sources/Setup.swift" \
    "$root/Sources/Pairing.swift" "$root/Sources/MacUnlock.swift" "$root/Sources/Renewal.swift" "$root/Sources/Window.swift" \
    "$info" "$here/Integration.swift" -o "$scratch/test"
cp "$here/launchctl-double.sh" "$scratch/launchctl"
chmod 700 "$scratch/launchctl"
"$scratch/test" "$resources" "$scratch" --verify
mkdir "$scratch/tools"
tar -xzf "$resources/webOS-tools.tar.gz" -C "$scratch/tools" node_modules
NODE_PATH="$scratch/tools/node_modules" node "$here/server.cjs" > "$scratch/fixture.log" 2>&1 &
server=$!
for ((i=0;i<100;i++)); do
    if grep -qx READY "$scratch/fixture.log"; then break; fi
    kill -0 "$server" 2>/dev/null || break
    sleep 0.1
done
if ! grep -qx READY "$scratch/fixture.log"; then
    echo 'Could not start the localhost fixture. Check ports 9922 and 9991.' >&2
    cat "$scratch/fixture.log" >&2
    exit 1
fi
"$scratch/test" "$resources" "$scratch"
echo 'Installer and renewal integration tests passed.'
