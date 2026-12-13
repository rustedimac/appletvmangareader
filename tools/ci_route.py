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
  - GitHub gets a job only while it has a free runner (2026-12-09): a job
    queued past GitHub's 5 macOS runners can sit for up to hours and then
    end "not acquired by Runner of type hosted" (16 jobs on 2026-12-09,
    after waits of 15 minutes to 4 hours), while the Mac's queue always
    holds. So while the Mac is online, a job that would go to GitHub goes
    to the Mac's line when GitHub's 5 are taken by other runs' jobs or this
    run's earlier ones, or when a GitHub job has already waited
    HOSTED_STALL_MIN minutes (GitHub is short of runners even below 5).
  - PR iOS jobs are weighed like the others since 2026-12-07 (the Mac's
    line reached 26 iOS jobs, about 8 hours, while GitHub sat idle; the
    iOS tests now wait longer and retry once on GitHub, PR #368). Set the
    repo variable CI_IOS_ON_GITHUB=off to keep them on the Mac again.

The Mac's runners are its 3 simulator slots (mac_slot.py, John's RAM limit);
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
      GitHub takes them. The iPhone and iPad pieces always run on GitHub.
  ci_route.py --self-test
"""
import datetime
import json
import os
import sys
import urllib.request

# Runners per side: the Mac's simulator slots (MangaCore needs no slot, but
# shares the Mac's 4 runners; 3 keeps the estimate honest) and GitHub's
# free-plan limit of 5 macOS jobs.
MAC_CAP = int(os.environ.get("CI_MAC_CAP", "3"))
HOSTED_CAP = int(os.environ.get("CI_HOSTED_CAP", "5"))
MAC_LABEL = "mangareader-mac"
IOS_ON_GITHUB = os.environ.get("CI_IOS_ON_GITHUB", "") != "off"

# Typical minutes per job, from runs on 2026-12-06 (CI plan): the Mac is the
# M4 Pro MacBook through mac_slot; GitHub is the xcode-27 image.
MINUTES = {
    "mac": {"core": 2, "tvos": 25, "ios": 55},
    "hosted": {"core": 3, "tvos": 26, "ios": 74},
}
# Without CI_RUNNERS_TOKEN: a Mac job waiting this long while no Mac job
# runs means the Mac is asleep or away.
OFFLINE_AFTER_MIN = 10
# A GitHub job waiting this long means GitHub is short of runners now:
# new jobs go to the Mac's line while it's online.
HOSTED_STALL_MIN = 10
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


def assign(need, backlog, mac_online=True, hosted_jobs=0, stalled=False):
    """need: {"core","tvos","ios"} -> bool;
    backlog: {"mac": minutes, "hosted": minutes} of other runs' jobs;
    hosted_jobs: how many of those are on GitHub (waiting or running);
    stalled: a GitHub job has waited HOSTED_STALL_MIN minutes.
    Returns {"core","tvos","ios"} -> "mac" | "hosted"."""
    backlog = dict(backlog)
    hosted_free = 0 if stalled else HOSTED_CAP - hosted_jobs
    where = {}
    for kind in ("core", "tvos", "ios"):
        if not need.get(kind):
            where[kind] = "mac"
            continue
        if not mac_online:
            side = "hosted"
        elif kind == "ios" and not IOS_ON_GITHUB:
            side = "mac"
        else:
            side = "hosted" if finish("hosted", kind, backlog) < finish("mac", kind, backlog) else "mac"
        where[kind] = side
        backlog[side] += MINUTES[side][kind]
    if mac_online:
        # GitHub's free runners go to the longest jobs first; the rest wait
        # in the Mac's line (a queued GitHub job can be dropped). One that
        # takes the iOS smoke job (55 Mac minutes) frees far more of the
        # Mac's line than one that takes MangaCore (2): handing them out
        # MangaCore first sent every iOS job to the Mac, and on 2026-12-13
        # 18 PR runs waited there up to 4 hours while GitHub's line was 8
        # minutes.
        for kind in ("ios", "tvos", "core"):
            if where[kind] == "hosted":
                if hosted_free > 0:
                    hosted_free -= 1
                else:
                    where[kind] = "mac"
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


def hosted_full(hosted_jobs, now):
    """hosted_jobs: [(status, created_at)] of GitHub macOS jobs in other
    runs. Full when HOSTED_CAP of them wait or run, or one has waited
    HOSTED_STALL_MIN minutes or more."""
    if len(hosted_jobs) >= HOSTED_CAP:
        return True
    return any(st in ("queued", "waiting") and _minutes_since(c, now) >= HOSTED_STALL_MIN
               for st, c in hosted_jobs)


def runners_online(token):
    """True/False from GitHub's runner list (needs Administration: read)."""
    runners = _get("actions/runners?per_page=100", token)["runners"]
    return any(r["status"] == "online" and any(l["name"] == MAC_LABEL for l in r.get("labels", []))
               for r in runners)


