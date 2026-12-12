#!/bin/bash
# Check out the Time-Config commit this build includes.
# Sources stay in refs/Time-Config (gitignored). Configure.inc selects the files.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PIN="$(tr -d '[:space:]' < "$ROOT/bin/time-config/PIN")"
DIR="$ROOT/refs/Time-Config"
URL="https://codeberg.org/Barneyntd/Time-Config..git"

if [ ! -d "$DIR/.git" ]; then
    echo ""
    echo "*** Cloning Time-Config ***"
    git clone "$URL" "$DIR"
fi

have_pin() {
    git -C "$DIR" cat-file -e "$PIN^{commit}" 2>/dev/null
}

if ! have_pin; then
    echo ""
    echo "*** Fetching Time-Config ***"
    git -C "$DIR" fetch origin
    if [ -f "$ROOT/bin/time-config/FORK" ]; then
        FORK="$(tr -d '[:space:]' < "$ROOT/bin/time-config/FORK")"
        git -C "$DIR" fetch "$FORK" '+refs/heads/*:refs/remotes/fork/*'
    fi
fi

if ! have_pin; then
    echo "Error: Time-Config commit $PIN is not in $DIR." >&2
    echo "That commit is branch enable-code-embedding until it is merged upstream." >&2
    echo "Push the branch and open the Codeberg pull request, or point bin/time-config/FORK at a remote that already has it." >&2
    exit 1
fi

HEAD="$(git -C "$DIR" rev-parse HEAD)"
if [ "$HEAD" = "$PIN" ]; then
    exit 0
fi

if ! git -C "$DIR" diff --quiet || ! git -C "$DIR" diff --cached --quiet; then
    echo "Error: $DIR has uncommitted changes and is not at $PIN." >&2
    exit 1
fi

echo ""
echo "*** Checking out Time-Config $PIN ***"
git -C "$DIR" checkout --detach "$PIN"
