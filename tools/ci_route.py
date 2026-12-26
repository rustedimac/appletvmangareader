#!/usr/bin/env python3
"""Pick where a PR's macOS jobs run: the maintainer's Mac or GitHub's runners.

Every job runs on exactly one side (John, 2026-12-06: GitHub and the Mac
each run different jobs, never the same job on both). Since step 2 of the CI
plan (2026-12-06), the router sends each job to the side where it should
FINISH first, not where fewer jobs wait:

  finish(side) = backlog minutes on that side / its runners
                 + this job's own minutes on that side

The backlog is every queued job's typical minutes, plus half the typical
minutes of every running job (on average it is half done). The typical
minutes come from measured runs (MINUTES below). So a quick job (MangaCore,
3 minutes) goes wherever it starts soonest, and a slow one only goes to
GitHub when the Mac's line is long enough to make up for GitHub's slower
machines. The Mac wins a tie.

Fixed rules on top:
  - The Mac gets jobs only while it's online (John, 2026-12-09: "as long as
    it is up"). A job sent to a sleeping Mac waited up to 24 hours. With the
    repository secret CI_RUNNERS_TOKEN (a fine-grained token with
    Administration: read on this repository; GITHUB_TOKEN can't list
    runners) the router asks GitHub whether a mangareader-mac runner is
    online. Without it, it infers: a Mac job that has waited 10 minutes or
    more while no Mac job runs means the Mac is off. While the Mac is off,
    every job goes to GitHub.
  - PRs never run a full UI suite (2026-12-09): the full suites run in the
    daily run, so the old rule that kept full PR suites on the Mac is gone.
  - GitHub takes jobs past its 5 runners, as long as they finish sooner
    there (2026-12-13). From 2026-12-09 it took one only while a runner
    was free, after 16 jobs queued past the 5 ended "not acquired by
    Runner of type hosted". But a job sent to the Mac can't move later:
    on 2026-12-13 a night's PRs filled GitHub's 5, 29 jobs piled on the
    Mac for up to 5 hours, and GitHub then sat mostly idle. In the 36 hours
    before, no GitHub job was dropped and none waited over 35 minutes to
    start. So the brakes: while the Mac is online, nothing new goes to
    GitHub once one of its jobs has waited HOSTED_STALL_MIN minutes (GitHub
    short of runners), MangaCore never queues past GitHub's 5 (2026-12-14:
    queued MangaCore jobs were dropped after 22-32 minutes on #544, #508,
    #459, #519, #548), and the retry runs a dropped job once more.
  - GitHub first for PR UI jobs (John, 2026-12-21, after the CI write
    audit: each Mac UI job wrote about 7 GB to its internal SSD, mostly
    swap). A PR's tvOS or iOS job goes to GitHub while one of its 5
    runners is free, and the Mac is the overflow, weighed by finish time
    as below. A stalled GitHub or a recent drop sends new jobs to the
    Mac, unless a runner is free and the Mac's line is long. Merges (build only since 2026-12-21) and
    MangaCore keep the Mac first.
  - PR iOS jobs are weighed like the others since 2026-12-07 (the Mac's
    line reached 26 iOS jobs, about 8 hours, while GitHub sat idle; the
    iOS tests now wait longer and retry once on GitHub, PR #368). Set the
    repo variable CI_IOS_ON_GITHUB=off to keep them on the Mac again.

The Mac's runners are its 3 simulator slots (mac_slot.py, John's RAM limit).
Three of its 4 runners take the UI jobs. The fourth is for quick jobs:
MangaCore (John, 2026-12-22) and the build checks of merges to main (1 to 4
minutes each, no simulator), so those don't count in the Mac's line and
always take the Mac while it is online.
GitHub's free plan runs at most 5 macOS jobs at once. GitHub's jobs use the
`xcode-27` image (Xcode 27, iOS/tvOS 27 simulators). See docs/CI.md.

Usage (CI, in "Choose jobs"):
  ci_route.py core=<bool> tvos=<bool> ios=<bool>
      prints core_where=, tvos_where=, ios_where= lines (mac or hosted) for
      $GITHUB_OUTPUT. Needs GITHUB_TOKEN with actions: read,
      GITHUB_REPOSITORY, GITHUB_RUN_ID; CI_RUNNERS_TOKEN is optional.
  ci_route.py --daily
      For the daily full run (.github/workflows/daily.yml): prints
      tvos_side=mac or hosted. The tvOS pieces go to the Mac while it's
      online and its line is at most DAILY_MAC_WAIT_MIN minutes; otherwise
      GitHub takes them. Also prints compat_side=, for the minimum-OS jobs:
      the Mac whenever it's online. The iPhone and iPad pieces always run on
      GitHub.
  ci_route.py --self-test
"""
import datetime
import json
import os
import sys
import urllib.request

