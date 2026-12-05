#!/bin/bash
# EPUB engine benchmark on the Mac's simulators (docs/BOOK_ENGINE_BENCH.md).
#
#   tools/book-bench/run.sh build ios|tv
#       Release build with the BOOK_BENCH condition into a DerivedData of
#       its own. Run it through the build lane:
#       python3 ~/Developer/Agentic/_ci/mac_slot.py build -- tools/book-bench/run.sh build ios
#
#   tools/book-bench/run.sh sim ios|tv <UDID> [label]
#       BENCH_ENGINES="webkit" runs only the engines named.
#       Installs the build on that simulator, copies the books in, runs
#       each engine in a launch of its own and collects the results in
#       $BENCH_HOME/results/<label>/. Run it through the queue:
#       python3 ~/Developer/Agentic/_ci/mac_slot.py run --sim <UDID> --lock <DerivedData> -- \
#           tools/book-bench/run.sh sim ios <UDID> iphone
#
#   tools/book-bench/run.sh report
#       Prints the Markdown table (tools/book-bench/report.py).
#
# The queue shuts the simulator down when the run ends; this script also
# shuts it down itself, pass or fail.
set -euo pipefail
cd "$(dirname "$0")/../.."
BENCH_HOME="${BENCH_HOME:-$HOME/Developer/Agentic/_bookbench}"
BUNDLE=com.rustedimac.MangaReader
MODE="${1:?usage: run.sh build|sim|report ...}"

derived() { echo "${BENCH_DD:-$BENCH_HOME/dd-$1}"; }

case "$MODE" in
build)
  PLATFORM="${2:?ios or tv}"
  xcodegen generate >/dev/null
  if [ "$PLATFORM" = ios ]; then SCHEME=MangaReaderiOS; DEST='generic/platform=iOS Simulator'
  else SCHEME=MangaReader; DEST='generic/platform=tvOS Simulator'; fi
  xcodebuild build -project MangaReader.xcodeproj -scheme "$SCHEME" -configuration Release \
    -destination "$DEST" -derivedDataPath "$(derived "$PLATFORM")" \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) BOOK_BENCH' \
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES -quiet
  ;;
sim)
  PLATFORM="${2:?ios or tv}"; UDID="${3:?simulator UDID}"; LABEL="${4:-$UDID}"
  if [ "$PLATFORM" = ios ]; then PRODUCTS=Release-iphonesimulator; ENGINES="${BENCH_ENGINES:-native textkit2 webkit}"
  else PRODUCTS=Release-appletvsimulator; ENGINES="${BENCH_ENGINES:-native textkit2}"; fi
  # Apple TV keeps no Documents folder: the app reads Library/Caches/BookBench there.
  if [ "$PLATFORM" = ios ]; then STORE=Documents/BookBench; else STORE=Library/Caches/BookBench; fi
  APP="$(derived "$PLATFORM")/Build/Products/$PRODUCTS/MangaReader.app"
  [ -d "$APP" ] || { echo "No build at $APP. Run: run.sh build $PLATFORM" >&2; exit 3; }
  python3 tools/book-bench/fetch_books.py "$BENCH_HOME/books"
  OUT="$BENCH_HOME/results/$LABEL"
  mkdir -p "$OUT"
  trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true' EXIT
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl install "$UDID" "$APP"
  DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
  mkdir -p "$DATA/$STORE"
  for book in "$BENCH_HOME"/books/*/; do
    name="$(basename "$book")"
    [ -d "$DATA/$STORE/$name" ] || cp -R "$book" "$DATA/$STORE/$name"
  done
  # The simulator's processes are children of its launchd_sim.
  LAUNCHD="$(pgrep -f "launchd_sim .*$UDID" | head -1 || true)"
  for engine in $ENGINES; do
    for round in 1 2 3; do
      rm -f "$DATA/$STORE/results-$engine.json"
      xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
      xcrun simctl launch "$UDID" "$BUNDLE" -uiTesting -bookBench -bookBenchEngine "$engine" >/dev/null
      web_peak=0
      for _ in $(seq 1 600); do
        [ -f "$DATA/$STORE/results-$engine.json" ] && break
        if [ "$engine" = webkit ] && [ -n "$LAUNCHD" ]; then
          # Resident size of this simulator's web content processes (KB).
          now="$(ps -axo ppid=,rss=,comm= | awk -v p="$LAUNCHD" '$1 == p && /WebKit\.WebContent/ {s += $2} END {print s + 0}')"
          [ "$now" -gt "$web_peak" ] && web_peak="$now"
        fi
        sleep 1
      done
      xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
      if [ -f "$DATA/$STORE/results-$engine.json" ]; then
        cp "$DATA/$STORE/results-$engine.json" "$OUT/$engine-$round.json"
        [ "$engine" = webkit ] && echo "$web_peak" > "$OUT/webkit-$round.webcontent-kb"
        echo "$LABEL $engine round $round: done"
      else
        echo "$LABEL $engine round $round: no result after 10 minutes" >&2
      fi
    done
  done
  ;;
report)
  python3 tools/book-bench/report.py "$BENCH_HOME/results"
  ;;
*)
  echo "usage: run.sh build|sim|report ..." >&2; exit 2 ;;
esac
