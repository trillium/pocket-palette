#!/usr/bin/env bash
# make ci-simulator-test: scripts/ci-simulator.sh against a stand-in xcrun that replays real simctl answers; it never
# touches a real simulator. CI runs make check on a shared runner-pool Mac, so its simulator must be one the selected
# Xcode can test on, made for the job and deleted after it.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sim="$here/ci-simulator.sh"
fail() { echo "ci-simulator test FAILED: $*" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
uuid=0ED45204-D8A3-4829-B128-66CD6E123777

# Answers and exit codes recorded from simctl on a Mac with Xcode 26.2 and 27.1 installed.
cat >"$tmp/bin/xcrun" <<EOF
#!/usr/bin/env bash
echo "xcrun \$*" >>"\$FAKE_LOG"
case "\$*" in
  "--sdk iphonesimulator --show-sdk-version") echo "\$FAKE_SDK" ;;
  "simctl list -j runtimes available") cat "\$FAKE_RUNTIMES" ;;
  "simctl create "*)
    if [ -n "\${FAKE_CREATE_FAILS:-}" ]; then
      echo "An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=403):" >&2
      echo "Incompatible device" >&2; exit 147
    fi
    echo "$uuid" ;;
  "simctl shutdown "*)
    echo "An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):" >&2
    echo "Unable to shutdown device in current state: Shutdown" >&2; exit 149 ;;
  "simctl delete "*) ;;
  *) echo "unexpected: xcrun \$*" >&2; exit 99 ;;
esac
EOF
chmod +x "$tmp/bin/xcrun"

# Trimmed from that Mac's `xcrun simctl list -j runtimes available`: each runtime keeps its first two device types
# and its last one, in the order simctl lists them.
cat >"$tmp/runtimes.json" <<'EOF'
{"runtimes": [
 {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-3", "name": "iOS 26.3", "platform": "iOS", "version": "26.3.1",
  "buildversion": "23D8133", "isAvailable": true, "supportedDeviceTypes": [
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", "name": "iPhone 17 Pro", "productFamily": "iPhone"},
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max", "name": "iPhone 17 Pro Max", "productFamily": "iPhone"},
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro--12-9-inch---3rd-generation-", "name": "iPad Pro (12.9-inch) (3rd generation)", "productFamily": "iPad"}]},
 {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-0", "name": "iOS 27.0", "platform": "iOS", "version": "27.0",
  "buildversion": "24A434", "isAvailable": true, "supportedDeviceTypes": [
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro", "name": "iPhone 18 Pro", "productFamily": "iPhone"},
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max", "name": "iPhone 18 Pro Max", "productFamily": "iPhone"},
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro--12-9-inch---4th-generation-", "name": "iPad Pro (12.9-inch) (4th generation)", "productFamily": "iPad"}]},
 {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-1", "name": "iOS 27.1", "platform": "iOS", "version": "27.1",
  "buildversion": "24A94425", "isAvailable": true, "supportedDeviceTypes": [
   {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo", "name": "iPhone Duo", "productFamily": "iPhone"}]}
]}
EOF
printf '{\n  "runtimes" : [\n\n  ]\n}\n' >"$tmp/none.json"

export PATH="$tmp/bin:$PATH" FAKE_RUNTIMES="$tmp/runtimes.json" FAKE_LOG="$tmp/log" GITHUB_RUN_ID=51210070580 GITHUB_RUN_ATTEMPT=1
unset CI_SIM_ID FAKE_CREATE_FAILS

# Xcode 27.1 selected: its own SDK's runtime.
: >"$FAKE_LOG"
out="$(FAKE_SDK=27.1 "$sim" create 2>/dev/null)" || fail "create failed with SDK 27.1"
[ "$out" = "SIM_DEST=platform=iOS Simulator,id=$uuid
CI_SIM_ID=$uuid" ] || fail "create printed: $out"
grep -qx "xcrun simctl create pocket-palette-ci-51210070580-1 com.apple.CoreSimulator.SimDeviceType.iPhone-Duo com.apple.CoreSimulator.SimRuntime.iOS-27-1" "$FAKE_LOG" \
  || fail "SDK 27.1 did not get the iOS 27.1 runtime and its iPhone: $(cat "$FAKE_LOG")"

# Xcode 26.2 selected, every runtime newer: the oldest of them, never iOS 27.
: >"$FAKE_LOG"
FAKE_SDK=26.2 "$sim" create >/dev/null 2>"$tmp/err" || fail "create failed with SDK 26.2: $(cat "$tmp/err")"
grep -qx "xcrun simctl create pocket-palette-ci-51210070580-1 com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-3" "$FAKE_LOG" \
  || fail "SDK 26.2 did not get the iOS 26.3 runtime: $(cat "$FAKE_LOG")"

# A refused create leaves nothing for GITHUB_ENV, so make test cannot pick up a simulator that does not exist.
if out="$(FAKE_SDK=27.1 FAKE_CREATE_FAILS=1 "$sim" create 2>"$tmp/err")"; then fail "create passed when simctl refused it"; fi
[ -z "$out" ] || fail "a failed create printed lines for GITHUB_ENV: $out"
grep -q "simctl create failed for com.apple.CoreSimulator.SimDeviceType.iPhone-Duo com.apple.CoreSimulator.SimRuntime.iOS-27-1" "$tmp/err" \
  || fail "refused create error unclear: $(cat "$tmp/err")"

# A Mac with no iPhone runtime says so and creates nothing.
: >"$FAKE_LOG"
if out="$(FAKE_SDK=27.1 FAKE_RUNTIMES="$tmp/none.json" "$sim" create 2>"$tmp/err")"; then fail "create passed with no runtime"; fi
[ -z "$out" ] || fail "create with no runtime printed: $out"
grep -q "no available simulator runtime supports an iPhone" "$tmp/err" || fail "no-runtime error unclear: $(cat "$tmp/err")"
if grep -q "simctl create" "$FAKE_LOG"; then fail "create ran with no runtime"; fi

# simctl refuses to shut down a simulator that never booted; delete still deletes it.
: >"$FAKE_LOG"
CI_SIM_ID="$uuid" "$sim" delete 2>/dev/null || fail "delete failed when the simulator was already shut down"
[ "$(cat "$FAKE_LOG")" = "xcrun simctl shutdown $uuid
xcrun simctl delete $uuid" ] || fail "delete ran: $(cat "$FAKE_LOG")"

# The always-run delete step after a failed create: nothing to delete, and it passes.
: >"$FAKE_LOG"
"$sim" delete 2>/dev/null || fail "delete with no CI_SIM_ID failed"
[ ! -s "$FAKE_LOG" ] || fail "delete with no CI_SIM_ID called xcrun: $(cat "$FAKE_LOG")"

echo "ci-simulator tests ok"
