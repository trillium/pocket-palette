#!/usr/bin/env bash
# Regression test for check-secrets.sh: a credential on the first lines of a large file is blocked, staged and tracked.
# Under pipefail, a `writer | grep -q` that matches early can count as a miss, because the writer dies of SIGPIPE.
# The credentials are made here at run time, so no tracked file ever holds one. Run by `make check`.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# A hook run from a worktree exports GIT_DIR, which would send the `git add` below to the real repo's index.
while IFS= read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars)
fails=0

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
openssl genrsa -out "$tmp/key" 2048 2>/dev/null
printf '%s.%s.%s\n' "$(printf '{"alg":"HS256","typ":"JWT"}' | b64url)" \
  "$(printf '{"sub":"1234567890","name":"Ada Lovelace"}' | b64url)" "$(openssl rand 32 | b64url)" >"$tmp/jwt"
# Several MB, so the writer is still writing when grep matches; a file that fits in the pipe buffer cannot lose the match.
for _ in $(seq 500); do cat "$here/../README.md"; done >"$tmp/filler"

expect_blocked() { # expect_blocked CREDENTIAL RULE
  local repo="$tmp/repo-$1" mode out code
  git init -q "$repo"
  cat "$tmp/$1" "$tmp/filler" >"$repo/notes.txt"
  git -C "$repo" add notes.txt
  for mode in --staged --tracked; do
    out="$(cd "$repo" && "$here/check-secrets.sh" "$mode" 2>/dev/null)" && code=0 || code=$?
    if [ "$code" = 1 ] && [ "$out" = "BLOCKED ($2): notes.txt" ]; then echo "ok   $1 $mode"
    else echo "FAIL $1 $mode: exit $code, '$out'"; fails=$((fails + 1)); fi
  done
}
expect_blocked key "private key block"
expect_blocked jwt "JWT-shaped token"
[ "$fails" = 0 ] || { echo "$fails failure(s)"; exit 1; }
echo "check-secrets tests ok"