# Runners per side: the Mac's 3 simulator slots, which are also its 3 runners
# for UI jobs, and GitHub's free-plan limit of 5 macOS jobs.
MAC_CAP = int(os.environ.get("CI_MAC_CAP", "3"))
HOSTED_CAP = int(os.environ.get("CI_HOSTED_CAP", "5"))
MAC_LABEL = "mangareader-mac"
CORE_LABEL = "mangareader-core"  # the Mac runner kept for quick jobs
IOS_ON_GITHUB = os.environ.get("CI_IOS_ON_GITHUB", "") != "off"

# Typical minutes per job: medians of passing PR jobs, 2026-12-12/13
# (125 runs). The Mac is the M4 Pro MacBook through mac_slot; GitHub is the
# xcode-27 image. (2026-12-06's numbers had iOS smoke at 55 and 74.)
MINUTES = {
    "mac": {"core": 2, "tvos": 24, "ios": 19},
    "hosted": {"core": 5, "tvos": 34, "ios": 34},
}
# Without CI_RUNNERS_TOKEN: a Mac job waiting this long while no Mac job
# runs means the Mac is asleep or away.
OFFLINE_AFTER_MIN = 10
# A GitHub job waiting this long means GitHub is short of runners now:
# new jobs go to the Mac's line while it's online. 20 (was 45): on
# 2026-12-14 GitHub dropped jobs that had waited 22 to 32 minutes past its
# 5 ("cancelled" with no runner: MangaCore on #544, #508, #459, #519, #548).
HOSTED_STALL_MIN = 20
# A GitHub job dropped this recently (it waited and ended "The job was not
# acquired by Runner of type hosted"): new tvOS/iOS jobs go to the Mac's
# line while it's online. On 2026-12-14 GitHub dropped jobs after 15-30
# minutes with only 1-2 of its 5 runners busy (MangaCore, then tvOS on
# #462), and the HOSTED_STALL_MIN brake lets go as soon as the dropped job
# is gone.
DROP_BRAKE_MIN = 60
# After a drop, GitHub still gets a job while one of its 5 runners is free and
# it would finish there this much sooner: 3 drops of 15 minutes, which the
# retry (ci_retry.js) covers. On 2026-12-22 GitHub dropped about every other
# job, so the brake held all day: 25 jobs, 3 hours, on the Mac, none on GitHub.
DROP_COST_MIN = 45
DROPPED = "was not acquired by Runner"
# The daily run sends its tvOS pieces to the Mac only if they'd start within
# this many minutes; a longer line would hold the run past the afternoon.
DAILY_MAC_WAIT_MIN = 45

JOB_NAMES = {  # job name prefix in ci.yml -> kind
    "MangaCore": "core",
    "tvOS": "tvos",
    "iOS": "ios",
}


def finish(side, kind, backlog):
    cap = MAC_CAP if side == "mac" else HOSTED_CAP
    return backlog[side] / cap + MINUTES[side][kind]


