#!/usr/bin/env python3
"""One queue for simulator test jobs on the maintainer's Mac (docs/CI.md).

Every simulator test run on the Mac (any thread, the self-hosted runner,
by hand) goes through this, so at most 4 run at once (see SLOTS), first come first served.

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
  python3 ~/Developer/Agentic/_ci/mac_slot.py in-use <path | simulator UDID>
      Exit 0 (and print the job) if a running or queued job names <path> in
      its command or works under it, or names the simulator (--sim, its UDID
      or its name); exit 1 if none does. Any cleanup must check this before
      deleting a DerivedData, result folder or simulator.
  python3 ~/Developer/Agentic/_ci/mac_slot.py delete-sim <UDID>...
      The only way to delete simulators: deletes each one unless a queued or
      running job needs it, it's booted, or it's protected (the maintainer's
      own, GameScanner's, the CI/UI-test ones). Exit 1 if any was kept.
  python3 tools/mac_slot.py erase-sims [--days N] <name>...
      For the CI runners' own simulators ("CI ..." names only): erases each
      named simulator (xcrun simctl erase) when its last erase was N days
      ago or more (default 3, or MAC_SLOT_ERASE_DAYS), it's shut down, and
      no queued or running job names it. Installed apps and their data pile
      up 5-8 GB per simulator otherwise. The CI jobs call this in their
      clean-up step; the date of each erase is kept in _ci/erased/<UDID>.

Rules: every compile (`build-for-testing`, `swift build`, `swift test`) goes
through `build`, and every `xcodebuild test` / `test-without-building` through
`run`. Don't put a test run under `build` (it would boot a simulator outside
the simulator limit). Boot your
simulator inside the slot, not before. Use the shared DerivedData
~/Developer/Agentic/_derived/<scheme> unless you pass --dd for a throwaway.
Never pass a GameScanner simulator.

DerivedData: a job's DerivedData folders are locked while it runs: every
-derivedDataPath in its command (also inside a `bash -c "..."` script), the
DerivedData holding an -xctestrun file, plus --dd (a throwaway: deleted when
a `run` ends, unless another queued or running job names it; kept on `build`)
and --lock DIR (a shared one, kept). A test run with no built app under its
DerivedData exits 3 instead of reporting 0 tests. A job in either lane waits
while a running job uses the same folder, so a build never overwrites the
app another job is testing. Before a `run` starts, the built apps under its
DerivedData must carry the commit under test (MRGitCommit in Info.plist,
stamped by project.yml, against `git rev-parse --short HEAD` in the job's
folder); if they don't, the job exits 3 without running ("rebuild first").
--no-commit-check skips that, for commands that don't test this repo's app.

Env: MAC_SLOTS (default 4, or the number in _ci/slots), MAC_BUILD_SLOTS
(default 2, or the number in _ci/build_slots), MAC_SLOT_MIN_FREE_GB (default 20; a job waits,
it doesn't start, while free space is below this).
"""
import fcntl
import glob
import json
import os
import plistlib
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
DIR = os.path.join(HOME, "Developer", "Agentic", "_ci")
STATE = os.path.join(DIR, "queue.json")
LOCK = os.path.join(DIR, "queue.lock")
# John, 2026-12-01: more simulators at once is fine. 4 by default; the file
# ~/Developer/Agentic/_ci/slots (one number) or MAC_SLOTS overrides it.
def _slots():
    if os.environ.get("MAC_SLOTS"):
        return int(os.environ["MAC_SLOTS"])
    try:
        with open(os.path.join(DIR, "slots")) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 4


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
MIN_FREE_GB = float(os.environ.get("MAC_SLOT_MIN_FREE_GB", "20"))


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


UDID = re.compile(r"^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$")


def sim_jobs(udid, name=None):
    """Queued or running jobs that name this simulator (--sim, or its UDID or
    name anywhere in the command)."""
    udid = udid.upper()
    with Queue() as q:
        jobs = list(q.q["jobs"])
    hits = []
    for j in jobs:
        text = j["cmd"]
        if (udid in j.get("sims", []) or udid in text.upper()
                or (name and (f"name={name}" in text or f"'{name}'" in text or f'"{name}"' in text))):
            hits.append(j)
    return hits


def sim_info():
    """{UDID: (name, state)} for every simulator."""
    try:
        out = subprocess.run(["xcrun", "simctl", "list", "devices", "-j"],
                             capture_output=True, text=True, timeout=60).stdout
        return {x["udid"].upper(): (x["name"], x.get("state", "")) for v in json.loads(out)["devices"].values() for x in v}
    except Exception:
        return {}


