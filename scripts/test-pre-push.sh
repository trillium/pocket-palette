#!/usr/bin/env bash
# Test for .githooks/pre-push (make check): a push from a linked worktree with the hooks on, which git runs with GIT_DIR
# set, leaves the repository's branches, tags, config and staged files as they were, and the gate's tests pass.
# Pushes for real from a worktree of a throwaway git copy of this working tree to a local bare remote.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="$(cd "$here/.." && pwd)"
fail() { echo "pre-push test FAILED: $*" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

repo="$tmp/repo" wt="$tmp/wt"
mkdir -p "$repo"
(cd "$src" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
  [ -e "$f" ] || continue
  mkdir -p "$repo/$(dirname "$f")" && cp -p "$f" "$repo/$f"
done)
# The copy's gate keeps only the targets whose tests build throwaway repositories with `git -C`; the rest of the gate
# (lint, simulator tests) runs no git that could write here and would only make this slow.
git_tests="test-version unmerged-test ota-test ship-gate-test"
sed -i '' "s/^check: .*/check: $git_tests/" "$repo/Makefile"
grep -qx "check: $git_tests" "$repo/Makefile" || fail "could not narrow the copy's check target"
g() { git -C "$repo" -c user.name=t -c user.email=t@example.com "$@"; }
g init -q -b main
g add -A
g commit -q -m "chore: base" --no-verify
git init -q --bare "$tmp/remote.git"
g remote add origin "$tmp/remote.git"
make -s -C "$repo" hooks
g worktree add -q -b feature "$wt"

# refs/remotes is left out: the push itself moves origin/feature.
state() {
  g for-each-ref --format='%(refname) %(objectname)' | grep -v '^refs/remotes/' || true
  g symbolic-ref HEAD; git -C "$wt" symbolic-ref HEAD
  git config --file "$repo/.git/config" --list
  g status --porcelain 2>&1; git -C "$wt" status --porcelain 2>&1
}
before="$(state)"
out="$(cd "$wt" && git push origin feature 2>&1)" && pushed=0 || pushed=$?
after="$(state)"
[ "$before" = "$after" ] || fail "the hook's make check changed the repository:
$(diff <(echo "$before") <(echo "$after") || true)"
[ "$pushed" = 0 ] || fail "push from the worktree was refused: $out"
for ok in "version tests ok" "unmerged-branches tests ok" "ota test ok" "ship-gate test ok"; do
  grep -qxF "$ok" <<<"$out" || fail "the hook did not run the test that prints '$ok': $out"
done
[ "$(git -C "$tmp/remote.git" rev-parse feature)" = "$(g rev-parse feature)" ] || fail "the push did not reach the remote"
echo "pre-push test ok"
