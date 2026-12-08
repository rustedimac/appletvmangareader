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
  - A UI job running its full suite (the PR changes project.yml or test
    helpers; tools/select_ui_tests.py) always goes to the Mac: on GitHub's
    slower VMs the full tvOS suite ran past the 3-hour job limit (PR #270,
    2026-12-04); on the Mac it takes about 25 minutes. Pass tvos_full=true /
    ios_full=true.
  - PR iOS jobs are weighed like the others since 2026-12-07 (the Mac's
    line reached 26 iOS jobs, about 8 hours, while GitHub sat idle; the
    iOS tests now wait longer and retry once on GitHub, PR #368). Set the
    repo variable CI_IOS_ON_GITHUB=off to keep them on the Mac again.

The Mac's runners are its 3 simulator slots (mac_slot.py, John's RAM limit);
GitHub's free plan runs at most 5 macOS jobs at once. GitHub's jobs use the
`xcode-27` image (Xcode 27, iOS/tvOS 27 simulators). See docs/CI.md.

Usage (CI, in "Choose jobs"):
  ci_route.py core=<bool> tvos=<bool> ios=<bool> [tvos_full=..] [ios_full=..]
      prints core_where=, tvos_where=, ios_where= lines (mac or hosted) for
      $GITHUB_OUTPUT. Needs GITHUB_TOKEN with actions: read,
      GITHUB_REPOSITORY, GITHUB_RUN_ID.
  ci_route.py --self-test
"""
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
JOB_NAMES = {  # job name prefix in ci.yml -> kind
    "MangaCore": "core",
    "tvOS": "tvos",
    "iOS": "ios",
}


def finish(side, kind, backlog):
    cap = MAC_CAP if side == "mac" else HOSTED_CAP
    return backlog[side] / cap + MINUTES[side][kind]


def assign(need, backlog):
    """need: {"core","tvos","ios", "tvos_full", "ios_full"} -> bool;
    backlog: {"mac": minutes, "hosted": minutes} of other runs' jobs.
    Returns {"core","tvos","ios"} -> "mac" | "hosted"."""
    backlog = dict(backlog)
    where = {}
    for kind in ("core", "tvos", "ios"):
        if not need.get(kind):
            where[kind] = "mac"
            continue
        if need.get(kind + "_full") or (kind == "ios" and not IOS_ON_GITHUB):
            side = "mac"
        else:
            side = "hosted" if finish("hosted", kind, backlog) < finish("mac", kind, backlog) else "mac"
        where[kind] = side
        backlog[side] += MINUTES[side][kind]
    return where


def _get(path):
    req = urllib.request.Request(
        f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}",
        headers={"Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
                 "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def kind_of(name):
    for prefix, kind in JOB_NAMES.items():
        if name.startswith(prefix):
            return kind
    return None


def load():
    """{"mac": minutes, "hosted": minutes}: the typical minutes of other
    runs' macOS jobs still waiting, plus half for those running."""
    me = os.environ.get("GITHUB_RUN_ID", "")
    runs = set()
    for status in ("in_progress", "queued", "waiting"):
        for r in _get(f"actions/runs?status={status}&per_page=100")["workflow_runs"]:
            if str(r["id"]) != me:
                runs.add(r["id"])
    backlog = {"mac": 0.0, "hosted": 0.0}
    counts = {"mac": 0, "hosted": 0}
    for rid in runs:
        for j in _get(f"actions/runs/{rid}/jobs?per_page=100")["jobs"]:
            if j["status"] not in ("queued", "in_progress", "waiting"):
                continue
            labels = j.get("labels") or []
            if MAC_LABEL in labels:
                side = "mac"
            elif any(l.startswith(("macos", "xcode")) for l in labels):
                side = "hosted"
            else:
                continue
            kind = kind_of(j.get("name", "")) or "tvos"
            share = 0.5 if j["status"] == "in_progress" else 1.0
            backlog[side] += MINUTES[side][kind] * share
            counts[side] += 1
    return backlog, counts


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
        # Full suites stay on the Mac however long its line is.
        (dict(core=False, tvos=True, ios=False, tvos_full=True), 2000, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # A job added to one side counts for the next: tvOS takes GitHub's
        # room, so MangaCore (decided first) and tvOS split sensibly.
        (dict(core=True, tvos=True, ios=False), 300, 120, False, dict(core="hosted", tvos="hosted", ios="mac")),
        # Tie: the Mac. (Mac 3/3 + 2 = 3; GitHub 0/5 + 3 = 3.)
        (dict(core=True, tvos=False, ios=False), 3, 0, False, dict(core="mac", tvos="mac", ios="mac")),
        # Jobs not needed report "mac" (they are skipped anyway).
        (dict(), 0, 0, False, dict(core="mac", tvos="mac", ios="mac")),
    ]
    bad = 0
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
    print(f"{len(cases) - bad}/{len(cases)} cases pass", file=sys.stderr)
    return 1 if bad else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    need = {}
    for a in sys.argv[1:]:
        k, _, v = a.partition("=")
        need[k] = v == "true"
    try:
        backlog, counts = load()
    except Exception as e:  # API trouble: keep everything on the Mac
        print(f"Couldn't count running jobs ({e}); everything on the Mac", file=sys.stderr)
        backlog, counts = {"mac": 0, "hosted": 10 ** 6}, {"mac": 0, "hosted": 0}
    where = assign(need, backlog)
    print(f"Waiting or running: Mac {counts['mac']} jobs (~{backlog['mac'] / MAC_CAP:.0f} min line), "
          f"GitHub {counts['hosted']} jobs (~{backlog['hosted'] / HOSTED_CAP:.0f} min line); "
          f"iOS on GitHub {'allowed' if IOS_ON_GITHUB else 'off'}", file=sys.stderr)
    for job in ("core", "tvos", "ios"):
        print(f"{job}_where={where[job]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
