#!/bin/bash
# Ponytail gate on `git push` (Mac checkouts). Installed as .git/hooks/pre-push
# by tools/install-ponytail-hook.sh. For every branch being pushed it runs
# /ponytail-review (claude -p) on the commits since origin/main, prints the
# report, and stops the push when the review has a Must fix finding.
#
# Skip it once, in an emergency:  PONYTAIL_SKIP=1 git push   (or git push --no-verify)
# Settings: PONYTAIL_TIMEOUT (seconds, default 540), PONYTAIL_MODEL (default: your claude default).
# Reports are kept in <git dir>/ponytail/<commit>.md; a commit already reviewed is not reviewed again.
# If claude is missing, fails or times out, the push goes ahead with a warning (fail open).

if [ -n "$PONYTAIL_SKIP" ]; then echo "ponytail: skipped (PONYTAIL_SKIP)" >&2; exit 0; fi
case "$(git remote get-url origin 2>/dev/null)" in *appletvmangareader*) ;; *) exit 0 ;; esac
if ! command -v claude >/dev/null; then echo "ponytail: claude CLI not found, push NOT reviewed" >&2; exit 0; fi

zero=0000000000000000000000000000000000000000
logdir="$(git rev-parse --git-common-dir)/ponytail"
mkdir -p "$logdir"
blocked=0

while read -r lref lsha rref rsha; do
  case "$lref" in refs/heads/*) ;; *) continue ;; esac       # branches only, not tags
  [ "$lsha" = "$zero" ] && continue                          # deleting a branch
  base=$(git merge-base "$lsha" origin/main 2>/dev/null) || continue
  [ "$base" = "$lsha" ] && continue                          # nothing new over main
  report="$logdir/$lsha.md"
  if [ ! -s "$report" ]; then
    echo "ponytail: reviewing ${lref#refs/heads/} ($(git rev-list --count "$base..$lsha") commits since main), this takes a few minutes..." >&2
    prompt="/ponytail-review the commits $base..$lsha of this repository (git diff $base $lsha); ignore uncommitted files. Must fix means a real bug, crash, security hole or data loss, with a concrete case. After the report print one last line, exactly 'PONYTAIL-GATE: BLOCK' if there is any Must fix finding, otherwise 'PONYTAIL-GATE: PASS'."
    # shortcut: git diff/log/show --output=<file> can still write a file; fine while only our own threads' commits are reviewed.
    # stdin is git's ref list, so claude reads /dev/null; perl alarm = timeout without coreutils.
    env -u CLAUDECODE perl -e 'alarm shift; exec @ARGV' "${PONYTAIL_TIMEOUT:-540}" \
      claude -p "$prompt" ${PONYTAIL_MODEL:+--model "$PONYTAIL_MODEL"} \
      --allowedTools "Read Grep Glob Bash(git diff:*) Bash(git log:*) Bash(git show:*) Bash(git grep:*) Bash(git rev-list:*) Bash(git merge-base:*) Bash(git ls-files:*)" \
      </dev/null >"$report.tmp" 2>&1
    mv "$report.tmp" "$report"
  else
    echo "ponytail: ${lref#refs/heads/} at ${lsha:0:8} was reviewed before ($report)" >&2
  fi
  cat "$report" >&2
  case "$(grep -o 'PONYTAIL-GATE: [A-Z]*' "$report" | tail -1)" in
    "PONYTAIL-GATE: BLOCK") blocked=1 ;;
    "PONYTAIL-GATE: PASS") ;;
    *) echo "ponytail: review did not finish (timeout or error), push NOT reviewed" >&2; rm -f "$report" ;;
  esac
done

if [ "$blocked" = 1 ]; then
  echo "ponytail: push stopped, Must fix findings above. Fix and push again, or skip once: PONYTAIL_SKIP=1 git push" >&2
  exit 1
fi
exit 0