# Never deleted by delete-sim: the maintainer's own simulators, GameScanner's,
# and the standing CI / UI-test ones (docs/CI.md).
KEEP_UDIDS = ("07BBADF0", "4EBA8AC3", "05B57BD2", "A53651BB")
KEEP_NAMES = re.compile(r"gamescanner|john|^CI |^Apple TV$|^LT |^ann-|^iPhone 18 Pro|^iPhone 17$|^iPad mini \(A1[0-9] Pro\)$|^iPad mini \(A20 Pro\)$", re.I)


def delete_sims(udids):
    """Delete simulators, refusing any a queued or running job needs, any
    booted one, and the protected ones. Exit 1 if any was refused."""
    info = sim_info()
    refused = 0
    for u in udids:
        U = u.upper()
        name, state = info.get(U, (None, ""))
        why = None
        if not UDID.match(u):
            why = "not a full simulator UDID"
        elif name is None:
            why = "no such simulator"
        elif U.startswith(KEEP_UDIDS) or KEEP_NAMES.search(name):
            why = f"protected ({name})"
        elif state == "Booted":
            why = f"booted ({name})"
        else:
            jobs = sim_jobs(U, name)
            if jobs:
                why = f"job #{jobs[0]['ticket']} ({jobs[0]['cwd']}) still needs it ({name})"
        if why:
            refused = 1
            print(f"kept {u}: {why}")
            continue
        r = subprocess.run(["xcrun", "simctl", "delete", U], capture_output=True, text=True)
        print(f"deleted {u} ({name})" if r.returncode == 0 else f"failed {u} ({name}): {r.stderr.strip()}")
        refused |= r.returncode != 0
    return refused


ERASED = os.path.join(DIR, "erased")


def erase_sims(argv):
    """Erase CI simulators that are due, idle and shut down (see the docstring)."""
    days = float(os.environ.get("MAC_SLOT_ERASE_DAYS", "3"))
    names = []
    i = 0
    while i < len(argv):
        if argv[i] == "--days" and i + 1 < len(argv):
            days = float(argv[i + 1])
            i += 2
            continue
        names.append(argv[i])
        i += 1
    os.makedirs(ERASED, exist_ok=True)
    info = sim_info()
    now = time.time()
    for name in names:
        if not name.startswith("CI "):
            print(f"skipped {name}: erase-sims only erases the CI runners' \"CI ...\" simulators")
            continue
        for U, (n, state) in info.items():
            if n != name:
                continue
            mark = os.path.join(ERASED, U)
            last = os.path.getmtime(mark) if os.path.exists(mark) else 0
            if now - last < days * 86400:
                continue
            # Hold the queue lock so no job can claim the simulator mid-erase.
            with Queue() as q:
                jobs = [j for j in q.q["jobs"]
                        if U in j.get("sims", []) or U in j["cmd"].upper()
                        or f"name={name}" in j["cmd"] or f'"{name}"' in j["cmd"] or f"'{name}'" in j["cmd"]]
                if jobs:
                    print(f"kept {name}: job #{jobs[0]['ticket']} needs it")
                    continue
                if sim_info().get(U, (None, ""))[1] != "Shutdown":
                    print(f"kept {name}: not shut down")
                    continue
                r = subprocess.run(["xcrun", "simctl", "erase", U], capture_output=True, text=True, timeout=300)
            if r.returncode == 0:
                with open(mark, "w") as f:
                    f.write(time.strftime("%Y-%m-%dT%H:%M:%S\n"))
                print(f"erased {name} ({U})")
            else:
                print(f"failed to erase {name} ({U}): {r.stderr.strip()}")
    return 0


def in_use(path):
    if UDID.match(path):
        jobs = sim_jobs(path, sim_info().get(path.upper(), (None, ""))[0])
        for j in jobs:
            print(f"#{j['ticket']} pid {j['pid']} {j['cwd']}: {j['cmd'][:120]}")
        return 0 if jobs else 1
    path = os.path.realpath(os.path.expanduser(path))
    with Queue() as q:
        jobs = list(q.q["jobs"])
    hit = 0
    for j in jobs:
        words = [j["cwd"]] + j["cmd"].split() + j.get("dds", [])
        for w in words:
            # Relative paths (-derivedDataPath ../dd) are relative to the job's cwd.
            w = os.path.realpath(os.path.join(j["cwd"], os.path.expanduser(w.strip("'\""))))
            if w == path or w.startswith(path + os.sep) or path.startswith(w + os.sep) and w != os.sep and len(w) > len(HOME) + 1:
                print(f"#{j['ticket']} pid {j['pid']} {j['cwd']}: {j['cmd'][:120]}")
                hit = 1
                break
    return 0 if hit else 1