def load():
    """({"mac": minutes, "hosted": minutes}, counts, mac_jobs, hosted_jobs):
    the typical minutes of other runs' macOS jobs still waiting, plus half
    for those running, and (status, created_at) of each Mac and GitHub job."""
    me = os.environ.get("GITHUB_RUN_ID", "")
    runs = set()
    for status in ("in_progress", "queued", "waiting"):
        for r in _get(f"actions/runs?status={status}&per_page=100")["workflow_runs"]:
            if str(r["id"]) != me:
                runs.add(r["id"])
    backlog = {"mac": 0.0, "hosted": 0.0}
    counts = {"mac": 0, "hosted": 0}
    mac_jobs = []
    hosted_jobs = []
    for rid in runs:
        for j in _get(f"actions/runs/{rid}/jobs?per_page=100")["jobs"]:
            if j["status"] not in ("queued", "in_progress", "waiting"):
                continue
            labels = j.get("labels") or []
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
    return backlog, counts, mac_jobs, hosted_jobs


def self_test():
    global IOS_ON_GITHUB
    keep = IOS_ON_GITHUB
    cases = [
        # need, mac minutes, hosted minutes, iOS allowed on GitHub -> want
        # Nothing waiting: everything on the Mac (it is faster).
        (dict(core=True, tvos=True, ios=True), 0, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # A short Mac line (3 tvOS smoke jobs = 75 min / 3 slots = 25 min
        # wait): MangaCore goes to an idle GitHub, tvOS too (26 < 25 + 25).
        (dict(core=True, tvos=True, ios=False), 75, 0, False, dict(core="hosted", tvos="hosted", ios="mac")),
        # GitHub busy too (5 iOS smoke jobs = 370 min / 5 = 74 min wait):
        # the Mac's 25-minute wait is shorter.
        (dict(core=False, tvos=True, ios=False), 75, 370, False, dict(core="mac", tvos="mac", ios="mac")),
        # PR iOS stays on the Mac however long its line, until step 3.
        (dict(core=False, tvos=False, ios=True), 2000, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # ...and with CI_IOS_ON_GITHUB=on, a long Mac line sends it to GitHub.
        (dict(core=False, tvos=False, ios=True), 2000, 0, True, dict(core="mac", tvos="mac", ios="hosted")),
        # With it on and a short Mac line, the Mac still wins (55 < 74).
        (dict(core=False, tvos=False, ios=True), 30, 0, True, dict(core="mac", tvos="mac", ios="mac")),
        # A job added to one side counts for the next: tvOS takes GitHub's
        # room, so MangaCore (decided first) and tvOS split sensibly.
        (dict(core=True, tvos=True, ios=False), 300, 120, False, dict(core="hosted", tvos="hosted", ios="mac")),
        # Tie: the Mac. (Mac 3/3 + 2 = 3; GitHub 0/5 + 3 = 3.)
        (dict(core=True, tvos=False, ios=False), 3, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # Jobs not needed report "mac" (they are skipped anyway).
        (dict(), 0, 0, False, dict(core="mac", tvos="mac", ios="mac")),
    ]
    bad = 0
    # The Mac off: every job on GitHub, however short the Mac's line.
    got = assign(dict(core=True, tvos=True, ios=True), {"mac": 0, "hosted": 2000}, mac_online=False)
    if got != dict(core="hosted", tvos="hosted", ios="hosted"):
        bad += 1
        print(f"FAIL Mac offline: got {got}", file=sys.stderr)
    # GitHub's 5 runners taken: what would go there waits in the Mac's line.
    full_cases = [
        # need, mac minutes, hosted minutes, GitHub jobs, Mac online -> want
        (dict(core=True, tvos=True, ios=False), 75, 0, 5, True, dict(core="mac", tvos="mac", ios="mac")),
        # One free: the longest job (tvOS) takes it, MangaCore waits.
        (dict(core=True, tvos=True, ios=False), 75, 0, 4, True, dict(core="mac", tvos="hosted", ios="mac")),
        # 2026-12-13: a long Mac line (370 min) and 2 of GitHub's 5 free. iOS
        # and tvOS take them; MangaCore, the shortest, waits on the Mac.
        (dict(core=True, tvos=True, ios=True), 1110, 40, 3, True, dict(core="mac", tvos="hosted", ios="hosted")),
        # Mac off: GitHub anyway, full or not (the retry catches a drop).
        (dict(core=True, tvos=True, ios=True), 0, 400, 5, False, dict(core="hosted", tvos="hosted", ios="hosted")),
    ]
    stall_now = datetime.datetime(2026, 12, 9, 12, 0, tzinfo=datetime.timezone.utc)
    stall_cases = [
        ([], False),                                                         # GitHub idle
        ([("in_progress", "2026-12-09T11:00:00Z")] * 2, False),             # 2 running: room
        ([("queued", "2026-12-09T11:55:00Z")], False),                      # waiting 5 min: normal
        ([("in_progress", "2026-12-09T11:00:00Z"), ("queued", "2026-12-09T11:45:00Z")], True),  # 15 min: short
        ([("in_progress", "2026-12-09T11:00:00Z")] * 5, True),              # all 5 taken
    ]
    for jobs, want in stall_cases:
        if hosted_full(jobs, stall_now) != want:
            bad += 1
            print(f"FAIL hosted_full({jobs}): want {want}", file=sys.stderr)
    # Stalled with room on paper: still the Mac while it's online.
    if assign(dict(core=True), {"mac": 300, "hosted": 0}, hosted_jobs=1, stalled=True)["core"] != "mac":
        bad += 1
        print("FAIL stalled GitHub should send MangaCore to the Mac", file=sys.stderr)
    for need, mac, hosted, n, online, want in full_cases:
        got = assign(need, {"mac": mac, "hosted": hosted}, mac_online=online, hosted_jobs=n)
        if got != want:
            bad += 1
            print(f"FAIL GitHub {n}/{HOSTED_CAP} busy, Mac online={online}: got {got}, want {want}", file=sys.stderr)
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
    total = len(cases) + len(online_cases) + len(daily_cases) + len(full_cases) + len(stall_cases) + 2
    print(f"{total - bad}/{total} cases pass", file=sys.stderr)
    return 1 if bad else 0


def mac_state():
    """(backlog, counts, online, how, stalled): other runs' macOS jobs,
    whether the Mac is online and whether GitHub is full, as main() and
    --daily need them."""
    try:
        backlog, counts, mac_jobs, hosted_jobs = load()
    except Exception as e:  # API trouble: GitHub, which is always there
        print(f"Couldn't count running jobs ({e}); everything on GitHub", file=sys.stderr)
        backlog, counts, mac_jobs, hosted_jobs = {"mac": 10 ** 6, "hosted": 0}, {"mac": 0, "hosted": 0}, [], []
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
    stalled = hosted_full(hosted_jobs, datetime.datetime.now(datetime.timezone.utc))
    if stalled:
        print(f"GitHub full ({HOSTED_CAP} jobs, or one waiting {HOSTED_STALL_MIN}+ min): "
              f"{'new jobs join the Mac line' if online else 'Mac off, GitHub anyway'}", file=sys.stderr)
    return backlog, counts, online, how, stalled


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
        return 0
    need = {}
    for a in sys.argv[1:]:
        k, _, v = a.partition("=")
        need[k] = v == "true"
    backlog, counts, online, _, stalled = mac_state()
    where = assign(need, backlog, mac_online=online, hosted_jobs=counts["hosted"], stalled=stalled)
    print(f"iOS on GitHub {'allowed' if IOS_ON_GITHUB else 'off'}", file=sys.stderr)
    for job in ("core", "tvos", "ios"):
        print(f"{job}_where={where[job]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
