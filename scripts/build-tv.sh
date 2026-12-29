#!/usr/bin/env bash
# Build the C9 IPK on Apple silicon without touching a TV or a developer account.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$root/build/tv"
patch="$root/tv/c9.patch"
package=local.gfn.c9test_1.4.11_arm.ipk
upstream=${GFN_UPSTREAM:-https://github.com/Maurxp/GFNwebOS.git}
revision=4d1bc2f1867cb258a0b4cb475185c95cb945ecf9
export WEBOS_RUST_TOOLCHAIN=nightly-2026-10-08
export CMAKE_POLICY_VERSION_MINIMUM=3.5
unset CARGO_TARGET_DIR CARGO_ENCODED_RUSTFLAGS GFN_WITH_PROBE

fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)-$(uname -m)" == Darwin-arm64 ]] || fail "Run on macOS in a native Apple silicon shell."
[[ -s "$patch" ]] || fail "Missing tv/c9.patch"
for tool in git rustup cargo cmake python3 xcrun curl shasum; do
    command -v "$tool" >/dev/null || fail "Missing $tool. See docs/build-tv.md."
done
xcrun --find clang >/dev/null
export LIBCLANG_PATH="${LIBCLANG_PATH:-$(dirname "$(xcrun --find clang)")/../lib}"
sysroot="$(rustup run "$WEBOS_RUST_TOOLCHAIN" rustc --print sysroot)" ||
    fail "Install $WEBOS_RUST_TOOLCHAIN with rust-src. See docs/build-tv.md."
[[ -d "$sysroot/lib/rustlib/src/rust/library" ]] || fail "Install the rust-src component for $WEBOS_RUST_TOOLCHAIN."

mkdir -p "$work"
stage="$(mktemp -d "$work/build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

# Cache the native GCC 12 SDK under build/tv unless a relocated SDK is supplied.
if [[ -z "${WEBOS_SDK:-}" ]]; then
    release=webos-d7ed7ee.6
    name=arm-webos-linux-gnueabi_sdk-buildroot
    sha=954333694ab1fe1f7737e81a0be1e3188cdfffc1a119c81c86f5fcebf1857c45
    export WEBOS_SDK="$work/$release/$name"
    if [[ ! -d "$WEBOS_SDK" ]]; then
        curl -q --fail --location --proto '=https' --retry 2 --show-error \
            -o "$stage/sdk.tar.bz2" \
            "https://github.com/webosbrew/native-toolchain/releases/download/$release/${name}_darwin-arm64.tar.bz2"
        (cd "$stage" && printf '%s  sdk.tar.bz2\n' "$sha" | shasum -a 256 -c -)
        tar -xjf "$stage/sdk.tar.bz2" -C "$stage"
        # The SDK's relocate-sdk.sh mishandles BSD sed's empty backup suffix.
        # Rewrite the build prefix in text files only, leaving symlinks intact.
        python3 - "$stage/$name" "$WEBOS_SDK" <<'PY'
import os
import sys
from pathlib import Path

sdk = Path(sys.argv[1])
location = sdk / "share/buildroot/sdk-location"
old = location.read_bytes().strip()
new = os.fsencode(sys.argv[2])
if not old.startswith(b"/") or len(old) < 2:
    raise SystemExit("Invalid SDK prefix")
for directory, _, files in os.walk(sdk):
    for filename in files:
        path = Path(directory) / filename
        if path == location or path.is_symlink() or not path.is_file():
            continue
        data = path.read_bytes()
        if old in data and b"\0" not in data:
            path.write_bytes(data.replace(old, new))
location.write_bytes(new + b"\n")
PY
        mkdir -p "$work/$release"
        mv "$stage/$name" "$WEBOS_SDK"
    fi