def assign(need, backlog, mac_online=True, stalled=False, hosted_full=False, free_hosted=0, build_only=False,
           dropped=False):
    """need: {"core","tvos","ios"} -> bool;
    backlog: {"mac": minutes, "hosted": minutes} of other runs' jobs;
    stalled: a GitHub job has waited HOSTED_STALL_MIN minutes; dropped:
    GitHub dropped a job lately. Either way it only gets one that a free
    runner would finish DROP_COST_MIN sooner than the Mac's line;
    hosted_full: GitHub's 5 runners are all taken (running or waiting).
    MangaCore always runs on the Mac while it is online: it takes 2
    minutes there, and on 2026-12-14 GitHub never gave a runner to 5 of
    its 15 MangaCore jobs ("not acquired by Runner of type hosted", 15-23
    minutes, with as few as 1 of its 5 runners busy). tvOS and iOS are
    GitHub's share. hosted_full is kept for callers and docs.
    free_hosted: GitHub runners free for a PR's UI jobs (0 for merges);
    each tvOS/iOS job takes one before the finish-time weighing.
    build_only: a merge to main, whose jobs only build: the quick runner.
    Returns {"core","tvos","ios"} -> "mac" | "hosted"."""
    backlog = dict(backlog)
    where = {}
    for kind in ("core", "tvos", "ios"):
        if not need.get(kind):
            where[kind] = "mac"
            continue
        if not mac_online:
            side = "hosted"
        elif (kind == "ios" and not IOS_ON_GITHUB) or kind == "core" or build_only:
            side = "mac"
        elif dropped or stalled:
            sooner = finish("hosted", kind, backlog) + DROP_COST_MIN < finish("mac", kind, backlog)
            side = "hosted" if free_hosted > 0 and sooner else "mac"
            free_hosted -= side == "hosted"
        elif free_hosted > 0:
            side = "hosted"
            free_hosted -= 1
        else:
            side = "hosted" if finish("hosted", kind, backlog) < finish("mac", kind, backlog) else "mac"
        where[kind] = side
        backlog[side] += MINUTES[side][kind]
    return where


