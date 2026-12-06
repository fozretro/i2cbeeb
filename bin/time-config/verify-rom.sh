#!/bin/bash
# Rebuild Time & Config from the shared sources and from origin/main.
# The ROM images must match, so the compile-time switches do not change
# the default Time & Config build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BEEBASM="$ROOT/bin/beebasm"
GETFILE="$ROOT/bin/mmbutils/beeb"
TC="$ROOT/refs/Time-Config"

"$ROOT/bin/time-config/fetch.sh"
git -C "$TC" fetch origin

WORK="$(mktemp -d)"
cleanup() {
    git -C "$TC" worktree remove --force "$WORK/main" 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT

build_rom() {
    local src="$1"
    local dest="$2"
    mkdir -p "$dest"
    (
        cd "$src/ROM"
        "$BEEBASM" -i TnC.asm -do "$dest/TnC.ssd" >/dev/null
    )
    rm -f "$src/ROM/TnC"
    "$GETFILE" getfile "$dest/TnC.ssd" "$dest/out" >/dev/null
}

build_rom "$TC" "$WORK/shared"
git -C "$TC" worktree add --detach "$WORK/main" origin/main
build_rom "$WORK/main" "$WORK/upstream"

cmp "$WORK/shared/out/TnC" "$WORK/upstream/out/TnC"
echo "Time-Config ROM matches origin/main ($(wc -c < "$WORK/shared/out/TnC" | tr -d ' ') bytes)"
