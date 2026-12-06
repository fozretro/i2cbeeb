#!/bin/bash
# Checks out the pinned Time-Config commit under refs/Time-Config.
# The build includes selected files from there (see src/configure/inc/Configure.inc).
# It does not copy them into src/configure/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
exec "$ROOT/bin/time-config/fetch.sh"
