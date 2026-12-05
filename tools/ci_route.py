#!/usr/bin/env python3
"""Pick where a PR's macOS jobs run: the maintainer's Mac or GitHub's runners.

John (2026-12-04): "offloading CI works on mine, so we could run 3~4 on mine
and 2~3 on github simultaneously". So each PR run looks at what is already
running or waiting, and fills the Mac first, then GitHub's hosted runners:

  - MangaCore unit tests (plain `swift test`, no simulator) go to GitHub
    whenever it has room, so they never take a Mac runner.
  - The tvOS and iOS UI jobs go to the Mac while fewer than MAC_CAP Mac jobs
    are running or waiting, else to GitHub while fewer than HOSTED_CAP
    hosted macOS jobs are.
  - A UI job running its full suite (the PR changes project.yml or test
    helpers; tools/select_ui_tests.py) always goes to the Mac: on GitHub's
    slower VMs the full tvOS suite ran past the 3-hour job limit (PR #270,
    2026-12-04: 247 tests passed, then cancelled), on the Mac it takes about
    25 minutes. Pass tvos_full=true / ios_full=true.
  - When both are full, a job joins the shorter line: the side with fewer
    jobs per runner (waiting + running, divided by its cap), the Mac on a
    tie. GitHub queues jobs over its limit itself, so a long Mac line spills
    over to GitHub instead of growing (2026-12-04: 89 jobs waited for the
    Mac while GitHub sat idle).

GitHub's jobs use the `xcode-27` image (Xcode 27, iOS/tvOS 27 simulators),
so they test the same OS generation as the Mac. See docs/CI.md.

Usage (CI, in "Choose jobs"):
  ci_route.py core=<bool> tvos=<bool> ios=<bool>   prints core_where=,
      tvos_where=, ios_where= lines (mac or hosted) for $GITHUB_OUTPUT.
      Needs GITHUB_TOKEN with actions: read, GITHUB_REPOSITORY, GITHUB_RUN_ID.
  ci_route.py --self-test
"""
import json
import os
import sys
import urllib.request

MAC_CAP = int(os.environ.get("CI_MAC_CAP", "4"))        # four Mac runners
# GitHub's free plan runs at most 5 macOS jobs at once per account.
HOSTED_CAP = int(os.environ.get("CI_HOSTED_CAP", "5"))
MAC_LABEL = "mangareader-mac"


def _shorter(mac, hosted):
    """Both sides full: the line with fewer jobs per runner (Mac on a tie)."""
    return "hosted" if (hosted + 1) * MAC_CAP < (mac + 1) * HOSTED_CAP else "mac"


def assign(need, mac, hosted):
    """need: {"core","tvos","ios"} -> bool; mac/hosted: jobs already running
    or waiting there. Returns {"core","tvos","ios"} -> "mac" | "hosted"."""
    where = {}
    # Unit tests: GitHub when it has room (no simulator, about 5 minutes).
    if need.get("core"):
        if hosted < HOSTED_CAP or mac >= MAC_CAP and _shorter(mac, hosted) == "hosted":
            where["core"], hosted = "hosted", hosted + 1
        else:
            where["core"], mac = "mac", mac + 1
    for job in ("tvos", "ios"):
        if not need.get(job):
            continue
        if need.get(job + "_full") or mac < MAC_CAP:
            where[job], mac = "mac", mac + 1
        elif hosted < HOSTED_CAP or _shorter(mac, hosted) == "hosted":
            where[job], hosted = "hosted", hosted + 1
        else:
            where[job], mac = "mac", mac + 1
    for job in ("core", "tvos", "ios"):
        where.setdefault(job, "mac")
    return where


def _get(path):
    req = urllib.request.Request(
        f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}",
        headers={"Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
                 "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def load():
    """(mac, hosted): macOS jobs of other runs that are running or waiting."""
    me = os.environ.get("GITHUB_RUN_ID", "")
    runs = set()
    for status in ("in_progress", "queued", "waiting"):
        for r in _get(f"actions/runs?status={status}&per_page=100")["workflow_runs"]:
            if str(r["id"]) != me:
                runs.add(r["id"])
    mac = hosted = 0
    for rid in runs:
        for j in _get(f"actions/runs/{rid}/jobs?per_page=100")["jobs"]:
            if j["status"] not in ("queued", "in_progress", "waiting"):
                continue
            labels = j.get("labels") or []
            if MAC_LABEL in labels:
                mac += 1
            elif any(l.startswith(("macos", "xcode")) for l in labels):
                hosted += 1
    return mac, hosted


def self_test():
    cases = [
        # need, mac, hosted -> want
        (dict(core=True, tvos=True, ios=True), 0, 0, dict(core="hosted", tvos="mac", ios="mac")),
        (dict(core=False, tvos=True, ios=True), 3, 0, dict(core="mac", tvos="mac", ios="hosted")),
        (dict(core=True, tvos=True, ios=True), 6, 0, dict(core="hosted", tvos="hosted", ios="hosted")),
        # Mac full (6 for 4 runners), GitHub 1 free slot: core takes it,
        # then GitHub's line (5-7 per 5 runners) stays the shorter one.
        (dict(core=True, tvos=True, ios=True), 6, 4, dict(core="hosted", tvos="hosted", ios="hosted")),
        # Both just full: the jobs alternate between the two lines.
        (dict(core=False, tvos=True, ios=True), 4, 5, dict(core="mac", tvos="hosted", ios="mac")),
        (dict(core=True, tvos=False, ios=False), 0, 5, dict(core="mac", tvos="mac", ios="mac")),
        (dict(core=False, tvos=False, ios=True), 10, 1, dict(core="mac", tvos="mac", ios="hosted")),
        # Both full: 89 waiting for the Mac vs 5 on GitHub -> GitHub.
        (dict(core=True, tvos=True, ios=True), 89, 5, dict(core="hosted", tvos="hosted", ios="hosted")),
        # Both full, equal lines per runner (8/4 vs 10/5): the Mac on a tie.
        (dict(core=False, tvos=True, ios=False), 7, 9, dict(core="mac", tvos="mac", ios="mac")),
        # Full suites stay on the Mac however long its line is.
        (dict(core=True, tvos=True, ios=True, tvos_full=True), 89, 0, dict(core="hosted", tvos="mac", ios="hosted")),
        (dict(core=False, tvos=False, ios=True, ios_full=True), 10, 0, dict(core="mac", tvos="mac", ios="mac")),
        # Core with the Mac free and GitHub full: the Mac.
        (dict(core=True, tvos=False, ios=False), 2, 5, dict(core="mac", tvos="mac", ios="mac")),
    ]
    bad = 0
    for need, mac, hosted, want in cases:
        got = assign(need, mac, hosted)
        if got != want:
            bad += 1
            print(f"FAIL {need} mac={mac} hosted={hosted}: got {got}, want {want}", file=sys.stderr)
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
        mac, hosted = load()
    except Exception as e:  # API trouble: keep everything on the Mac
        print(f"Couldn't count running jobs ({e}); everything on the Mac", file=sys.stderr)
        mac, hosted = 0, HOSTED_CAP
    where = assign(need, mac, hosted)
    print(f"Mac jobs running or waiting: {mac}, GitHub macOS jobs: {hosted} "
          f"(caps {MAC_CAP} and {HOSTED_CAP})", file=sys.stderr)
    for job in ("core", "tvos", "ios"):
        print(f"{job}_where={where[job]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
