#!/usr/bin/env bash
# CI's own iPhone simulator. Bash 3.2 compatible.
# Usage: ci-simulator.sh create   make a fresh simulator; print SIM_DEST= and CI_SIM_ID= lines for $GITHUB_ENV
#        ci-simulator.sh delete   shut down and delete the simulator CI_SIM_ID names (nothing when unset)
# A runner-pool place is a shared Mac whose simulators outlive the job, so CI never borrows one there (make test
# takes SIM_DEST over lib.sh's pick) and never leaves one behind. A Mac with two Xcodes lists every installed runtime
# to both, so the pick prefers the newest runtime at or below the selected Xcode's simulator SDK, and only then the
# oldest one above it, which xcodebuild also accepts as a destination.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

pick_pair() { # prints "<device type id> <runtime id>"
  local sdk
  sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)" || die "no iphonesimulator SDK in the selected Xcode"
  xcrun simctl list -j runtimes available | python3 -I -c '
import json, sys
def ver(s):
    return tuple(int(p) for p in s.split("."))
def phones(r):
    return [d["identifier"] for d in r.get("supportedDeviceTypes", []) if d.get("productFamily") == "iPhone"]
sdk = ver(sys.argv[1])[:2]
runtimes = [r for r in json.load(sys.stdin).get("runtimes", []) if phones(r)]
if not runtimes:
    sys.exit("error: no available simulator runtime supports an iPhone")
below = [r for r in runtimes if ver(r["version"])[:2] <= sdk]
runtime = max(below, key=lambda r: ver(r["version"])) if below else min(runtimes, key=lambda r: ver(r["version"]))
print(phones(runtime)[0], runtime["identifier"])
' "$sdk"
}

case "${1:-}" in
  create)
    pair="$(pick_pair)"
    name="pocket-palette-ci-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-0}"
    # shellcheck disable=SC2086 # $pair is the two ids pick_pair printed, split on purpose
    id="$(xcrun simctl create "$name" $pair)" || die "simctl create failed for $pair"
    echo "created $name ($id): $pair" >&2
    printf 'SIM_DEST=platform=iOS Simulator,id=%s\nCI_SIM_ID=%s\n' "$id" "$id"
    ;;
  delete)
    id="${CI_SIM_ID:-}"
    if [ -z "$id" ]; then echo "no CI simulator to delete" >&2; exit 0; fi
    xcrun simctl shutdown "$id" 2>/dev/null || true  # refuses a simulator that is already shut down
    xcrun simctl delete "$id"
    echo "deleted $id" >&2
    ;;
  *) echo "usage: ci-simulator.sh create | delete" >&2; exit 2 ;;
esac