def _get(path, token=None):
    req = urllib.request.Request(
        f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}",
        headers={"Authorization": f"Bearer {token or os.environ['GITHUB_TOKEN']}",
                 "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def kind_of(name):
    for prefix, kind in JOB_NAMES.items():
        if name.startswith(prefix):
            return kind
    return None


def _minutes_since(stamp, now):
    if not stamp:
        return 0.0
    t = datetime.datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    return (now - t).total_seconds() / 60


def infer_online(mac_jobs, now):
    """mac_jobs: [(status, created_at)] of Mac jobs in other runs. The Mac
    counts as off when a job has waited OFFLINE_AFTER_MIN minutes or more
    and none is running; with no Mac jobs at all it counts as on."""
    if any(st == "in_progress" for st, _ in mac_jobs):
        return True
    return not any(st in ("queued", "waiting") and _minutes_since(c, now) >= OFFLINE_AFTER_MIN
                   for st, c in mac_jobs)


def hosted_stalled(hosted_jobs, now):
    """hosted_jobs: [(status, created_at)] of GitHub macOS jobs in other
    runs. Stalled when one has waited HOSTED_STALL_MIN minutes or more
    (however many run: jobs past the 5 wait their turn on purpose)."""
    return any(st in ("queued", "waiting") and _minutes_since(c, now) >= HOSTED_STALL_MIN
               for st, c in hosted_jobs)


def recently_dropped(drops, now):
    """drops: completed_at of GitHub jobs that ended with no runner (see
    load()). True when one ended within DROP_BRAKE_MIN minutes."""
    return any(_minutes_since(c, now) <= DROP_BRAKE_MIN for c in drops)


def _dropped(j, now):
    """True when j is a GitHub macOS job that ended in the last
    DROP_BRAKE_MIN minutes because no runner took it. Its annotation says
    so; a job cancelled by a newer push has none."""
    labels = j.get("labels") or []
    if j.get("conclusion") != "cancelled" or j.get("runner_name") or \
            not any(l.startswith(("macos", "xcode")) for l in labels) or \
            _minutes_since(j.get("completed_at"), now) > DROP_BRAKE_MIN:
        return False
    try:
        notes = _get(f"check-runs/{j['id']}/annotations?per_page=20")
    except Exception:
        return False
    return any(DROPPED in (a.get("message") or "") for a in notes)


def runners_online(token):
    """True/False from GitHub's runner list (needs Administration: read)."""
    runners = _get("actions/runners?per_page=100", token)["runners"]
    return any(r["status"] == "online" and any(l["name"] == MAC_LABEL for l in r.get("labels", []))
               for r in runners)


def load():
    """({"mac": minutes, "hosted": minutes}, counts, mac_jobs, hosted_jobs,
    drops): the typical minutes of other runs' macOS jobs still waiting,
    plus half for those running (not the quick runner's jobs: no UI
    job waits behind them), (status, created_at) of each Mac and
    GitHub job, and completed_at of GitHub jobs dropped with no runner in
    the last DROP_BRAKE_MIN minutes."""
    me = os.environ.get("GITHUB_RUN_ID", "")
    now = datetime.datetime.now(datetime.timezone.utc)
    runs = set()
    for status in ("in_progress", "queued", "waiting"):
        for r in _get(f"actions/runs?status={status}&per_page=100")["workflow_runs"]:
            if str(r["id"]) != me:
                runs.add(r["id"])
    # Finished runs that may hold a dropped job (it makes the run fail).
    for r in _get("actions/runs?status=failure&per_page=30")["workflow_runs"]:
        if _minutes_since(r.get("updated_at"), now) <= DROP_BRAKE_MIN:
            runs.add(r["id"])
    backlog = {"mac": 0.0, "hosted": 0.0}
    counts = {"mac": 0, "hosted": 0}
    mac_jobs = []
    hosted_jobs = []
    drops = []
    for rid in runs:
        for j in _get(f"actions/runs/{rid}/jobs?per_page=100")["jobs"]:
            if j["status"] == "completed" and _dropped(j, now):
                drops.append(j.get("completed_at"))
            if j["status"] not in ("queued", "in_progress", "waiting"):
                continue
            labels = j.get("labels") or []
            if CORE_LABEL in labels:
                mac_jobs.append((j["status"], j.get("created_at")))
                counts["mac"] += 1
                continue
            if MAC_LABEL in labels:
                side = "mac"
                mac_jobs.append((j["status"], j.get("created_at")))
            elif any(l.startswith(("macos", "xcode")) for l in labels):
                side = "hosted"
                hosted_jobs.append((j["status"], j.get("created_at")))
            else:
                continue
            kind = kind_of(j.get("name", "")) or "tvos"
            share = 0.5 if j["status"] == "in_progress" else 1.0
            backlog[side] += MINUTES[side][kind] * share
            counts[side] += 1
    return backlog, counts, mac_jobs, hosted_jobs, drops


def self_test():
    global IOS_ON_GITHUB
    keep = IOS_ON_GITHUB
    cases = [
        # need, mac minutes, hosted minutes, iOS allowed on GitHub -> want
        # Nothing waiting: everything on the Mac (it is faster).
        (dict(core=True, tvos=True, ios=True), 0, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # A short Mac line (75 min / 3 slots = 25 min wait): tvOS goes to
        # an idle GitHub (34 < 25 + 24); MangaCore stays on the Mac (always,
        # while it's online).
        (dict(core=True, tvos=True, ios=False), 75, 0, False, dict(core="mac", tvos="hosted", ios="mac")),
        # GitHub busy too (370 min / 5 = 74 min wait): the Mac's 25-minute
        # wait is shorter.
        (dict(core=False, tvos=True, ios=False), 75, 370, False, dict(core="mac", tvos="mac", ios="mac")),
        # PR iOS stays on the Mac however long its line, until step 3.
        (dict(core=False, tvos=False, ios=True), 2000, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # ...and with CI_IOS_ON_GITHUB=on, a long Mac line sends it to GitHub.
        (dict(core=False, tvos=False, ios=True), 2000, 0, True, dict(core="mac", tvos="mac", ios="hosted")),
        # With it on and a short Mac line, the Mac still wins (10 + 19 < 34).
        (dict(core=False, tvos=False, ios=True), 30, 0, True, dict(core="mac", tvos="mac", ios="mac")),
        # A job added to one side counts for the next: tvOS takes GitHub's
        # room; MangaCore stays on the Mac.
        (dict(core=True, tvos=True, ios=False), 300, 120, False, dict(core="mac", tvos="hosted", ios="mac")),
        # A short wait on the Mac still beats GitHub (3/3 + 2 = 3 < 0/5 + 5).
        (dict(core=True, tvos=False, ios=False), 3, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # Jobs not needed report "mac" (they are skipped anyway).
        (dict(), 0, 0, False, dict(core="mac", tvos="mac", ios="mac")),
    ]
    bad = 0
    # GitHub first (2026-12-21): with free GitHub runners a PR's UI jobs go
    # there even with an empty Mac line; MangaCore stays on the Mac; one
    # free runner takes one job and the other is weighed; with a short Mac
    # line a stall keeps them on the Mac, and so does CI_IOS_ON_GITHUB=off.
    first = [
        # need, free, stalled, iOS on GitHub -> want
        (dict(core=True, tvos=True, ios=True), 5, False, True, dict(core="mac", tvos="hosted", ios="hosted")),
        (dict(core=False, tvos=True, ios=True), 1, False, True, dict(core="mac", tvos="hosted", ios="mac")),
        (dict(core=False, tvos=True, ios=True), 5, True, True, dict(core="mac", tvos="mac", ios="mac")),
        (dict(core=False, tvos=True, ios=True), 5, False, False, dict(core="mac", tvos="hosted", ios="mac")),
    ]
    # After a drop (2026-12-22): a 3-hour Mac line (585 min) still uses
    # GitHub's free runners, one job each; a short line or no free runner
    # keeps jobs on the Mac; a stall counts the same; MangaCore never moves.
    ui = dict(core=True, tvos=True, ios=True)
    after_drop = [
        # Mac minutes, free, stalled -> want
        (585, 4, False, dict(core="mac", tvos="hosted", ios="hosted")),
        (585, 1, False, dict(core="mac", tvos="hosted", ios="mac")),
        (150, 4, False, dict(core="mac", tvos="mac", ios="mac")),
        (585, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        (585, 4, True, dict(core="mac", tvos="hosted", ios="hosted")),
        (585, 0, True, dict(core="mac", tvos="mac", ios="mac")),
    ]
    for mac, free, stalled, want in after_drop:
        IOS_ON_GITHUB = True
        got = assign(ui, {"mac": mac, "hosted": 17}, stalled=stalled, free_hosted=free, dropped=True)
        if got != want:
            bad += 1
            print(f"FAIL after a drop, mac={mac} free={free} stalled={stalled}: got {got}, want {want}", file=sys.stderr)
    for need, free, stalled, ios_gh, want in first:
        IOS_ON_GITHUB = ios_gh
        got = assign(need, {"mac": 0, "hosted": 0}, stalled=stalled, free_hosted=free)
        if got != want:
            bad += 1
            print(f"FAIL GitHub first {need} free={free} stalled={stalled}: got {got}, want {want}", file=sys.stderr)
    IOS_ON_GITHUB = keep
    # A merge only builds: the quick runner, however long the UI line, and
    # GitHub while the Mac is off.
    every = dict(core=True, tvos=True, ios=True)
    for online, side in ((True, "mac"), (False, "hosted")):
        got = assign(every, {"mac": 2000, "hosted": 0}, mac_online=online, build_only=True)
        if got != dict.fromkeys(every, side):
            bad += 1
            print(f"FAIL merge build, Mac online={online}: got {got}, want {side}", file=sys.stderr)
    # The Mac off: every job on GitHub, however short the Mac's line.
    got = assign(dict(core=True, tvos=True, ios=True), {"mac": 0, "hosted": 2000}, mac_online=False)
    if got != dict(core="hosted", tvos="hosted", ios="hosted"):
        bad += 1
        print(f"FAIL Mac offline: got {got}", file=sys.stderr)
    # Busy GitHub: jobs queue past its 5 whenever they'd finish sooner there.
    full_cases = [
        # need, mac minutes, hosted minutes, Mac online -> want
        # 5 iOS jobs running on GitHub (85 min): MangaCore would finish
        # sooner there by minutes (17 + 5 < 25 + 2) but stays on the Mac;
        # tvOS stays too.
        (dict(core=True, tvos=True, ios=False), 75, 85, True, dict(core="mac", tvos="mac", ios="mac")),
        # 2026-12-13: a 5-hour Mac line (1000 min) and GitHub nearly idle:
        # tvOS and iOS go to GitHub, though that queues past its 5;
        # MangaCore (2 min) still takes the Mac.
        (dict(core=True, tvos=True, ios=True), 1000, 40, True, dict(core="mac", tvos="hosted", ios="hosted")),
        # Mac off: GitHub anyway (the retry catches a drop).
        (dict(core=True, tvos=True, ios=True), 0, 400, False, dict(core="hosted", tvos="hosted", ios="hosted")),
    ]
    stall_now = datetime.datetime(2026, 12, 9, 12, 0, tzinfo=datetime.timezone.utc)
    stall_cases = [
        ([], False),                                                         # GitHub idle
        ([("in_progress", "2026-12-09T11:00:00Z")] * 2, False),             # 2 running: room
        ([("queued", "2026-12-09T11:45:00Z")], False),                      # waiting 15 min: normal
        ([("queued", "2026-12-09T11:35:00Z")], True),                       # 25 min: GitHub drops these
        ([("in_progress", "2026-12-09T11:00:00Z")] * 5, False),             # all 5 taken: jobs queue
        ([("in_progress", "2026-12-09T11:00:00Z"), ("queued", "2026-12-09T11:10:00Z")], True),  # 50 min: short
    ]
    drop_now = datetime.datetime(2026, 12, 14, 21, 0, tzinfo=datetime.timezone.utc)
    drop_cases = [
        ([], False),
        (["2026-12-14T20:32:52Z"], True),    # #462's tvOS, 27 min ago
        (["2026-12-14T19:30:00Z"], False),   # 90 min ago: GitHub again
    ]
    for drops, want in drop_cases:
        if recently_dropped(drops, drop_now) != want:
            bad += 1
            print(f"FAIL recently_dropped({drops}): want {want}", file=sys.stderr)
    j = {"conclusion": "cancelled", "runner_name": "x", "labels": ["xcode-27"], "completed_at": "2026-12-14T20:32:52Z"}
    if _dropped(j, drop_now):  # had a runner: not a drop (no API call made)
        bad += 1
        print("FAIL a job that had a runner counted as dropped", file=sys.stderr)
    if _dropped(dict(j, runner_name="", labels=["self-hosted", MAC_LABEL]), drop_now):
        bad += 1
        print("FAIL a Mac job counted as a GitHub drop", file=sys.stderr)
    for jobs, want in stall_cases:
        if hosted_stalled(jobs, stall_now) != want:
            bad += 1
            print(f"FAIL hosted_stalled({jobs}): want {want}", file=sys.stderr)
    # GitHub's 5 taken: MangaCore stays on the Mac while it's online; UI
    # jobs may still queue there; with the Mac off, GitHub anyway.
    if assign(dict(core=True, tvos=True), {"mac": 1000, "hosted": 40}, hosted_full=True) != dict(core="mac", tvos="hosted", ios="mac"):
        bad += 1
        print("FAIL GitHub full should keep MangaCore on the Mac", file=sys.stderr)
    if assign(dict(core=True), {"mac": 0, "hosted": 40}, mac_online=False, hosted_full=True)["core"] != "hosted":
        bad += 1
        print("FAIL Mac off: MangaCore on GitHub even when full", file=sys.stderr)
    # Stalled with room on paper: still the Mac while it's online.
    if assign(dict(core=True), {"mac": 300, "hosted": 0}, stalled=True)["core"] != "mac":
        bad += 1
        print("FAIL stalled GitHub should send MangaCore to the Mac", file=sys.stderr)
    for need, mac, hosted, online, want in full_cases:
        got = assign(need, {"mac": mac, "hosted": hosted}, mac_online=online)
        if got != want:
            bad += 1
            print(f"FAIL GitHub busy ({hosted} min), Mac online={online}: got {got}, want {want}", file=sys.stderr)
    now = datetime.datetime(2026, 12, 9, 12, 0, tzinfo=datetime.timezone.utc)
    online_cases = [
        ([], True),                                                # nothing to go by: on
        ([("queued", "2026-12-09T11:55:00Z")], True),              # waiting 5 min: on
        ([("queued", "2026-12-09T11:45:00Z")], False),             # waiting 15 min, none running: off
        ([("queued", "2026-12-09T11:00:00Z"), ("in_progress", "2026-12-09T11:30:00Z")], True),  # busy, not off
    ]
    daily_cases = [
        ({"mac": 0, "hosted": 0}, True, "mac"),         # idle Mac: the Mac
        ({"mac": 135, "hosted": 0}, True, "mac"),       # 45-minute line: still the Mac
        ({"mac": 300, "hosted": 0}, True, "hosted"),    # 100-minute line: GitHub
        ({"mac": 0, "hosted": 0}, False, "hosted"),     # Mac off: GitHub
    ]
    for backlog, online, want in daily_cases:
        if daily_side(backlog, online) != want:
            bad += 1
            print(f"FAIL daily_side({backlog}, online={online}): want {want}", file=sys.stderr)
    for jobs, want in online_cases:
        if infer_online(jobs, now) != want:
            bad += 1
            print(f"FAIL infer_online({jobs}): want {want}", file=sys.stderr)
    for need, mac, hosted, ios_gh, want in cases:
        IOS_ON_GITHUB = ios_gh
        got = assign(need, {"mac": mac, "hosted": hosted})
        if got != want:
            bad += 1
            print(f"FAIL {need} mac={mac} hosted={hosted} ios_on_github={ios_gh}: got {got}, want {want}", file=sys.stderr)
    IOS_ON_GITHUB = keep
    if kind_of("MangaCore unit tests") != "core" or kind_of("tvOS app build and UI tests") != "tvos" \
            or kind_of("iOS app build and smoke tests") != "ios":
        bad += 1
        print("FAIL job names in ci.yml no longer match JOB_NAMES", file=sys.stderr)
    total = len(cases) + len(online_cases) + len(daily_cases) + len(full_cases) + len(stall_cases) + len(drop_cases) + len(first) + len(after_drop) + 8
    print(f"{total - bad}/{total} cases pass", file=sys.stderr)
    return 1 if bad else 0


def mac_state():
    """(backlog, counts, online, how, brake): other runs' macOS jobs,
    whether the Mac is online and what holds GitHub back ("stalled",
    "dropped" or ""), as main() and --daily need them."""
    try:
        backlog, counts, mac_jobs, hosted_jobs, drops = load()
    except Exception as e:  # API trouble: GitHub, which is always there
        print(f"Couldn't count running jobs ({e}); everything on GitHub", file=sys.stderr)
        backlog, counts, mac_jobs, hosted_jobs, drops = {"mac": 10 ** 6, "hosted": 0}, {"mac": 0, "hosted": 0}, [], [], []
    online, how = None, ""
    token = os.environ.get("CI_RUNNERS_TOKEN", "")
    if token:
        try:
            online, how = runners_online(token), "runner list"
        except Exception as e:
            print(f"Couldn't read the runner list ({e}); inferring from jobs", file=sys.stderr)
    if online is None:
        online = infer_online(mac_jobs, datetime.datetime.now(datetime.timezone.utc))
        how = f"inferred from Mac jobs (one waiting {OFFLINE_AFTER_MIN}+ min with none running = off)"
    print(f"Mac {'online' if online else 'OFF, everything on GitHub'} ({how})", file=sys.stderr)
    print(f"Waiting or running: Mac {counts['mac']} jobs (~{backlog['mac'] / MAC_CAP:.0f} min line), "
          f"GitHub {counts['hosted']} jobs (~{backlog['hosted'] / HOSTED_CAP:.0f} min line)", file=sys.stderr)
    now = datetime.datetime.now(datetime.timezone.utc)
    brake = ""
    if hosted_stalled(hosted_jobs, now):
        brake = "stalled"
        print(f"GitHub short of runners (a job waiting {HOSTED_STALL_MIN}+ min): "
              f"{f'it only gets jobs that save {DROP_COST_MIN}+ min' if online else 'Mac off, GitHub anyway'}", file=sys.stderr)
    elif recently_dropped(drops, now):
        brake = "dropped"
        print(f"GitHub dropped a job with no runner in the last {DROP_BRAKE_MIN} min: "
              f"{f'it only gets jobs that save {DROP_COST_MIN}+ min' if online else 'Mac off, GitHub anyway'}", file=sys.stderr)
    return backlog, counts, online, how, brake


def daily_side(backlog, online):
    """Where the daily run's tvOS pieces go: "mac" or "hosted"."""
    return "mac" if online and backlog["mac"] / MAC_CAP <= DAILY_MAC_WAIT_MIN else "hosted"


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    if sys.argv[1:] == ["--daily"]:
        backlog, _, online, _, _ = mac_state()
        side = daily_side(backlog, online)
        print(f"Daily tvOS pieces: {'the Mac' if side == 'mac' else 'GitHub'} "
              f"(Mac line limit {DAILY_MAC_WAIT_MIN} min)", file=sys.stderr)
        print(f"tvos_side={side}")
        # Both minimum-OS jobs, however long the line (docs/CI.md).
        print(f"compat_side={'mac' if online else 'hosted'}")
        return 0
    need = {}
    for a in sys.argv[1:]:
        k, _, v = a.partition("=")
        need[k] = v == "true"
    backlog, counts, online, _, brake = mac_state()
    hosted_full = counts["hosted"] >= HOSTED_CAP
    if hosted_full and online:
        print(f"GitHub's {HOSTED_CAP} runners taken: MangaCore stays on the Mac", file=sys.stderr)
    # GitHub first for a PR's UI jobs while it has free runners (docstring).
    free = max(HOSTED_CAP - counts["hosted"], 0) if os.environ.get("GITHUB_EVENT_NAME") == "pull_request" else 0
    where = assign(need, backlog, mac_online=online, stalled=brake == "stalled", hosted_full=hosted_full, free_hosted=free,
                   build_only=os.environ.get("GITHUB_EVENT_NAME") == "push", dropped=brake == "dropped")
    if free:
        print(f"GitHub first: {free} of its {HOSTED_CAP} runners free", file=sys.stderr)
    print(f"iOS on GitHub {'allowed' if IOS_ON_GITHUB else 'off'}", file=sys.stderr)
    for job in ("core", "tvos", "ios"):
        print(f"{job}_where={where[job]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
