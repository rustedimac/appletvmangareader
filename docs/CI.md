# CI and where tests run

What to test and how to judge it: [TESTING_GUIDE.md](TESTING_GUIDE.md). Every
feature PR adds or updates its rows there (`tools/check_testing_guide.py`
runs in the UI lint job).

## GitHub Actions: smoke on PRs, full suite on main

`.github/workflows/ci.yml` runs on GitHub's runners:

| | Every PR push | Merge to main, nightly (3 AM Eastern), manual run |
|---|---|---|
| UI lint (Linux, seconds) | yes | yes |
| MangaCore unit tests (`swift test`, about 1 min) | yes | yes |
| tvOS UI tests | **smoke set** (about 20 min with build), when the PR can affect the tvOS app | **full suite** (about 55 min at 125 tests) |
| iOS build and UI tests | iPhone **smoke set** (about 12 min of tests on the Mac, about 20 on GitHub), when the PR can affect the iPhone/iPad app; an iPad Pro 13 pass only for the iPad layout classes the PR changes | **full iPhone suite** (about 70 min at 160 tests) plus the iPad layout passes on an iPad Pro 13 and an iPad mini |
| Time limit per job | **60 minutes** (since 2026-12-09) | 180 minutes |

### Where a PR's macOS jobs run (the Mac or GitHub)

Since 2026-12-04 (John: "offloading CI works on mine, so we could run 3~4 on mine and 2~3 on github simultaneously"), *Choose jobs* also runs `tools/ci_route.py` for same-repository PRs while `MAC_RUNNER` is `on`. Every job runs on exactly one side; GitHub and the Mac each run different jobs (John, 2026-12-06). Since 2026-12-06 (CI plan step 2) it sends each job to the side where it should **finish** first, not where fewer jobs wait:

