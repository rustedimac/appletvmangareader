#!/bin/bash
# One piece of the daily full run (.github/workflows/daily.yml, docs/CI.md
# "Daily full run"): runs the given UI test classes against an app the
# run's build job already built, on one simulator per kind, one after the
# other.
#
#   tools/ci_run_piece.sh tvos|ios "<kinds>" <products dir> -only-testing:... ...
#
# <kinds>: comma-separated simulator kinds for tools/ci_sim.py ("Apple TV",
# "iPhone", "iPad Pro 13,iPad mini"). <products dir> is .../Build/Products
# with the build's .xctestrun file. Result bundles and logs go to build/.
# On the Mac (CI_MAC=1) all passes share one slot in the simulator queue
# (tools/mac_slot.py); on GitHub the iOS passes wait longer (CI_SLOW 3),
# warm the app up first and retry a failed test once, like the PR job.
# Exit code: the first failing pass's, after every pass has run.
# The Mac's /bin/bash is 3.2, where "${a[@]}" of an empty array counts as
# unset under set -u, so a list that may be empty is written
# ${a[@]+"${a[@]}"}.
set -u
platform=$1 kinds=$2 products=$3
shift 3
ONLY=("$@")
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p build
xctestrun=$(ls "$products"/*.xctestrun 2>/dev/null | head -1)
[ -n "$xctestrun" ] || { echo "::error::No .xctestrun under $products"; exit 1; }
echo "Test plan: $xctestrun"

IFS=',' read -r -a KINDS <<< "$kinds"
SIMS=()
for kind in "${KINDS[@]}"; do
  udid=$(python3 "$here/tools/ci_sim.py" "$kind") || true
  [ -n "$udid" ] || { echo "::error::No $kind simulator on this runner"; exit 1; }
  echo "Simulator ($kind): $udid"
  SIMS+=("$udid")
done

if [ "${CI_INNER:-}" != "1" ]; then
  export CI_INNER=1
  if [ "${CI_MAC:-}" = "1" ]; then
    # One slot for every pass of this piece (see ci.yml's iOS job for why).
    args=()
    for s in "${SIMS[@]}"; do args+=(--sim "$s"); done
    exec python3 "$here/tools/mac_slot.py" run "${args[@]}" -- bash "$0" "$platform" "$kinds" "$products" ${ONLY[@]+"${ONLY[@]}"}
  fi
fi

EXTRA=()
if [ "$platform" = "ios" ] && [ "${CI_MAC:-}" != "1" ]; then
  export TEST_RUNNER_CI_SLOW=3
  EXTRA=(-retry-tests-on-failure -test-iterations 2)
fi

warm_up() {
  local sim=$1 app
  app=$(ls -d "$products"/Debug-iphonesimulator/MangaReader.app 2>/dev/null | head -1)
  [ -n "$app" ] || return 0
  xcrun simctl install "$sim" "$app" 2>/dev/null || return 0
  xcrun simctl launch "$sim" com.rustedimac.MangaReader > /dev/null 2>&1 || true
  sleep 15
  xcrun simctl terminate "$sim" com.rustedimac.MangaReader 2>/dev/null || true
  # Until a restart, a new simulator drops a just installed app's
  # notifications.
  if [[ "${ONLY[*]-}" == *ChapterNotificationUITests* ]]; then
    xcrun simctl shutdown "$sim" 2>/dev/null || true
    xcrun simctl bootstatus "$sim" -b > /dev/null
  fi
}

flaky() {
  grep -oE "Test Case '-\[[^]]+\]' (passed|failed)" "$1" 2>/dev/null \
    | sed -E "s/Test Case '-\[([^]]+)\]' (passed|failed)/\2 \1/" | sort -u \
    | awk '{s[$2" "$3]=s[$2" "$3]" "$1} END {for (t in s) if (s[t] ~ /passed/ && s[t] ~ /failed/) print t}' \
    | while read -r t; do
        echo "::warning::Flaky (passed only on its retry): $t"
        echo "- Flaky, passed only on its retry: \`$t\`" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
      done
}

result=0
for i in "${!SIMS[@]}"; do
  sim=${SIMS[$i]} tag=$(echo "${KINDS[$i]}" | tr ' ' '-')
  echo "Pass on ${KINDS[$i]}"
  xcrun simctl bootstatus "$sim" -b > /dev/null
<<<<<<< HEAD
  # Accessibility audit, this branch only: never merge.
  if [ "${CI_MAC:-}" != "1" ] && [[ "${ONLY[*]-}" == *testHelpful* ]]; then
    keys="EnhancedTextLegibilityEnabled ReduceMotionEnabled EnhancedBackgroundContrastEnabled DarkenSystemColors"
    [[ "${ONLY[*]-}" == *testHelpfulTransparency* ]] && keys=EnhancedBackgroundContrastEnabled
    for key in $keys; do
      xcrun simctl spawn "$sim" defaults write com.apple.Accessibility "$key" -bool true || true
    done
    [[ "${ONLY[*]-}" == *testHelpfulTransparency* ]] || xcrun simctl ui "$sim" increase_contrast enabled || true
    xcrun simctl shutdown "$sim" || true
    xcrun simctl bootstatus "$sim" -b > /dev/null
    xcrun simctl spawn "$sim" defaults read com.apple.Accessibility || true
  elif [ "${CI_MAC:-}" != "1" ] && [ "$platform" = "tvos" ]; then
    echo "Text size on this Apple TV: $(xcrun simctl ui "$sim" content_size 2>&1)"
  fi
=======
>>>>>>> base
  [ "$platform" = "ios" ] && [ "${CI_MAC:-}" != "1" ] && warm_up "$sim"
  # Stops a pass that prints nothing for 15 minutes (a hung test).
  python3 "$here/tools/hang_guard.py" -- xcodebuild test-without-building \
    -xctestrun "$xctestrun" -destination "id=$sim" \
    -resultBundlePath "build/Results-$tag.xcresult" ${EXTRA[@]+"${EXTRA[@]}"} ${ONLY[@]+"${ONLY[@]}"} \
    2>&1 | tee "build/test-$tag.log" \
    | grep --line-buffered -iE "error:|Test Case .*(passed|failed)|\*\* (BUILD|TEST)"
  status=${PIPESTATUS[0]}
  [ "$platform" = "ios" ] && [ "${CI_MAC:-}" != "1" ] && flaky "build/test-$tag.log"
  xcrun simctl shutdown "$sim" 2>/dev/null || true
  if [ "$status" -ne 0 ]; then
    tail -80 "build/test-$tag.log"
    [ "$result" -eq 0 ] && result=$status
  fi
done
exit $result
