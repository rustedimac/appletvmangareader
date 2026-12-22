#!/bin/bash
# Builds one app and its UI tests for the daily full run
# (.github/workflows/daily.yml, docs/CI.md "Daily full run") and packs the
# products and their .xctestrun into build/products.tgz.
#
#   tools/ci_daily_build.sh tvos|ios
#
# Run it from the repository root, after `xcodegen generate`. On the Mac set
# CI_MAC=1.
set -e
platform=$1
mkdir -p build
if [ "$platform" = "tvos" ]; then
  scheme=MangaReader; dest='generic/platform=tvOS Simulator'
else
  scheme=MangaReaderiOS; dest='generic/platform=iOS Simulator'
fi
DD="$RUNNER_TEMP/DerivedData"
BUILD=()
if [ "${CI_MAC:-}" = "1" ]; then
  # The PR jobs' DerivedData on this runner, so the build is
  # incremental; the queue's build lane (docs/CI.md).
  N=""; rn="${RUNNER_NAME##*-}"; case "$rn" in ""|*[!0-9]*) ;; *) N="-$rn";; esac
  DD="$(python3 tools/mac_slot.py where derived)/MangaReader-ci${N}"
  [ "$platform" = "ios" ] && DD="$(python3 tools/mac_slot.py where derived)/MangaReader-ci-ios${N}"
  BUILD=(python3 tools/mac_slot.py build --lock "$DD" --)
fi
set +e
"${BUILD[@]}" xcodebuild build-for-testing \
  -project MangaReader.xcodeproj -scheme "$scheme" -destination "$dest" \
  -derivedDataPath "$DD" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
  2>&1 | tee build/build.log | grep --line-buffered -E "error:|\*\* (BUILD|TEST)"
status=${PIPESTATUS[0]}
set -e
if [ $status -ne 0 ]; then tail -80 build/build.log; exit $status; fi
# Only this platform's products and its test plan (tar keeps the
# app bundles' symlinks and permissions).
sdk=appletvsimulator; [ "$platform" = "ios" ] && sdk=iphonesimulator
out="$PWD/build/products.tgz"
cd "$DD/Build/Products"
tar -czf "$out" "Debug-$sdk" $(ls *.xctestrun | grep "$sdk")
ls -la "$out"
