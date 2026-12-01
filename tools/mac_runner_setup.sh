#!/bin/bash
# One-time setup: the maintainer's Mac as a self-hosted GitHub Actions runner
# for the tvOS full UI suite on merges to main (docs/CI.md).
#
#   bash tools/mac_runner_setup.sh          install, start, and switch merges to the Mac
#   bash tools/mac_runner_setup.sh off      send merges back to GitHub's runners
#   bash tools/mac_runner_setup.sh remove   stop and unregister the runner
#
# Needs: Xcode, Homebrew, and the GitHub CLI signed in as the repo owner
# (gh auth login). Runs as you, not root; the runner starts at login.
set -euo pipefail

REPO=rustedimac/appletvmangareader
DIR="$HOME/Developer/actions-runner-mangareader"
LABEL=mangareader-mac

case "${1:-install}" in
off)
  gh variable set MAC_RUNNER --repo "$REPO" --body off
  echo "Merges run on GitHub's runners again."; exit 0 ;;
remove)
  gh variable set MAC_RUNNER --repo "$REPO" --body off
  cd "$DIR" && ./svc.sh stop && ./svc.sh uninstall
  token=$(gh api -X POST "repos/$REPO/actions/runners/remove-token" --jq .token)
  ./config.sh remove --token "$token"
  echo "Runner removed. You can delete $DIR."; exit 0 ;;
install) ;;
*) echo "usage: $0 [install|off|remove]"; exit 2 ;;
esac

[ "$(uname -m)" = arm64 ] || { echo "Needs an Apple silicon Mac."; exit 1; }
gh auth status >/dev/null
command -v xcodegen >/dev/null || brew install xcodegen
mkdir -p "$HOME/Developer/Agentic/_derived"

# PR code must never run on this Mac. Our workflow only sends main-branch
# push runs here, but a PR from a fork could edit the workflow itself, so
# every outside contributor's workflow run needs your approval first.
gh api -X PUT "repos/$REPO/actions/permissions/fork-pr-contributor-approval" \
  -f approval_policy=all_external_contributors

if [ ! -x "$DIR/run.sh" ]; then
  version=$(gh api repos/actions/runner/releases/latest --jq '.tag_name' | sed 's/^v//')
  mkdir -p "$DIR" && cd "$DIR"
  curl -fsSL -o runner.tgz \
    "https://github.com/actions/runner/releases/download/v$version/actions-runner-osx-arm64-$version.tar.gz"
  tar xzf runner.tgz && rm runner.tgz
fi
cd "$DIR"
if [ ! -f .runner ]; then
  token=$(gh api -X POST "repos/$REPO/actions/runners/registration-token" --jq .token)
  ./config.sh --unattended --url "https://github.com/$REPO" --token "$token" \
    --name "$(scutil --get LocalHostName)-mangareader" --labels "$LABEL" --replace
fi
./svc.sh install >/dev/null 2>&1 || true
./svc.sh start
./svc.sh status | tail -3

gh variable set MAC_RUNNER --repo "$REPO" --body on
echo
echo "Done. Merges to main now run the tvOS full UI suite on this Mac."
echo "The Mac must be awake (not asleep) for those runs; they wait until it is."
echo "Undo: bash tools/mac_runner_setup.sh off   (or remove)"
