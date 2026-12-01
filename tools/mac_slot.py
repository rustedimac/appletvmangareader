#!/usr/bin/env python3
"""One queue for simulator test jobs on the maintainer's Mac (docs/CI.md).

Every simulator test run on the Mac (any thread, the self-hosted runner,
by hand) goes through this, so at most 3 run at once (see SLOTS), first come first served.

  python3 ~/Developer/Agentic/_ci/mac_slot.py run [--sim UDID]... [--dd DIR] -- <command...>
      Waits for a slot (FIFO), runs the command, then shuts down every --sim
      and deletes --dd (a throwaway DerivedData), pass or fail. Exit code is
      the command's. Example:
        mac_slot.py run --sim "$UDID" -- xcodebuild test-without-building ... -destination "id=$UDID"
  python3 ~/Developer/Agentic/_ci/mac_slot.py build -- <command...>
      Same queue, separate lane for compiles (xcodebuild build-for-testing,
      swift build, swift test): at most 2 at once (BUILD_SLOTS), so parallel
      threads don't swamp the CPU. A build waits only for other builds.
  python3 ~/Developer/Agentic/_ci/mac_slot.py status
      Shows running and waiting jobs, booted simulators and free disk.
  python3 ~/Developer/Agentic/_ci/mac_slot.py in-use <path>
      Exit 0 (and print the job) if a running or queued job names <path> in
      its command or works under it; exit 1 if none does. Any cleanup must
      check this before deleting a DerivedData or result folder.

Rules: every compile (`build-for-testing`, `swift build`, `swift test`) goes
through `build`, and every `xcodebuild test` / `test-without-building` through
`run`. Don't put a test run under `build` (it would boot a simulator outside
the simulator limit). Boot your
simulator inside the slot, not before. Use the shared DerivedData
~/Developer/Agentic/_derived/<scheme> unless you pass --dd for a throwaway.
Never pass a GameScanner simulator.

Env: MAC_SLOTS (default 3, or the number in _ci/slots), MAC_BUILD_SLOTS
(default 2, or the number in _ci/build_slots), MAC_SLOT_MIN_FREE_GB (default 10; a job waits,
it doesn't start, while free space is below this).
"""
import fcntl
import json
import os
import shutil
import signal
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
DIR = os.path.join(HOME, "Developer", "Agentic", "_ci")
STATE = os.path.join(DIR, "queue.json")
LOCK = os.path.join(DIR, "queue.lock")
# John, 2026-12-01: more simulators at once is fine. 3 by default; the file
# ~/Developer/Agentic/_ci/slots (one number) or MAC_SLOTS overrides it.
def _slots():
    if os.environ.get("MAC_SLOTS"):
        return int(os.environ["MAC_SLOTS"])
    try:
        with open(os.path.join(DIR, "slots")) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 3


def _build_slots():
    if os.environ.get("MAC_BUILD_SLOTS"):
        return int(os.environ["MAC_BUILD_SLOTS"])
    try:
        with open(os.path.join(DIR, "build_slots")) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 2


def lane(j):
    return j.get("lane", "test")


SLOTS = _slots()
MIN_FREE_GB = float(os.environ.get("MAC_SLOT_MIN_FREE_GB", "10"))


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


class Queue:
    def __enter__(self):
        os.makedirs(DIR, exist_ok=True)
        self.f = open(LOCK, "a+")
        fcntl.flock(self.f, fcntl.LOCK_EX)
        try:
            with open(STATE) as s:
                self.q = json.load(s)
        except (OSError, ValueError):
            self.q = {"next": 1, "jobs": []}
        # Drop jobs whose process is gone (killed, crashed, machine slept).
        self.q["jobs"] = [j for j in self.q["jobs"] if alive(j["pid"])]
        return self

    def __exit__(self, *a):
        tmp = STATE + ".tmp"
        with open(tmp, "w") as s:
            json.dump(self.q, s, indent=1)
        os.replace(tmp, STATE)
        fcntl.flock(self.f, fcntl.LOCK_UN)
        self.f.close()


def free_gb():
    return shutil.disk_usage("/System/Volumes/Data" if os.path.exists("/System/Volumes/Data") else "/").free / 1e9


def booted():
    try:
        out = subprocess.run(["xcrun", "simctl", "list", "devices", "booted", "-j"],
                             capture_output=True, text=True, timeout=60).stdout
        return [(x["name"], x["udid"]) for v in json.loads(out)["devices"].values() for x in v]
    except Exception:
        return []