def _words(cmd):
    """The command's words, plus the words inside any `sh -c "..."` script."""
    words = list(cmd)
    for i, w in enumerate(cmd):
        if w == "-c" and i + 1 < len(cmd):
            try:
                words += shlex.split(cmd[i + 1])
            except ValueError:
                words += cmd[i + 1].split()
    return words


def dd_paths(cmd, cwd, extra=()):
    """DerivedData folders a command uses, as real paths: every
    -derivedDataPath (also inside a `bash -c` script), the DerivedData that
    holds an -xctestrun file (…/Build/Products/x.xctestrun), plus --dd/--lock."""
    out = list(extra)
    words = _words(cmd)
    for i, w in enumerate(words):
        nxt = words[i + 1] if i + 1 < len(words) else None
        if nxt is None:
            continue
        if w == "-derivedDataPath":
            out.append(nxt)
        elif w == "-xctestrun":
            parts = os.path.normpath(nxt).split(os.sep)
            if "Build" in parts:
                out.append(os.sep.join(parts[:len(parts) - 1 - parts[::-1].index("Build")]) or os.sep)
    home = os.path.expanduser("~")
    clean = set()
    for p in out:
        p = p.replace("$HOME", home).replace("${HOME}", home)
        if "$" in p:
            continue  # an unexpanded shell variable: can't resolve it here
        clean.add(os.path.realpath(os.path.join(cwd, os.path.expanduser(p))))
    return sorted(clean)


def overlaps(a, b):
    return any(x == y or x.startswith(y + os.sep) or y.startswith(x + os.sep) for x in a for y in b)


def sim_runtime(udid):
    try:
        out = subprocess.run(["xcrun", "simctl", "list", "devices", "-j"],
                             capture_output=True, text=True, timeout=60).stdout
        for runtime, devs in json.loads(out)["devices"].items():
            if any(d["udid"] == udid for d in devs):
                return runtime
    except Exception:
        pass
    return ""


def products_dir_hint(cmd, sims=()):
    """Which Products folder the command tests, from -destination, -sdk or --sim."""
    text = " ".join(cmd).lower() + " " + " ".join(sim_runtime(u) for u in sims).lower()
    if "appletv" in text or "platform=tvos" in text:
        return "*appletvsimulator"
    if "tvos" in text:
        return "*appletvsimulator"
    if "iphone" in text or "ipad" in text or "platform=ios" in text or "simruntime.ios" in text:
        return "*iphonesimulator"
    return "*"


def commit_problem(dds, cwd, products="*", needs_app=False):
    """None if the apps built under dds carry HEAD's commit, else a message."""
    try:
        head = subprocess.run(["git", "-C", cwd, "rev-parse", "--short", "HEAD"],
                              capture_output=True, text=True, timeout=30).stdout.strip()
    except Exception:
        head = ""
    seen, apps = [], 0
    for d in dds:
        for plist in glob.glob(os.path.join(d, "Build", "Products", products, "*.app", "Info.plist")):
            apps += 1
            try:
                with open(plist, "rb") as f:
                    c = plistlib.load(f).get("MRGitCommit")
            except Exception:
                continue
            if c:
                seen.append((plist, c.rstrip("+")))
    if needs_app and dds and not apps:
        return "no built app under %s (deleted, or never built)" % ", ".join(
            os.path.join(d, "Build", "Products", products) for d in dds)
    if apps and not seen and head:
        # The build's "Stamp git commit" phase left MRGitCommit empty, so
        # there is nothing to compare: say so instead of passing silently.
        print("mac_slot: warning: no MRGitCommit in the built app under %s; "
              "can't check it is commit %s" % (", ".join(dds), head),
              file=sys.stderr, flush=True)
    if not seen or not head:
        return None  # nothing stamped, or not a git checkout: nothing to compare
    n = min(len(head), 7)
    bad = [(p, c) for p, c in seen if c[:n] != head[:n]]
    if not bad:
        return None
    return "built app is not this checkout's commit %s: %s" % (
        head, ", ".join("%s has %s" % ("/".join(p.split(os.sep)[-3:-1]), c) for p, c in bad))


def shutdown(sims):
    for udid in sims:
        if "gamescanner" in udid.lower():
            continue
        subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True)