fi
[[ "$WEBOS_SDK" == /* && -x "$WEBOS_SDK/bin/arm-webos-linux-gnueabi-gcc" ]] ||
    fail "WEBOS_SDK must be the absolute path to the relocated SDK."
[[ "$(cat "$WEBOS_SDK/share/buildroot/sdk-location")" == "$WEBOS_SDK" ]] ||
    fail "SDK path changed. Relocate the SDK or remove the cached SDK and rebuild."
[[ "$("$WEBOS_SDK/bin/arm-webos-linux-gnueabi-gcc" -dumpfullversion)" == 12.2.0 ]] ||
    fail "Use the webos-d7ed7ee.6 SDK with GCC 12.2.0."

# Only check out code after confirming the tag still refers to the pinned commit.
src="$stage/src"
git clone --no-checkout --depth 1 --branch v1.4.3 --single-branch "$upstream" "$src"
cd "$src"
[[ "$(git rev-parse HEAD)" == "$revision" ]] || fail "Unexpected GFNwebOS v1.4.3 commit."
git -c advice.detachedHead=false checkout --detach "$revision"
git apply --index --whitespace=error "$patch"
# Check the player release before starting the cross-build. The icon step
# preserves this version in every package.
python3 - "$package" <<'PY'
import json
import sys
from pathlib import Path

app = json.loads(Path("pkg/appinfo.json").read_text())
if f"{app['id']}_{app['version']}_arm.ipk" != sys.argv[1] or app["main"] != "gfn-app":
    sys.exit(f"Patched pkg/appinfo.json does not match {sys.argv[1]}")
PY
# Capture the patched source before applying local toolchain path mappings.
player_version="${package#local.gfn.c9test_}"
source_name="GFNwebOS-${player_version%_arm.ipk}"
git archive --prefix="$source_name/" -o "$stage/$source_name-source.tar.gz" "$(git write-tree)"
# Preserve the upstream ARM flags. Remap panic and assertion paths across both
# Cargo workspaces, including the C code compiled via CMake.
export GFN_SRC="$src" GFN_CARGO="${CARGO_HOME:-$HOME/.cargo}" GFN_SYSROOT="$sysroot"
export RUSTC_WRAPPER="$stage/remap-rustc"
cat > "$RUSTC_WRAPPER" <<'SH'
#!/bin/bash
# Two desktop preview strings embed this environment value literally.
if [[ "${CARGO_BIN_NAME:-}" == gfn-app ]]; then
    export CARGO_MANIFEST_DIR=/src/crates/gfn-app
fi
exec "$@" --remap-path-prefix="$GFN_SRC=/src" \
    --remap-path-prefix="$GFN_CARGO=/cargo" --remap-path-prefix="$GFN_SYSROOT=/rust"
SH
chmod +x "$RUSTC_WRAPPER"
sed -i '' 's|^args=()$|args=("-ffile-prefix-map=$GFN_SRC=/src" "-ffile-prefix-map=$GFN_CARGO=/cargo" "-ffile-prefix-map=$WEBOS_SDK=/sdk")|' \
    scripts/arm-webos-gcc scripts/arm-webos-g++
sed -i '' 's/^WEBOS_CARGO_ARGS=(/WEBOS_CARGO_ARGS=(--locked /' scripts/webos-env.sh
scripts/build-ipk.sh
for binary in target/{,opennow-core/}arm-unknown-linux-gnueabi/release/{gfn-app,opennow-core}; do
    [[ -f "$binary" ]] || continue
    if LC_ALL=C grep -aFq -e '/Users/' -e "$stage" -e "$GFN_CARGO" -e "$sysroot" "$binary"; then
        fail "Found local paths in $binary. Refusing to publish this build."
    fi
done
git diff --exit-code HEAD -- Cargo.lock vendor/OpenNOW/native/opennow-core/Cargo.lock \
    || fail "A Cargo lockfile changed. Refusing to publish this build."
[[ -s "build/$package" ]] || fail "Missing expected package $package."
python3 -B "$root/scripts/package-icons.py" "$src" "$src/build/$package" "$root/build"
python3 -B "$root/Tests/check-icons.py" "$src/build/$package"
mv "$stage/$source_name-source.tar.gz" "$root/build/"
