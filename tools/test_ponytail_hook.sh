#!/bin/bash
# Checks tools/ponytail-pre-push.sh with a stub claude (no review is run).
set -u
hook="$(cd "$(dirname "$0")" && pwd)/ponytail-pre-push.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q -b main repo && cd "$tmp/repo"
git remote add origin https://github.com/rustedimac/appletvmangareader.git
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
git update-ref refs/remotes/origin/main HEAD
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m change
sha=$(git rev-parse HEAD); zero=0000000000000000000000000000000000000000
mkdir "$tmp/bin"; export PATH="$tmp/bin:$PATH"
stub() { printf '#!/bin/sh\necho "%s"\n' "$1" >"$tmp/bin/claude"; chmod +x "$tmp/bin/claude"; rm -rf .git/ponytail; }
fail=0
check() { # want-exit, stdin line, label
  echo "$2" | "$hook" >/dev/null 2>&1; got=$?
  [ "$got" = "$1" ] && echo "ok   $3" || { echo "FAIL $3 (exit $got, want $1)"; fail=1; }
}
stub "PONYTAIL-GATE: BLOCK"
check 1 "refs/heads/x $sha refs/heads/x $zero" "branch push is blocked"
rm -rf .git/ponytail; check 1 "HEAD $sha refs/heads/x $zero" "git push origin HEAD is blocked"
check 1 "HEAD $sha refs/heads/x $zero" "a cached BLOCK still blocks"
check 0 "refs/tags/v1 $sha refs/tags/v1 $zero" "tag push is not reviewed"
check 0 "(delete) $zero refs/heads/x $sha" "branch delete is not reviewed"
PONYTAIL_SKIP=1 check 0 "refs/heads/x $sha refs/heads/x $zero" "PONYTAIL_SKIP lets it through"
stub "PONYTAIL-GATE: PASS"; check 0 "refs/heads/x $sha refs/heads/x $zero" "PASS lets it through"
stub "crashed"; check 0 "refs/heads/x $sha refs/heads/x $zero" "no verdict fails open"
[ ! -e ".git/ponytail/$sha.md" ] && echo "ok   no verdict is not cached" || { echo "FAIL no verdict was cached"; fail=1; }
exit $fail
