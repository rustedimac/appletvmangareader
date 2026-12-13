#!/bin/bash
# Installs tools/ponytail-pre-push.sh as the pre-push hook of every
# appletvmangareader checkout found under the given folders (default: the
# Mac's usual ones). Worktrees share their main clone's hooks. CI runner
# checkouts are left alone, and so is a repo that already has its own
# pre-push hook. Safe to run again (after a new clone, or to update the hook).
#   tools/install-ponytail-hook.sh [folder...]
#   tools/install-ponytail-hook.sh --remove [folder...]
set -eu
hook="$(cd "$(dirname "$0")" && pwd)/ponytail-pre-push.sh"
remove=0
if [ "${1:-}" = "--remove" ]; then remove=1; shift; fi
[ $# -gt 0 ] || set -- "$HOME/Developer/Agentic" /Volumes/Untitled/Developer

find "$@" -maxdepth 6 -name .git -not -path '*/actions-runner*' 2>/dev/null |
while read -r dotgit; do
  repo=$(dirname "$dotgit")
  case "$(git -C "$repo" remote get-url origin 2>/dev/null)" in *appletvmangareader*) ;; *) continue ;; esac
  dir=$(cd "$repo" && cd "$(git rev-parse --git-common-dir)" && pwd)/hooks
  target="$dir/pre-push"
  if [ -e "$target" ] && ! grep -q "Ponytail gate" "$target"; then
    echo "skipped (has its own pre-push): $dir"; continue
  fi
  if [ "$remove" = 1 ]; then
    [ -e "$target" ] && rm "$target" && echo "removed: $target"
  else
    mkdir -p "$dir"
    cmp -s "$hook" "$target" 2>/dev/null || { cp "$hook" "$target"; chmod +x "$target"; echo "installed: $target"; }
  fi
done | sort -u