- **Finish time** = the side's line in minutes (every waiting macOS job's typical minutes, plus half for each running one, divided by its runners: the Mac's 3 simulator slots, GitHub's 5 free-plan jobs) + this job's own typical minutes there. Typical minutes, measured 2026-12-06: Mac MangaCore 2, tvOS smoke 25, iOS smoke 55; GitHub 3, 26 and 74. The Mac wins a tie. So MangaCore goes wherever it starts soonest, and a UI job only goes to GitHub when the Mac's line is long enough to make up for GitHub's slower machines.
- **PR iOS jobs are weighed too** (since 2026-12-07: the Mac's line had reached 26 iOS jobs, about 8 hours, with GitHub idle). On GitHub the iOS tests wait 3x longer and retry a failed test once (below). The repo variable `CI_IOS_ON_GITHUB=off` keeps them on the Mac again.
- **Merges, nightly and manual runs run iOS on the Mac**, like tvOS: on GitHub the full iOS suite ran past the 3-hour limit, so every merge's iOS job there was cancelled and main never reported. Only the newest merge's iOS job waits (`mac-main-ios`).
- **The Mac only while it's online** (John, 2026-12-09: "as long as it is up"). While the Mac is asleep or away, every new job goes to GitHub instead of waiting for it (a job sent to a sleeping Mac waited up to 24 hours). With the optional repository secret `CI_RUNNERS_TOKEN` (a fine-grained token with Administration: read on this repository; the workflow's own `GITHUB_TOKEN` can't list runners), the router asks GitHub whether a `mangareader-mac` runner is online. Without it, it infers: a Mac job that has waited 10 minutes or more while no Mac job runs means the Mac is off; with no Mac jobs at all it counts as on. The *Choose jobs* log says which it used.
- **PRs never run a full UI suite** (since 2026-12-09). A PR that changes `project.yml` or a shared UI test helper runs the smoke set like any other; the full suites run on main and nightly. (Before, such a PR ran the full suite on the Mac, which took hours under load.)
- Jobs already waiting don't move; only new runs are routed. The *Choose jobs* log prints both lines in minutes. (Before step 2 the router counted jobs: the Mac first up to 4, then GitHub up to 5, then the line with fewer jobs per runner. That sent 74-minute iOS jobs to GitHub as readily as 3-minute MangaCore ones.)
- A job sent to GitHub says so in its job summary ("Ran on GitHub's … runner") and runs on the `xcode-27` image (standard label, free for public repositories): newest released Xcode 27 and iOS/tvOS 27 simulators, so the same OS generation as the Mac (Xcode 27.2 on the image on 2026-12-04; the first offloaded run, PR #244, ran the tvOS smoke set there in 31 minutes, all 52 passing, and MangaCore in 3). The Mac-only steps (queue, disk check, CI simulators, clean-up) don't run there.
- Merges to main keep tvOS and MangaCore on the Mac; their iOS job runs on GitHub's `xcode-27` image (since 2026-12-04; before, it ran on `macos-15` with Xcode 16 and iOS 18, where the iPad layout tests fail). Since 2026-12-06 the nightly and manual runs take the same path as merges (MangaCore and tvOS on the Mac, iOS on `xcode-27`), and fork PRs use `xcode-27`. Before that they ran on `macos-15` with Xcode 16, where the iOS app stopped compiling on 2026-12-04 and the full tvOS suite ran into the 3-hour limit, so the nightly checked nothing. If the job count can't be read, every PR job goes to GitHub (since 2026-12-09; before, everything stayed on the Mac).
- The runner counts are `CI_MAC_CAP` (3) and `CI_HOSTED_CAP` (5), and the typical minutes are `MINUTES`, all in `tools/ci_route.py` (`--self-test` checks the rules). Update `MINUTES` when job times change a lot. The Mac's simulator slot limit (`_ci/slots`) stays John's call.

### iOS UI tests on GitHub's runners (CI plan step 3)

GitHub's `xcode-27` VMs run UI tests 3 to 9 times slower than the Mac, and on 2026-12-06 9 of 15 PR iOS jobs there failed on timing, not on bugs. On GitHub (not on the Mac) the iOS job now:

- **Scales waits by 3.** CI sets `TEST_RUNNER_CI_SLOW=3`; xcodebuild passes it to the tests as `CI_SLOW`. iOS UI tests wait with `waitForExistence(slow: seconds)` (`App/UITests-iOS/UITestSupport.swift`), never `waitForExistence(timeout:)`, so every wait stretches on slow machines and stays the same on the Mac. `XCTWaiter` / `wait(for:timeout:)` waits multiply their timeout by `ciSlow` too. Write new waits the same way. Fixed `sleep`s don't scale: prefer waiting for an element.
- **Warms up the simulator.** It boots, installs the app and launches it once before each pass, so the first test doesn't pay for the cold start.
- **Retries only failed tests, once** (`-retry-tests-on-failure -test-iterations 2`). A test that fails twice still fails the job. A test that passes only on its retry is listed as **flaky** in the job summary and as a warning: fix it, don't ignore it.

PR iOS jobs go to GitHub when the router expects them to finish sooner there, unless the repo variable `CI_IOS_ON_GITHUB` is `off`.

### Which macOS jobs a PR runs

The first job, *Choose jobs*, runs `tools/ci_changes.py` on Linux and skips the macOS jobs a PR's files can't affect. Since 2026-12-02 merges to main do the same, against the previous main, so a docs-only merge takes no macOS runner (a push whose previous main isn't in the shallow clone runs every job). Nightly and manual runs always run every job. A merge that ran no macOS job neither opens nor closes the "CI is red on main" issue.

| The PR changes | MangaCore tests | tvOS job | iOS job |
|---|---|---|---|
| Only docs, Markdown, `tools/check_*.py` | skipped | skipped | skipped |
| `App/Sources-iOS/`, `App/UITests-iOS/`, `App/iOS-Info.plist` | skipped | skipped | runs |
| `App/UITests/`, `TopShelf/`, tvOS plists and entitlements, the smoke list | skipped | runs | skipped |
| `App/Sources/`, `App/Resources/`, `project.yml` | skipped | runs | runs |
| `tools/learner-dict/` (the MangaCore tests run its builder) | runs | skipped | skipped |
| `Packages/MangaCore/`, a workflow, or anything the script doesn't know | runs | runs | runs |

- UI lint and the Features check run on every PR, whatever it changes.
- The macOS jobs wait for UI lint (under a minute), so a PR with a lint error doesn't hold a macOS runner until the lint is fixed.
- A skipped job shows as "Skipped" on the PR. That counts as passing: GitHub treats a skipped required check as passed. The main branch has no required checks today (no branch protection or rulesets); if some are added, require the job names above, not *Choose jobs*.
- When adding a folder or a file a target builds from, add it to the lists in `tools/ci_changes.py`; `python3 tools/ci_changes.py --self-test` checks the rules (it also runs in CI). Until then the script runs every job for it.

- **Smoke set**: the classes in `tools/ui_smoke_tests.txt`, plus every UI test file the PR adds or changes (so a PR's new tests always run on it). A PR that changes `project.yml` or a shared test file (any Swift file in the UI test folder that isn't a `*UITests.swift` class, such as `UITestHelpers.swift` or the iOS `UITestSupport.swift`) runs the smoke set too, never the full suite (since 2026-12-09; from 2026-12-06 it ran the full suite). `tools/select_ui_tests.py` makes the choice and the job log prints the classes it picked. The iOS job does the same with `tools/ios_ui_smoke_tests.txt` and the files under `App/UITests-iOS/` (`select_ui_tests.py --ios`), since 2026-12-04 (John: "Smoke set on PRs"); the full iPhone suite took over an hour per PR and kept the Mac queue 25+ runs deep.
- **iPad passes on a PR**: only when the PR changes one of the iPad layout classes (`LargeScreenLayoutUITests`, `WelcomeLayoutUITests`, `ScrollIndicatorUITests`, `SharedDeviceUITests`, `CoverTagsUITests`), and then only those classes on the iPad Pro 13 (since 2026-12-09). On GitHub the two iPad passes took about 75 minutes of every iOS PR job (run 48225687983).
- **Full suite on a PR**: start the workflow by hand on the PR's branch (Actions, CI, Run workflow). Do this for changes that reach screens the smoke set doesn't cover, such as settings layout, Home rows, or server editors.
- **Red main**: when a full run fails, the *Report main status* job opens an issue titled "CI is red on main", or comments on the open one. The issue keeps a list of the jobs that are red (MangaCore, tvOS, iOS), and closes only when each of them has passed again, so a green iOS-only merge can't close an issue that tvOS opened (since 2026-12-06). A job that runs into its time limit counts as red; only a job cancelled while still waiting (a newer merge replaced it) is left to the newer run. Fixing a red main comes before merging anything else. Every merge that can affect the tvOS app runs the full suite (unless a newer merge replaces it while it waits, below), so the first red run points at the merge, or the few merges, that broke it.
- The UI job builds once (`build-for-testing`), then runs tests (`test-without-building`) on a tvOS simulator, with a 180 minute timeout (the full suite passed 90 minutes, then 120, on 2026-11-26). Results stream into the job log as they finish, and the xcresult is uploaded when a run fails or times out.
- **Hang reaper:** every `test-without-building` (tvOS, and each iOS pass) runs under `tools/hang_guard.py`. If xcodebuild prints nothing for 15 minutes, the guard stops it (SIGINT first, so the xcresult is still written), prints `::error::hung: …` with the last line it saw, and the job fails with exit 124. A hang costs 15 minutes instead of the 180 minute timeout. xcodebuild prints a `Test Case` line as every test starts and ends, so no healthy run goes quiet that long. To change the limit, set `CI_HANG_MIN` on the step. UI lint runs `python3 tools/hang_guard.py self-test`.

### What limits CI, and what doesn't help

The repository gets at most **5 macOS runners at once** (GitHub free plan). With many open PRs, runs wait in that queue far longer than they run, so what matters is runner minutes per run, not only how long one run takes.

- `simctl list` runs in the background during `build-for-testing`. Its first call starts CoreSimulator, which took 2 to 3 minutes on its own. Build plus simulator start went from about 6 minutes to under 2 (PR #42).
- **Don't run UI tests on parallel simulator clones.** Tried in PR #42 with 3 clones: each test ran 2 to 5 times slower on the 3-core runner (a 10 second reader test took 25 to 40 seconds, CategorySelection tests failed under the load), and the job hit the 60 minute timeout.
- **Don't shard the UI tests across several runners.** Each shard pays for its own build and simulator start, so sharding uses more runner minutes and makes the queue longer.
- The UI tests themselves are the cost: 43 minutes at 91 tests on main (run 280). A few take far longer than the rest, e.g. `CategorySelectionUITests.testServerEditorListsCategoriesAndSavesTicks` (170 s), `DesignLayoutUITests.testSettingsScreens` (127 s), `FreeLibraryUITests.testSettingsShowsCreditsAndCanRemoveAndRestore` (82 s). Speeding those up is where further time comes from. That cost is also why PRs run only the smoke set.


Push runs happen only on `main`. Each PR branch gets one run per push, and a new push cancels the previous run for that branch, queued or running. The group is the branch (with its repository), not the PR number, because threads reuse their branch for the next PR: a new PR on the branch cancels the merged PR's leftover run. Merging or closing a PR also starts a short run (event type `closed`) that skips every job; it only exists to cancel that PR's stale run, so a merged PR never holds a Mac runner. (On 2026-12-02, 13 runs of already merged PRs were still queued or running, three of them on Mac runners.) Runs on main (merges, nightly, manual) each get a concurrency group of their own, so none is ever cancelled or replaced: every merge gets its full run. (Before 2026-11-30 they shared a group, and a newer merge silently replaced a queued main run.) One exception, since 2026-12-01 ("Newest main only"): the Mac jobs of merges, tvOS and (since 2026-12-02) MangaCore. A running Mac job always finishes, but when several merges wait for it, only the newest waits on (it contains the others' changes) and the older waiting jobs are cancelled. Their runs don't report to the "CI is red on main" issue; the newest one does. Since 2026-12-06 the iOS job of merges follows the same rule (group `gh-main-ios`; `mac-main-ios` since it moved to the Mac on 2026-12-07): on 2026-12-05, 20 merge iOS suites of 75 to 180 minutes each sat queued on GitHub ahead of every PR job. The nightly full run is unaffected. On 2026-12-02 one MangaCore job per merge, 26 in all, sat queued on the Mac before this.

A run that sits in "queued" for a long time is waiting for a free macOS runner. It has not hung. To check, compare each job's `created_at` with its `started_at`. Don't re-run superseded runs.

A PR with merge conflicts gets no `pull_request` run. Merge `main` into the branch and push.

## CI on the maintainer's Mac (self-hosted runners)

John chose "Mac for merges" on 2026-11-30, and since 2026-12-01 the Mac does most macOS CI. While the repository variable `MAC_RUNNER` is `on`, the MangaCore, tvOS and iOS jobs of **merges to main and PRs from this repository** run on his MacBook, and so do the nightly and manual runs (since 2026-12-06; the iOS job of those stays on GitHub's `xcode-27`, like merges). Fork PRs stay on GitHub's `xcode-27`.

- **Four runners:** `mangareader`, `mangareader-2`, `mangareader-3` and `mangareader-4`, all labelled `mangareader-mac`, so up to four macOS jobs run at once. Each runner has its own simulators, named with its number: "CI Apple TV", "CI Apple TV 2", "CI iPhone 3" and so on.
- **Simulators on the newest OS:** each run picks the newest tvOS or iOS runtime that the Mac's Xcode can run (iOS/tvOS 27.2 on 2026-12-01), so CI tests the current look (Liquid Glass). Some runtimes support only one device, such as an iOS 27.2 build that only runs the iPhone Duo, and they carry the same version number as the general one. So runtimes of the same version are ranked by how many device types they support, and the general one wins. The device is a regular one: the newest plain numbered iPhone (no Duo, Air, e, Plus or Max, judged by the device type ID) and an Apple TV 4K (3rd generation). A runner's simulator is made again when a newer runtime is installed, or when it's on the wrong runtime or device type. It never uses the maintainer's own simulators.
- **Setup, once per runner, on the Mac:** `bash tools/mac_runner_setup.sh`. It registers a runner labelled `mangareader-mac` that starts at login, makes every outside contributor's workflow run wait for approval, and sets `MAC_RUNNER` to `on`.
- **Off switch:** `bash tools/mac_runner_setup.sh off` (or set `MAC_RUNNER` to `off` under Settings, Secrets and variables, Actions). Every job goes back to GitHub's runners on the next run. `remove` unregisters the runner.
- **Fork code never runs on the Mac.** Only `push` runs on `main` and PRs whose branch is in this repository pick the Mac, and fork PRs need approval before any workflow runs.
- **Mac asleep:** new PR jobs go to GitHub (above). Jobs already sent to the Mac, and the Mac jobs of merges and the nightly run, wait in the queue until the Mac is back (up to 24 hours).
- On the Mac a job checks for 5 GB free and runs its simulator tests through the shared queue (`tools/mac_slot.py`, 4 at once). The iOS job takes one queue slot for all three of its passes (iPhone, then the 13-inch iPad Pro and iPad mini layout checks), so it waits in the queue once: queuing each pass on its own paid the wait three times and ran PR #246's job into the 180-minute limit (2026-12-03). The queue's own messages, such as why a job is waiting ("disk below 5 GB", "3 running, 2 ahead"), show in the job log. It always shuts its simulator down (pass, fail or cancel) and deletes its result bundle afterwards. Every 3 days it also erases its runner's CI simulators (`mac_slot.py erase-sims`): each test install and its data stayed behind, and the four runners' simulators grew 5 to 8 GB each (2026-12-03). The erase happens only when the simulator is shut down and no queued or running job names it, and only for "CI ..." simulators; the date of each erase is in `~/Developer/Agentic/_ci/erased/<UDID>`. The next run installs the app again, as every run does.

## Quick tests: the maintainer's Mac

Use the maintainer's MacBook (with Xcode and a tvOS simulator) for quick checks before pushing, so a fix doesn't wait an hour in the runner queue:

- `swift test` in `Packages/MangaCore` (about 1 minute).
- Re-running **one** failing UI test, especially one that is hard to fix from CI logs alone, such as a focus problem. Run just that test, e.g.
  `xcodebuild test -project MangaReader.xcodeproj -scheme MangaReader -destination 'platform=tvOS Simulator,name=Apple TV' -only-testing:MangaReaderUITests/<Class>/<testMethod> CODE_SIGNING_ALLOWED=NO`
- Send back only the failures (failing assertions and the lines around them), not the whole log.
- Only when the Mac is awake and reachable. If it isn't, fix from the CI log and push.
- A local pass doesn't replace a green PR run.

### Disk and simulators on the Mac

The Mac's disk filled up on 2026-11-28 while several threads each kept their
own DerivedData folders, result bundles and throwaway simulators, and two of
them ran three simulators at once. On the Mac:

- **One DerivedData per scheme**, shared by every clone:
  `~/Developer/Agentic/_derived/<scheme>` (e.g. `_derived/MangaReaderiOS`,
  `_derived/MangaReader`; device builds `_derived/<scheme>-device`). Pass it
  as `-derivedDataPath`; the scripts in `tools/` use it (override with
  `MR_DERIVED_DATA`). No per-thread `dd*` / `DD` / `build/DerivedData`
  folders.
- **A shared DerivedData is locked while a job uses it.** The queue finds
  it from `-derivedDataPath` (also inside a `bash -c "..."` script), from an
  `-xctestrun …/Build/Products/x.xctestrun` path, or from `--lock DIR`
  (`--dd DIR` is a throwaway: a `run` deletes it when it ends, unless another
  queued or running job still names it; on `build` it's kept, as `--lock`).
  A test run whose DerivedData has no built app exits 3 instead of
  reporting 0 tests. If it can't find a DerivedData it warns, and the job is
  neither locked nor commit-checked: a
  build or test run waits while another running job uses the same folder.
  Before a `run` starts, the queue checks the commit stamped in the built
  app (`MRGitCommit`) against `git rev-parse --short HEAD` in the job's
  folder. If another thread rebuilt the folder since your build, the job
  exits 3 without testing: build again, then queue again. On 2026-12-01
  threads overwrote `_derived/MangaReader` and `_derived/MangaReaderiOS`
  mid-run and some Mac results were for the wrong commit; results from
  before this check aren't evidence. A built app with an empty
  `MRGitCommit` can't be checked: the queue prints a warning and lets the
  job run. The "Stamp git commit" build phase declares the built
  Info.plist as its input (since 2026-12-02), so Xcode stamps it after
  processing the plist; before that a tvOS build left the stamp empty. `--no-commit-check` is only for commands
  that don't test this repository's apps.
- **Free disk:** the queue starts no job (either lane) while the Mac has
  under 5 GB free (`MAC_SLOT_MIN_FREE_GB`; John lowered it from 20 on 2026-12-06). Free space is what Finder shows, purgeable space included (macOS "available for important use"); plain `df` free read 19 GB when Finder showed 30.
- **Every simulator test run goes through the queue**
  `python3 ~/Developer/Agentic/_ci/mac_slot.py run --sim <udid> -- xcodebuild test-without-building ...`
  (the same file as `tools/mac_slot.py`). At most 4 run at once (John, 2026-12-01; change it with a number in `~/Developer/Agentic/_ci/slots`), first come
  first served; it shuts the `--sim` simulators down when the run ends, pass
  or fail, and deletes a throwaway `--dd` DerivedData. `mac_slot.py status`
  shows who is running and waiting. Boot your simulator only once you hold
  the slot. On 2026-11-30 ten threads ran simulator jobs at once, each with
  its own DerivedData, and free disk fell from 81 GB to 29 GB.
- **Every compile goes through the build lane**
  `python3 ~/Developer/Agentic/_ci/mac_slot.py build -- xcodebuild build-for-testing ...`
  (also `swift build` and `swift test`). At most 2 run at once (a number in
  `~/Developer/Agentic/_ci/build_slots` changes it). A build waits only for
  other builds, never for simulator runs. On 2026-12-01 parallel threads'
  compiles ran outside any limit: about 50 `swift-frontend` processes and a
  load average over 600 on the MacBook.
- **Delete only your own DerivedData and result bundles**, and only once
  your runs are done. A cleanup across threads deletes a folder only if
  `mac_slot.py in-use <path>` exits 1 (no running or queued job names it or
  works under it), no process has it open, and nothing in it changed in the
  last hour. On 2026-11-30 a cleanup removed a thread's DerivedData while
  its runs were waiting in the queue, and they failed with "Cannot launch
  simulated executable".
- **Shut simulators down as soon as a run ends** (John, 2026-11-30: a booted
  simulator keeps using the Mac's CPU). `xcrun simctl shutdown <udid>` for
  every simulator the run booted, right after the last test, pass or fail;
  never leave one booted while waiting or reporting. Never delete the
  GameScanner simulators.
- **Clean up at the end of every run**: delete the `.xcresult` bundles once
  the screenshots or failures are copied out, and delete the throwaway
  simulators the run created. Delete simulators only with
  `python3 ~/Developer/Agentic/_ci/mac_slot.py delete-sim <udid>...`, never
  `xcrun simctl delete` directly: it keeps any simulator a queued or running
  job names (`--sim`, its UDID or its name), any booted one, and the
  protected ones (the maintainer's own, GameScanner's, the CI and standing
  UI-test simulators). **Never run `xcrun simctl delete unavailable`** (or
  `delete all`): when CoreSimulator briefly can't mount a runtime's disk
  image ("Unable to discover any Simulator runtimes" in
  `~/Library/Logs/CoreSimulator/CoreSimulator.log`), every simulator on it
  shows as unavailable and gets deleted, protected ones included. On
  2026-12-05 every simulator on iOS 26.2 and tvOS 26.5 vanished this way,
  among them the maintainer's iPhone 17 Pro, iPad Pro 13 and Apple TV 4K,
  although both runtimes were still installed. On 2026-12-01 a cleanup deleted another thread's
  three simulators while its jobs waited in the queue, and they failed with
  "Unable to find a device". Delete only your own thread's simulators, even
  when asked to "delete the <x> sims". `mac_slot.py in-use <udid>` shows
  who needs one.
- Check free space first (`df -h /System/Volumes/Data`); don't start a
  simulator run with less than 5 GB free.
- **Simulators on the external drive** (John, 2026-12-06): idle CI and
  thread simulators live on `/Volumes/Untitled/Developer/CoreSimulator/Devices`
  (APFS). Each one's folder in `~/Library/Developer/CoreSimulator/Devices`
  is a link to its folder there, so `simctl`, `xcodebuild` and the queue see
  it as usual. To move one: shut it down, check `mac_slot.py in-use <udid>`
  shows nothing, copy its UDID folder to the drive, link it back, then remove
  the internal copy. `delete-sim` and auto-clean delete the drive copy too.
  If the drive isn't mounted, moved simulators show as unavailable: plug it
  back in, and never "clean them up" (see the `delete unavailable` rule
  above). Build folders and checkouts may also go on the drive
  (`/Volumes/Untitled/Developer/Agentic/_derived`, `_threads`).
- **When your PR merges or closes, empty your `_threads/<name>` folder** of
  everything a rebuild can recreate: its `dd*` DerivedData, `.xcresult`
  bundles, `results/` and `products-*` folders, and its simulators (through
  `delete-sim`). Keep the clone only while you still have an open PR. On
  2026-12-01 the queue stopped for over an hour at 10 GB free (under the
  20 GB floor) with about 20 jobs waiting, because merged PRs' threads had
  left 37 GB in `_threads` and 42 GB of simulators behind.
- **A cleanup may not show up in `df` right away.** Time Machine keeps a
  local APFS snapshot from the start of each backup, and files deleted after
  that snapshot keep using space until it is thinned. On 2026-12-01 about
  19 GB of deletions freed nothing until the running backup finished and
  `tmutil thinlocalsnapshots / 40000000000 4` released them (free space
  went from 5 GB to 66 GB). Check with `tmutil listlocalsnapshots /` and
  `tmutil status`; thin only after the backup has finished (`Running = 0`
  and the latest backup on the server is newer than the snapshot), never
  while one is copying.

### External drive for build output (since 2026-12-06)

John, 2026-12-06: "/Volumes/Untitled/Developer is a safe folder to use", and
the drive "stays plugged in even when the laptop is closed". It is a SanDisk
Extreme SSD, APFS, on USB at 10 Gb/s (about 1 GB/s read), with about 800 GB
free, while the internal disk keeps filling up.

- `~/Developer/Agentic/_ci/external` holds the work folder on the drive:
  `/Volumes/Untitled/Developer/Agentic`.
- `python3 ~/Developer/Agentic/_ci/mac_slot.py where derived` prints where
  DerivedData goes, and `... where threads` where a thread's work folder goes:
  `_derived` / `_threads` on the drive while it is mounted, writable and has
  20 GB free, otherwise the same folders under `~/Developer/Agentic`.
- **CI** puts each runner's DerivedData there (`MangaReader-ci*`).
- **Threads**: put new work in `$(python3 ~/Developer/Agentic/_ci/mac_slot.py where threads)/<name>`
  and DerivedData in `$(... where derived)/<name>` (or under your thread
  folder). The queue, `in-use` and the locks work the same on either disk.
- **Simulators stay on the internal disk.** Xcode and the CI jobs use the
  default simulator set; moving it to the drive would need a symlinked
  `CoreSimulator/Devices`, which breaks every simulator at once if the drive is
  missing at boot.
- **If the drive is unplugged**, a job building on it fails (as with a full
  disk), and the next job builds on the internal disk instead, with a full
  rebuild. Nothing is created on the internal disk under `/Volumes/...`.
- **The automatic cleanup** looks at both places. Once a runner's DerivedData
  exists on the drive, the old internal `_derived/MangaReader*` folder of the
  same name goes after a day without use.
- Turn it off: delete `~/Developer/Agentic/_ci/external`.

### Automatic cleanup (hourly, no approval needed)

John, 2026-12-05: "can this not be done automatically? why do i have to juggle
around". An agent session on the Mac may not delete anything without his typed
OK, so the cleanup is a plain script that the Mac runs itself:
`mac_slot.py auto-clean`, started by a launchd job. No agent and no approval
are involved once it's installed.

**Install, once, in Terminal on the Mac:**

```
curl -fsSL https://raw.githubusercontent.com/rustedimac/appletvmangareader/main/tools/mac_slot.py -o /tmp/mac_slot.py && python3 /tmp/mac_slot.py auto-clean --install
```

It copies the script to `~/Developer/Agentic/_ci/auto-clean/`, registers the
launchd job `com.mangareader.mac-autoclean`, and prints a **dry run**: the
list of what it would delete, with nothing deleted. From the next hourly pass
it deletes for real. Run the same command again to update it.

**When it runs:** launchd wakes it every 5 minutes. Each time it checks the
free disk and looks for hung jobs. It does a cleaning pass once an hour, and
right away (at most every 15 minutes) while the Mac has under 30 GB free.

**What it deletes.** Only things it can tie to a pull request that is MERGED
or CLOSED (it asks `gh`), and only when all of these hold:

- no queued or running job names it (`mac_slot.py in-use`), no running
  process names it or works inside it;
- nothing in it changed in the last hour (a simulator: shut down, and not
  booted in the last hour);
- for a thread folder, nobody committed or switched branches in its checkout
  in the last 6 hours, and every pull request from its branch is merged or
  closed.

What counts:

- **Build output** in the thread work folders (`_threads/<name>`, `_wt/<name>`,
  `_dd/<name>`, `_tmp/<name>`, `_pr<N>-ci`, and the non-shared folders in
  `_derived`): DerivedData folders (`dd*`, `DerivedData`) and `.xcresult`
  bundles. Never a checkout, a log or a screenshot.
- **Simulators** that belong to such a folder or pull request.

How it finds the pull request: a `pr123` in the folder or simulator name
(`_wt/pr292`, "PR292v3 Apple TV"); the branch of the checkout inside a thread
folder; a simulator whose name starts with the thread folder's name
("switch-rows iPhone" for `_threads/switch-rows`) or whose UDID is written in
the folder's `sims.txt` / `sims.env` / `*.udid` file. When a name says
nothing, claim it:
`python3 ~/Developer/Agentic/_ci/mac_slot.py auto-clean --claim <PR number> <simulator UDID or folder>...`.
**So name your simulators and folders after your thread folder or PR number**,
or they stay until someone removes them by hand.

**What it never touches:** anything for an OPEN pull request; anything it
can't tie to a pull request (it lists those in the log and leaves them);
anything whose state it couldn't read from GitHub; the maintainer's own
simulators (07BBADF0, 4EBA8AC3, 05B57BD2, A53651BB), GameScanner's simulators
and folders, the runners' "CI ..." simulators, the stock simulators Xcode
creates, and the shared `_derived/MangaReader*` folders. The protected list
is `KEEP_UDIDS` / `KEEP_NAMES` in `tools/mac_slot.py`, the same one
`delete-sim` uses.

**Also, since 2026-12-06** (John: "make sure sims and unused items get
deleted after the PR items get merged"):

- **Detached checkouts** count: their PR is the one holding the checked-out
  commit (`gh api repos/…/commits/<sha>/pulls`).
- **Tagged names** count: "Index222 iPhone 18 Pro" or "LKP286 iPad mini" is
  read as PR #222 or #286 (letters plus a 3- or 4-digit number at the start
  of the name; device words like "iPhone16" don't count).
- **A thread's own logs** name its simulators: UDIDs in the `.txt`, `.sh`,
  `.log`, `.out` and `.env` files of its folder, two levels down (not inside
  checkouts, DerivedData or result bundles).
- **Finished checkouts go too**, once their tracked files are unchanged, their
  HEAD commit is in a merged or closed PR (so nothing is only on the Mac), and
  nobody touched them for 24 hours. Logs and screenshots beside them stay.
- **Old device support copies** in `~/Library/Developer/Xcode/*
  DeviceSupport`: a version older than the newest one of the same device
  model, untouched for 14 days.
- **Under 30 GB free it resets idle CI simulators** (`simctl erase`), biggest
  first and only those over 3 GB, until there is 35 GB free. Each CI run
  installs its app afresh, so nothing is lost. Each one at most every 6 hours.
- **When the disk stays under 30 GB** after a pass, the Mac shows a
  notification (at most every 3 hours): nothing more could be deleted safely,
  so ask for a disk list.
- **It updates itself** once an hour from `tools/mac_slot.py` on main, only
  if the new copy passes its own self-test, and copies it to the queue's
  `~/Developer/Agentic/_ci/mac_slot.py` too. A merged fix reaches the Mac
  without running the installer again. Running the install command again is
  still fine.

**Hung jobs.** A job that holds a slot is stopped when its `xcodebuild` has
done nothing for 15 minutes: the job and its simulator used under 5 seconds
of CPU, and nothing was written to its DerivedData or result bundle. The
script ends that `xcodebuild`; the queue's wrapper then frees the slot and
shuts the simulator down, and the half-written `.xcresult` is removed. The
job fails, so its owner sees it. Time the Mac spent asleep doesn't count.

**Log:** `~/Developer/Agentic/_ci/auto-clean/auto-clean.log`. One line per
action: what was deleted and for which pull request, what was kept and why,
what is waiting for its pull request, and what has no owner. It also notes
any simulator that disappeared between two passes without this script
deleting it, so a missing simulator can be dated.

**Controls:**

- Dry run only, until removed: `touch ~/Developer/Agentic/_ci/auto-clean/dry-run`
- One pass by hand: `python3 ~/Developer/Agentic/_ci/auto-clean/mac_slot.py auto-clean [--dry-run]`
- State: `... auto-clean --status`. Remove: `... auto-clean --uninstall`
- The script's own checks: `python3 tools/mac_slot.py auto-clean --self-test`
  (runs on Linux too; run it after changing the cleanup).

Threads still clean up after themselves as above. This is the net for what
they leave behind.
