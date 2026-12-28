#!/bin/sh
# A private stand-in for the three operations used by Renewal.swift.
set -eu
base=${0%/*}
service=gui/test/local.gfnweboscompanion.renewal
case "$1" in
    print)
        [ "$#" = 2 ] && [ "$2" = "$service" ] && [ -f "$base/active" ] ;;
    bootstrap)
        [ "$#" = 3 ] && [ "$2" = gui/test ] && [ "$3" -ef "$base/Agents/test.plist" ] || exit 1
        [ -f "$3" ] && [ ! -f "$base/reject" ] && [ ! -f "$base/active" ] || exit 1
        : > "$base/active" ;;
    bootout)
        [ "$#" = 2 ] && [ "$2" = "$service" ] && [ -f "$base/active" ] || exit 1
        rm "$base/active" ;;
    *) exit 1 ;;
esac