def status():
    with Queue() as q:
        jobs = sorted(q.q["jobs"], key=lambda j: j["ticket"])
    now = time.time()
    for j in jobs:
        state = "running" if j.get("started") else "waiting"
        since = int((now - (j.get("started") or j["queued"])) / 60)
        state += " build" if lane(j) == "build" else ""
        print(f"#{j['ticket']} {state:13} {since:3} min  pid {j['pid']}  {j['cwd']}  {j['cmd'][:90]}")
    if not jobs:
        print("No jobs.")
    print(f"Slots: {_slots()} test, {_build_slots()} build. Free disk: {free_gb():.0f} GB.")
    for name, udid in booted():
        print(f"Booted: {name} {udid}")


def in_use(path):
    path = os.path.realpath(os.path.expanduser(path))
    with Queue() as q:
        jobs = list(q.q["jobs"])
    hit = 0
    for j in jobs:
        words = [j["cwd"]] + j["cmd"].split()
        for w in words:
            # Relative paths (-derivedDataPath ../dd) are relative to the job's cwd.
            w = os.path.realpath(os.path.join(j["cwd"], os.path.expanduser(w.strip("'\""))))
            if w == path or w.startswith(path + os.sep) or path.startswith(w + os.sep) and w != os.sep and len(w) > len(HOME) + 1:
                print(f"#{j['ticket']} pid {j['pid']} {j['cwd']}: {j['cmd'][:120]}")
                hit = 1
                break
    return 0 if hit else 1


def shutdown(sims):
    for udid in sims:
        if "gamescanner" in udid.lower():
            continue
        subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True)


def run(argv, kind="test"):
    sims, dd = [], None
    while argv and argv[0] != "--":
        a = argv.pop(0)
        if a == "--sim":
            sims.append(argv.pop(0))
        elif a == "--dd":
            dd = argv.pop(0)
        else:
            sys.exit(f"unknown option {a}")
    if not argv or len(argv) < 2:
        sys.exit("usage: mac_slot.py run [--sim UDID]... [--dd DIR] -- <command...>\n"
                 "       mac_slot.py build [--dd DIR] -- <command...>")
    cmd = argv[1:]
    with Queue() as q:
        ticket = q.q["next"]
        q.q["next"] += 1
        q.q["jobs"].append({"ticket": ticket, "pid": os.getpid(), "cwd": os.getcwd(),
                            "cmd": " ".join(cmd), "queued": time.time(), "started": None, "v": 2, "lane": kind})

    def leave(*_):
        shutdown(sims)
        with Queue() as q:
            q.q["jobs"] = [j for j in q.q["jobs"] if j["ticket"] != ticket]
        shared = os.path.join(HOME, "Developer", "Agentic", "_derived")
        if dd and os.path.isdir(dd) and not os.path.realpath(dd).startswith(os.path.realpath(shared)):
            shutil.rmtree(dd, ignore_errors=True)

    def on_signal(sig, _):
        leave()
        sys.exit(128 + sig)

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)
    signal.signal(signal.SIGHUP, on_signal)

    told = 0
    while True:
        with Queue() as q:
            jobs = sorted((j for j in q.q["jobs"] if lane(j) == kind), key=lambda j: j["ticket"])
            running = [j for j in jobs if j.get("started")]
            # Re-read the limit every pass, so a change to _ci/slots applies
            # to jobs already waiting. Waiters from before this version
            # (no "v") hold an older limit in memory and start on their own
            # terms; don't let them block the line for everyone behind.
            limit = _build_slots() if kind == "build" else _slots()
            ahead = [j for j in jobs if not j.get("started") and j["ticket"] < ticket and j.get("v")]
            ok_disk = free_gb() >= MIN_FREE_GB
            if len(running) < limit and not ahead and ok_disk:
                for j in q.q["jobs"]:
                    if j["ticket"] == ticket:
                        j["started"] = time.time()
                break
        if time.time() - told > 300:
            why = "disk below %.0f GB" % MIN_FREE_GB if not ok_disk else f"{len(running)} running, {len(ahead)} ahead"
            print(f"mac_slot: #{ticket} waiting ({why})", file=sys.stderr, flush=True)
            told = time.time()
        time.sleep(float(os.environ.get("MAC_SLOT_POLL", "15")))

    print(f"mac_slot: #{ticket} running", file=sys.stderr, flush=True)
    try:
        code = subprocess.call(cmd)
    finally:
        leave()
    return code


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "in-use":
        return in_use(sys.argv[2])
    if len(sys.argv) < 2 or sys.argv[1] not in ("run", "build", "status"):
        print(__doc__)
        return 2
    if sys.argv[1] == "status":
        status()
        return 0
    return run(sys.argv[2:], "build" if sys.argv[1] == "build" else "test")


if __name__ == "__main__":
    sys.exit(main())
