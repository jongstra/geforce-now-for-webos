#!/bin/sh
# Usage: worker-tests.sh [path/to/Worker.swift]
# The TEST conditional excludes the real Keychain and HTTP code.
set -eu
umask 077
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source_file=${1:-"$here/../Sources/Worker.swift"}
scratch=$(mktemp -d "${TMPDIR:-/tmp}/GFN-unit.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
worker="$scratch/webOS Renewal"
status="$scratch/status.json"
swiftc -parse-as-library -swift-version 5 -D TEST "$source_file" -o "$worker"

check() {
    expected=$1
    response=$2
    action=$3
    input=${4:-}
    actual=0
    printf '%s' "$input" | GFN_TEST_RESPONSE="$response" "$worker" "$action" >"$scratch/out" 2>&1 || actual=$?
    if [ "$actual" -ne "$expected" ] || [ -s "$scratch/out" ]; then
        echo "Unexpected exit or output for $action ($response). Expected $expected, got $actual." >&2
        exit 1
    fi
}
read_status() { /usr/bin/plutil -extract "$1" raw -o - "$status"; }

check 2 success --enable
grep -q '"lastSuccess":null' "$status"
[ "$(read_status ok)" = false ]
[ "$(stat -f '%Lp' "$status")" = 600 ]
check 2 success --enable 'Bad Token'
check 2 success --enable 'ExampleToken08
Fake'
check 2 success --enable 'ExampleToken08&foo=a'
check 2 success --enable "$(printf '%04100d' 1)"
check 3 success --scheduled
check 3 save-error --enable ExampleToken08
check 5 refuse --enable ExampleToken08
check 3 success --renew
for response in redirect http-error offline malformed multiple wrong-object; do
    check 4 "$response" --enable ExampleToken08
    [ ! -e "$scratch/test-marker" ]
done
check 0 success --enable 'ExampleToken08
'
[ -f "$scratch/test-marker" ]
[ "$(read_status ok)" = true ]
success=$(read_status lastSuccess)
[ "$success" -gt 0 ]
[ "$(read_status lastAttempt)" = "$success" ]
if grep -qE 'ExampleToken|developer.lge.com|sessionToken|LG Developer Mode' "$status"; then
    echo "Private information found in the mock status file." >&2
    exit 1
fi
cp "$status" "$scratch/earlier"
check 0 locked --scheduled
cmp "$scratch/earlier" "$status"
check 4 offline --renew
[ "$(read_status ok)" = false ]
[ "$(read_status lastSuccess)" = "$success" ]
check 5 refuse --renew
check 0 success --renew
# Simulate a due refresh, then a later retry after losing connectivity.
printf '{"lastSuccess":1,"lastAttempt":1,"ok":true}' >"$status"
check 4 offline --scheduled
[ "$(read_status lastSuccess)" = 1 ]
[ "$(read_status lastAttempt)" -gt 1 ]
[ "$(read_status ok)" = false ]
check 3 locked --scheduled
check 0 success --scheduled
[ "$(read_status lastSuccess)" -gt 1 ]
[ "$(read_status ok)" = true ]
check 0 success --disable
[ ! -e "$scratch/test-marker" ]
[ ! -e "$status" ]
check 0 success --disable
mkdir "$status"
check 6 success --renew
rmdir "$status"
echo "Worker tests passed. No LG or Keychain calls."