def run(argv, kind="test"):
    sims, dd, check, locks = [], None, True, []
    while argv and argv[0] != "--":
        a = argv.pop(0)
        if a == "--sim":
            sims.append(argv.pop(0))
        elif a == "--dd":
            dd = argv.pop(0)
        elif a == "--lock":
            locks.append(argv.pop(0))
        elif a == "--no-commit-check":
            check = False
        else:
            sys.exit(f"unknown option {a}")
    if not argv or len(argv) < 2:
        sys.exit("usage: mac_slot.py run [--sim UDID]... [--dd DIR] [--lock DIR]... [--no-commit-check] -- <command...>\n"
                 "       mac_slot.py build [--dd DIR] -- <command...>")
    cmd = argv[1:]
    cwd = os.getcwd()
    if kind == "build" and dd:
        # A build that deleted its own output when it ended left the next
        # test run with no app (2026-12-01, PR #186's runs). Keep it.
        print("mac_slot: warning: build --dd keeps the folder (treated as --lock); "
              "use --lock for a shared DerivedData", file=sys.stderr, flush=True)
        locks.append(dd)
        dd = None
    dds = dd_paths(cmd, cwd, [p for p in [dd] + locks if p])
    if kind == "test" and not dds:
        print("mac_slot: warning: no DerivedData found in this command (use -derivedDataPath, "
              "-xctestrun or --lock DIR), so it isn't locked or commit-checked", file=sys.stderr, flush=True)
    with Queue() as q:
        ticket = q.q["next"]
        q.q["next"] += 1
        q.q["jobs"].append({"ticket": ticket, "pid": os.getpid(), "cwd": os.getcwd(),
                            "cmd": " ".join(cmd), "queued": time.time(), "started": None, "v": 2, "lane": kind, "dds": dds,
                            "sims": [u.upper() for u in sims]})

    def leave(*_):
        shutdown(sims)
        with Queue() as q:
            q.q["jobs"] = [j for j in q.q["jobs"] if j["ticket"] != ticket]
        shared = os.path.join(HOME, "Developer", "Agentic", "_derived")
        if dd and os.path.isdir(dd) and not os.path.realpath(dd).startswith(os.path.realpath(shared)):
            # Keep it while any other queued or running job names it.
            with Queue() as q:
                others = [j for j in q.q["jobs"] if overlaps(j.get("dds", []), [os.path.realpath(dd)])]
            if others:
                print(f"mac_slot: #{ticket} kept {dd}: job #{others[0]['ticket']} still needs it",
                      file=sys.stderr, flush=True)
            else:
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
            everyone = q.q["jobs"]
            # DerivedData in use by a running job in either lane.
            busy = [d for j in everyone if j.get("started") for d in j.get("dds", [])]
            jobs = sorted((j for j in everyone if lane(j) == kind), key=lambda j: j["ticket"])
            running = [j for j in jobs if j.get("started")]
            # Re-read the limit every pass, so a change to _ci/slots applies
            # to jobs already waiting. Waiters from before this version
            # (no "v") hold an older limit in memory and start on their own
            # terms; don't let them block the line for everyone behind.
            limit = _build_slots() if kind == "build" else _slots()
            # A waiter held back by a busy DerivedData doesn't block the line.
            ahead = [j for j in jobs if not j.get("started") and j["ticket"] < ticket and j.get("v")
                     and not overlaps(j.get("dds", []), busy)]
            ok_disk = free_gb() >= MIN_FREE_GB
            dd_free = not overlaps(dds, busy)
            if len(running) < limit and not ahead and ok_disk and dd_free:
                for j in q.q["jobs"]:
                    if j["ticket"] == ticket:
                        j["started"] = time.time()
                break
        if time.time() - told > 300:
            why = ("disk below %.0f GB" % MIN_FREE_GB if not ok_disk else
                   "its DerivedData is in use by a running job" if not dd_free else
                   f"{len(running)} running, {len(ahead)} ahead")
            print(f"mac_slot: #{ticket} waiting ({why})", file=sys.stderr, flush=True)
            told = time.time()
        time.sleep(float(os.environ.get("MAC_SLOT_POLL", "15")))

    if kind == "test" and check:
        problem = commit_problem(dds, cwd, products_dir_hint(cmd, sims),
                                 needs_app="test-without-building" in _words(cmd))
        if problem:
            leave()
            print(f"mac_slot: #{ticket} not run: {problem}. Rebuild (mac_slot.py build) and queue again.",
                  file=sys.stderr, flush=True)
            return 3
    print(f"mac_slot: #{ticket} running", file=sys.stderr, flush=True)
    try:
        code = subprocess.call(cmd)
    finally:
        leave()
    return code


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "in-use":
        return in_use(sys.argv[2])
    if len(sys.argv) >= 3 and sys.argv[1] == "delete-sim":
        return delete_sims(sys.argv[2:])
    if len(sys.argv) >= 3 and sys.argv[1] == "erase-sims":
        return erase_sims(sys.argv[2:])
    if len(sys.argv) < 2 or sys.argv[1] not in ("run", "build", "status"):
        print(__doc__)
        return 2
    if sys.argv[1] == "status":
        status()
        return 0
    return run(sys.argv[2:], "build" if sys.argv[1] == "build" else "test")


if __name__ == "__main__":
    sys.exit(main())
