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
  python3 tools/mac_slot.py self-test
      Checks the --dd guard and auto-clean rules (runs on Linux, in CI).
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
  python3 tools/mac_slot.py quiet-sims <UDID>...
      Turns off the wallpaper and photo-analysis services of booted iPhone
      and iPad test simulators (see QUIET_LABELS). `run` does this itself for
      every --sim; the CI jobs on GitHub's runners call it after a boot.
  python3 tools/mac_slot.py erase-sims [--days N] <name>...
      For the CI runners' own simulators ("CI ..." names only): erases each
      named simulator (xcrun simctl erase) when its last erase was N days
      ago or more (default 3, or MAC_SLOT_ERASE_DAYS), it's shut down, and
      no queued or running job names it. Installed apps and their data pile
      up 5-8 GB per simulator otherwise. The CI jobs call this in their
      clean-up step; the date of each erase is kept in _ci/erased/<UDID>.
  python3 ~/Developer/Agentic/_ci/mac_slot.py where derived|threads
      Prints the folder to put DerivedData or a thread's work in: on the
      external drive named in _ci/external while it is plugged in and has
      room, else under ~/Developer/Agentic. Creates it. CI and threads use it.
  python3 tools/mac_slot.py auto-clean --install | --uninstall | --dry-run | --status
      The Mac's own hourly cleanup (docs/CI.md, "Automatic cleanup"). A
      launchd job runs it, so nobody has to approve each delete. It deletes
      only thread simulators and build output whose pull request is MERGED
      or CLOSED, that no queued or running job needs, and that have been
      idle for an hour; it also stops xcodebuild jobs that hold a slot but
      have done nothing for 15 minutes. Every action goes to
      _ci/auto-clean/auto-clean.log. --install sets up the launchd job and
      prints a dry run; --dry-run only logs what it would do.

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
(default 2, or the number in _ci/build_slots), MAC_SLOT_MIN_FREE_GB (default 5; a job waits,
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
import threading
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
# John, 2026-12-06: 5 GB (was 20; the queue sat idle with 19-30 GB free).
MIN_FREE_GB = float(os.environ.get("MAC_SLOT_MIN_FREE_GB", "5"))


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


class Queue:
    # Stop signals wait until the lock is free again. `run`'s handler opens
    # the queue itself, and flock on a second open file waits for the first
    # one, even in the same process: a waiting job stopped in the middle of
    # a poll held the line for everyone for 5 minutes on 2026-12-22.
    STOP = (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)

    def __enter__(self):
        self.mask = signal.pthread_sigmask(signal.SIG_BLOCK, self.STOP)
        try:
            return self._open()
        except BaseException:
            signal.pthread_sigmask(signal.SIG_SETMASK, self.mask)
            raise

    def __exit__(self, *a):
        try:
            self._close()
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, self.mask)

    def _open(self):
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

    def _close(self):
        tmp = STATE + ".tmp"
        with open(tmp, "w") as s:
            json.dump(self.q, s, indent=1)
        os.replace(tmp, STATE)
        fcntl.flock(self.f, fcntl.LOCK_UN)
        self.f.close()


_free_cache = [0.0, None]


def free_gb():
    """Free space as Finder shows it: macOS's "available for important use",
    which counts purgeable space (caches the system frees on demand). Plain
    statfs free left that out and read 19 GB when Finder showed 30
    (2026-12-06). Falls back to statfs off macOS or if the query fails."""
    vol = "/System/Volumes/Data" if os.path.exists("/System/Volumes/Data") else "/"
    plain = shutil.disk_usage(vol).free / 1e9
    if sys.platform != "darwin":
        return plain
    now = time.time()
    if _free_cache[1] is not None and now - _free_cache[0] < 60:
        return max(plain, _free_cache[1])
    js = ('ObjC.import("Foundation"); var u = $.NSURL.fileURLWithPath("/");'
          ' var v = Ref(); u.getResourceValueForKeyError(v, $.NSURLVolumeAvailableCapacityForImportantUsageKey, null);'
          ' ObjC.unwrap(v[0]);')
    try:
        out = subprocess.run(["osascript", "-l", "JavaScript", "-e", js],
                             capture_output=True, text=True, timeout=10).stdout.strip()
        important = float(out) / 1e9
    except (OSError, ValueError, subprocess.SubprocessError):
        important = None
    _free_cache[0], _free_cache[1] = now, important
    return max(plain, important) if important is not None else plain


EXTERNAL_FILE = os.path.join(DIR, "external")
EXTERNAL_MIN_FREE_GB = 20


def external_root():
    """The work folder on the external drive (the path in _ci/external, e.g.
    /Volumes/Untitled/Developer/Agentic), or None while that drive isn't
    plugged in, isn't writable or has under 20 GB free. John, 2026-12-06: the
    drive stays plugged in, so this is only a safety net."""
    try:
        with open(EXTERNAL_FILE) as f:
            root = os.path.expanduser(f.read().strip())
    except OSError:
        return None
    if not root:
        return None
    parts = os.path.normpath(root).split(os.sep)
    if len(parts) >= 3 and parts[1] == "Volumes" and not os.path.ismount(os.sep.join(parts[:3])):
        return None  # drive not mounted: don't create the folder on the internal disk
    try:
        os.makedirs(root, exist_ok=True)
        if not os.access(root, os.W_OK) or shutil.disk_usage(root).free / 1e9 < EXTERNAL_MIN_FREE_GB:
            return None
    except OSError:
        return None
    return root


WHERE_KINDS = {"derived": "_derived", "threads": "_threads"}


def where(kind):
    """Folder for DerivedData ("derived") or thread work ("threads")."""
    sub = WHERE_KINDS[kind]
    root = external_root() or os.path.join(HOME, "Developer", "Agentic")
    path = os.path.join(root, sub)
    os.makedirs(path, exist_ok=True)
    return path


def work_roots():
    """~/Developer/Agentic, plus the external work folder while it's there."""
    roots = [os.path.join(HOME, "Developer", "Agentic")]
    ext = external_root()
    if ext and os.path.realpath(ext) != os.path.realpath(roots[0]):
        roots.append(ext)
    return roots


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
# the standing CI / UI-test ones (docs/CI.md) and the "checklist ..." ones the
# maintainer's nightly checklist run drives.
KEEP_UDIDS = ("07BBADF0", "4EBA8AC3", "05B57BD2", "A53651BB")
KEEP_NAMES = re.compile(r"gamescanner|john|^CI |^checklist |^Apple TV$|^LT |^ann-|^iPhone 18 Pro|^iPhone 17$|^iPad mini \(A1[0-9] Pro\)$|^iPad mini \(A20 Pro\)$", re.I)


SIM_DEVICES = os.path.join(HOME, "Library", "Developer", "CoreSimulator", "Devices")


def moved_sim_target(udid, devices=None):
    """Where a simulator moved to another drive really lives. Its folder in
    CoreSimulator/Devices is then a link to <drive>/.../Devices/<UDID>
    (docs/CI.md, external drive). None for an ordinary simulator."""
    link = os.path.join(devices or SIM_DEVICES, udid)
    if not os.path.islink(link):
        return None
    target = os.path.realpath(link)
    if os.path.basename(target).upper() != udid.upper() or os.path.basename(os.path.dirname(target)) != "Devices":
        return None
    return target


def remove_moved_sim(udid, target, devices=None):
    """After `simctl delete` removed a moved simulator's link, delete the data
    it pointed at, or it stays on the drive. Only a folder named after the
    UDID inside a Devices folder, and only once the link is gone."""
    link = os.path.join(devices or SIM_DEVICES, udid)
    if not target or os.path.lexists(link) or not os.path.isdir(target):
        return False
    if os.path.basename(target).upper() != udid.upper() or os.path.basename(os.path.dirname(target)) != "Devices":
        return False
    shutil.rmtree(target, ignore_errors=True)
    return not os.path.exists(target)


def simctl_delete(udid):
    """`xcrun simctl delete`, plus the data of a simulator moved to another drive."""
    target = moved_sim_target(udid)
    r = subprocess.run(["xcrun", "simctl", "delete", udid], capture_output=True, text=True)
    if r.returncode == 0 and target:
        remove_moved_sim(udid, target)
    return r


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
        r = simctl_delete(U)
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


def path_jobs(path):
    """Queued or running jobs that name this path in their command or work
    under it."""
    path = os.path.realpath(os.path.expanduser(path))
    with Queue() as q:
        jobs = list(q.q["jobs"])
    hits = []
    for j in jobs:
        words = [j["cwd"]] + j["cmd"].split() + j.get("dds", [])
        for w in words:
            # Relative paths (-derivedDataPath ../dd) are relative to the job's cwd.
            w = os.path.realpath(os.path.join(j["cwd"], os.path.expanduser(w.strip("'\""))))
            if w == path or w.startswith(path + os.sep) or path.startswith(w + os.sep) and w != os.sep and len(w) > len(HOME) + 1:
                hits.append(j)
                break
    return hits


def in_use(path):
    if UDID.match(path):
        jobs = sim_jobs(path, sim_info().get(path.upper(), (None, ""))[0])
    else:
        jobs = path_jobs(path)
    for j in jobs:
        print(f"#{j['ticket']} pid {j['pid']} {j['cwd']}: {j['cmd'][:120]}")
    return 0 if jobs else 1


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


def held_back(job, everyone):
    """What a running job has that this one needs (None when it may start).
    Two jobs on one simulator end each other: the first to finish shuts it
    down under the other (jobs 7850 and 7852, 2026-12-22)."""
    for j in everyone:
        if j.get("started"):
            if overlaps(job.get("dds", []), j.get("dds", [])):
                return "DerivedData"
            if set(job.get("sims", [])) & set(j.get("sims", [])):
                return "simulator"
    return None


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


# Services an iPhone or iPad test simulator doesn't need. PosterBoard starts
# about 17 wallpaper extensions at every boot: 80 seconds of CPU and up to
# 2.8 GB of memory on a 24 GB Mac (John, 2026-12-22). The setting stays with
# the simulator until it is erased, so the next boot never starts them.
# Widgets (chronod) stay on: the app has its own.
QUIET_LABELS = ("com.apple.PosterBoard", "com.apple.photoanalysisd", "com.apple.mediaanalysisd")


def quiet_wanted(udids, devices, on_mac):
    """(booted, waiting): which of udids to turn QUIET_LABELS off in now, and
    which aren't booted yet. devices: `simctl list devices -j`'s "devices".
    Only iOS ones, and on the maintainer's Mac never his own or GameScanner's."""
    booted, waiting = [], []
    for runtime, sims in devices.items():
        for x in sims:
            udid, name = x["udid"].upper(), x["name"]
            kept = udid.startswith(KEEP_UDIDS) or (KEEP_NAMES.search(name) and not re.match("CI |checklist ", name))
            if udid in udids and ".iOS-" in runtime and not (on_mac and kept):
                (booted if x.get("state") == "Booted" else waiting).append(udid)
    return booted, waiting


def quiet_one(udid):
    """Turn QUIET_LABELS off in one booted simulator. False while it's too
    early in its boot to take the setting."""
    def launchctl(verb, label):
        return subprocess.run(["xcrun", "simctl", "spawn", udid, "launchctl", verb, "user/foreground/" + label],
                              capture_output=True, timeout=60).returncode
    if any(launchctl("disable", label) for label in QUIET_LABELS):
        return False
    for label in QUIET_LABELS:
        launchctl("bootout", label)  # fails when it isn't running: fine
    return True


def quiet_sims(sims, stop=None):
    """Turn QUIET_LABELS off in each simulator. With stop (an Event), keep
    looking until each has booted or stop is set. Never fails a job: one that
    refuses 24 times (2 minutes) stays as it was."""
    left, tries = {u.upper() for u in sims}, 24
    while left and tries:
        try:
            out = subprocess.run(["xcrun", "simctl", "list", "devices", "-j"], capture_output=True, text=True, timeout=60)
            booted, waiting = quiet_wanted(left, json.loads(out.stdout)["devices"], os.path.isdir(DIR))
            early = [u for u in booted if not quiet_one(u)]
            left = set(waiting + early)
            tries -= bool(early)
        except (OSError, ValueError, KeyError, subprocess.TimeoutExpired):
            tries -= 1
        if not stop or stop.wait(5):
            return


# Only a thread's launch has this argument; one the maintainer opens doesn't.
THREAD_SIM_APP = r"^/[^ ]*/Simulator\.app/Contents/MacOS/Simulator .*-CurrentDeviceUDID"


def quit_leftover_simulator_app(jobs):
    """Quit a Simulator app a thread left open. It adds a window for every
    simulator that boots, CI's too, and keeps it after shutdown (about 70 on
    John's screen, 2026-12-22). Quitting shuts down every booted simulator, so
    only with no test running and all of them off. KILL, since that one had
    stopped responding. Call it holding the queue."""
    if (not any(j.get("started") and lane(j) == "test" for j in jobs)
            and {state for _, state in sim_info().values()} == {"Shutdown"}):
        subprocess.run(["pkill", "-KILL", "-f", THREAD_SIM_APP])


# A throwaway --dd is deleted when the run ends, so it must be a DerivedData
# folder and nothing else: `--dd .` or `--dd ~` would have removed a checkout
# or the home folder (audit 2026-12-06).
DD_MARKERS = ("Build", "Logs", "ModuleCache.noindex", "Index.noindex", "SourcePackages", "info.plist",
              "CompilationCache.noindex")
NOT_DD = (".git", "project.yml", "Package.swift", "MangaReader.xcodeproj")


def dd_refusal(dd, cwd, home=HOME):
    """Why --dd DIR must not be deleted (None when it may be)."""
    d = os.path.realpath(dd)
    guarded = [os.path.realpath(p) for p in (cwd, home, os.path.join(home, "Developer"),
                                             os.path.join(home, "Developer", "Agentic"), DIR)]
    if d == os.sep or any(g == d or g.startswith(d.rstrip(os.sep) + os.sep) for g in guarded):
        return "it is or holds the working folder, the home folder or the CI folder"
    if not os.path.isdir(d):
        return None
    names = set(os.listdir(d))
    if names & set(NOT_DD) or any(n.endswith(".xcodeproj") for n in names):
        return "it looks like a checkout, not a DerivedData folder"
    if names and not names & set(DD_MARKERS):
        return "it doesn't look like a DerivedData folder (no Build, Logs or ModuleCache.noindex)"
    return None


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
    if dd and kind == "test":
        why = dd_refusal(dd, cwd)
        if why and (os.path.realpath(dd) == os.sep or "working folder" in why or "checkout" in why):
            sys.exit(f"mac_slot: refusing --dd {dd}: {why}. --dd is a throwaway DerivedData that is "
                     "deleted afterwards; use --lock for a folder to keep.")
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
        me = {"ticket": ticket, "pid": os.getpid(), "cwd": os.getcwd(),
              "cmd": " ".join(cmd), "queued": time.time(), "started": None, "v": 2, "lane": kind, "dds": dds,
              "sims": [u.upper() for u in sims]}
        q.q["jobs"].append(me)

    child = []  # the running command, once it has a slot
    ended = threading.Event()

    def leave(*_):
        if child:  # a job stopped in the line has booted nothing, and another may be using them
            shutdown(sims)
            child.clear()  # a signal leaves twice, and by then the next job may have them
        with Queue() as q:
            q.q["jobs"] = [j for j in q.q["jobs"] if j["ticket"] != ticket]
            quit_leftover_simulator_app(q.q["jobs"])
        shared = os.path.join(HOME, "Developer", "Agentic", "_derived")
        if dd and os.path.isdir(dd) and not os.path.realpath(dd).startswith(os.path.realpath(shared)):
            # Keep it while any other queued or running job names it.
            with Queue() as q:
                others = [j for j in q.q["jobs"] if overlaps(j.get("dds", []), [os.path.realpath(dd)])]
            why = dd_refusal(dd, cwd)
            if others:
                print(f"mac_slot: #{ticket} kept {dd}: job #{others[0]['ticket']} still needs it",
                      file=sys.stderr, flush=True)
            elif why:
                print(f"mac_slot: #{ticket} kept {dd}: {why}", file=sys.stderr, flush=True)
            else:
                shutil.rmtree(dd, ignore_errors=True)

    def on_signal(sig, _):
        # Stop the command first (xcodebuild under hang_guard, in this
        # process group), so it can't keep driving the simulator after the
        # job is gone. On 2026-12-21 a cancelled runner job left its
        # xcodebuild running with no slot, a third booted simulator past
        # the limit of 2, about 5 GB of memory more.
        signal.signal(sig, signal.SIG_IGN)
        try:
            os.killpg(os.getpgrp(), sig)
        except OSError:
            pass
        if child:
            try:
                child[0].wait(20)
            except subprocess.TimeoutExpired:
                try:
                    child[0].kill()
                except OSError:
                    pass
        leave()
        sys.exit(128 + sig)

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)
    signal.signal(signal.SIGHUP, on_signal)

    told = 0
    while True:
        with Queue() as q:
            everyone = q.q["jobs"]
            jobs = sorted((j for j in everyone if lane(j) == kind), key=lambda j: j["ticket"])
            running = [j for j in jobs if j.get("started")]
            # Re-read the limit every pass, so a change to _ci/slots applies
            # to jobs already waiting. Waiters from before this version
            # (no "v") hold an older limit in memory and start on their own
            # terms; don't let them block the line for everyone behind.
            limit = _build_slots() if kind == "build" else _slots()
            # A waiter held back by what a running job (in either lane) uses
            # doesn't block the line.
            ahead = [j for j in jobs if not j.get("started") and j["ticket"] < ticket and j.get("v")
                     and not held_back(j, everyone)]
            ok_disk = free_gb() >= MIN_FREE_GB
            held = held_back(me, everyone)
            if len(running) < limit and not ahead and ok_disk and not held:
                for j in q.q["jobs"]:
                    if j["ticket"] == ticket:
                        j["started"] = time.time()
                break
        if time.time() - told > 300:
            why = ("disk below %.0f GB" % MIN_FREE_GB if not ok_disk else
                   f"its {held} is in use by a running job" if held else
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
        child.append(subprocess.Popen(cmd))
        if sims:
            threading.Thread(target=quiet_sims, args=(sims, ended), daemon=True).start()
        code = child[0].wait()
    finally:
        ended.set()
        leave()
    return code


# ---------------------------------------------------------------------------
# auto-clean: the Mac's own hourly cleanup (docs/CI.md, "Automatic cleanup").
#
# John, 2026-12-05: "can this not be done automatically? why do i have to
# juggle around". Agent sessions on the Mac may not delete without his typed
# OK, so the cleanup is this plain script, run by launchd. It only ever
# deletes what it can tie to a finished pull request; anything it can't tie
# to one is kept.
# ---------------------------------------------------------------------------
AGENTIC = os.path.join(HOME, "Developer", "Agentic")
AC_DIR = os.path.join(DIR, "auto-clean")
AC_LOG = os.path.join(AC_DIR, "auto-clean.log")
AC_STATE = os.path.join(AC_DIR, "state.json")
AC_OWNERS = os.path.join(DIR, "owners.json")
AC_LABEL = "com.mangareader.mac-autoclean"
AC_REPO = os.environ.get("MAC_CLEAN_REPO", "rustedimac/appletvmangareader")
AC_IDLE_S = float(os.environ.get("MAC_CLEAN_IDLE_MIN", "60")) * 60      # unchanged this long
AC_QUIET_S = float(os.environ.get("MAC_CLEAN_QUIET_H", "6")) * 3600     # no commit/checkout in the clone
AC_HANG_S = float(os.environ.get("MAC_CLEAN_HANG_MIN", "15")) * 60      # a job idle this long is hung
AC_HANG_CPU_S = 5.0                                                     # "near-zero CPU" over that time
AC_LOW_DISK_GB = float(os.environ.get("MAC_CLEAN_LOW_DISK_GB", "30"))   # clean right away under this
AC_FULL_EVERY_S = 3600                                                  # the hourly pass
AC_LOW_DISK_EVERY_S = 900                                               # low-disk passes, at most this often
AC_TICK_S = 300                                                         # launchd interval
AC_CHECKOUT_QUIET_S = float(os.environ.get("MAC_CLEAN_CHECKOUT_QUIET_H", "24")) * 3600  # finished checkout untouched
AC_ORPHAN_IDLE_S = float(os.environ.get("MAC_CLEAN_ORPHAN_IDLE_D", "3")) * 86400       # build cache with no PR, untouched
AC_CI_ERASE_GAP_S = 6 * 3600                                            # erase a CI sim at most this often
AC_CI_ERASE_MIN_GB = 3.0                                                # only CI sims bigger than this
AC_DEVSUPPORT_AGE_S = 14 * 86400                                        # older device support copies
AC_NOTIFY_EVERY_S = 3 * 3600                                            # low-disk notification at most this often
AC_UPDATE_URL = os.environ.get("MAC_CLEAN_UPDATE_URL",
                               "https://raw.githubusercontent.com/rustedimac/appletvmangareader/main/tools/mac_slot.py")

# Shared folders under _derived that belong to no thread.
AC_SHARED_DD = re.compile(r"^MangaReader", re.I)
PR_IN_NAME = re.compile(r"(?<![A-Za-z])pr[-_ ]?(\d{2,5})(?!\d)", re.I)
# "Index222 iPad mini", "LKP286 iPhone 17 Pro": a thread tag with the PR
# number glued on, at the start of the name. Not device words ("iPhone16").
TAG_PR = re.compile(r"^([A-Za-z]{2,})(\d{3,4})(?![0-9])")
DEVICE_WORDS = re.compile(r"^(iphone|ipad|watch|tv|appletv|series|ultra|se|pro|max|mini|air|plus|apple|ios|tvos|m|a)$", re.I)
DD_NAME = re.compile(r"^(dd|derived|deriveddata)([-_. ].*|\d*)$", re.I)
UDID_ANY = re.compile(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}")


def ac_log(msg, dry=False):
    os.makedirs(AC_DIR, exist_ok=True)
    try:
        if os.path.getsize(AC_LOG) > 2_000_000:
            os.replace(AC_LOG, AC_LOG + ".1")
    except OSError:
        pass
    line = "%s %s%s" % (time.strftime("%Y-%m-%d %H:%M:%S%z"), "[dry run] " if dry else "", msg)
    with open(AC_LOG, "a") as f:
        f.write(line + "\n")
    if sys.stdout.isatty() or os.environ.get("MAC_CLEAN_ECHO"):
        print(line, flush=True)


def ac_load_state():
    try:
        with open(AC_STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def ac_save_state(st):
    os.makedirs(AC_DIR, exist_ok=True)
    tmp = AC_STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(st, f, indent=1)
    os.replace(tmp, AC_STATE)


def newest_mtime(path, depth=3, cap=4000):
    """Newest modification time in the top `depth` levels under path."""
    try:
        newest = os.lstat(path).st_mtime
    except OSError:
        return 0
    stack, n = [(path, 0)], 0
    while stack:
        p, d = stack.pop()
        try:
            it = os.scandir(p)
        except OSError:
            continue
        with it:
            for e in it:
                n += 1
                if n > cap:
                    return newest
                try:
                    st = e.stat(follow_symlinks=False)
                except OSError:
                    continue
                newest = max(newest, st.st_mtime)
                if d + 1 < depth and e.is_dir(follow_symlinks=False):
                    stack.append((e.path, d + 1))
    return newest


def cpu_seconds(text):
    """ps `time` ("1:02.50", "1:02:03", "2-01:02:03") as seconds."""
    days = 0
    if "-" in text:
        d, text = text.split("-", 1)
        days = int(d)
    total = 0.0
    for part in text.split(":"):
        total = total * 60 + float(part)
    return days * 86400 + total


def processes():
    """[(pid, ppid, cpu seconds, command)] for every process."""
    out = subprocess.run(["ps", "-axo", "pid=,ppid=,time=,command="], capture_output=True, text=True).stdout
    rows = []
    for line in out.splitlines():
        parts = line.split(None, 3)
        if len(parts) < 3:
            continue
        try:
            rows.append((int(parts[0]), int(parts[1]), cpu_seconds(parts[2]), parts[3] if len(parts) > 3 else ""))
        except ValueError:
            continue
    return rows


def working_dirs():
    """Every process's working directory (so a folder someone is standing in is kept)."""
    try:
        out = subprocess.run(["lsof", "-a", "-d", "cwd", "-Fn"], capture_output=True, text=True, timeout=60).stdout
    except Exception:
        return []
    return [l[1:] for l in out.splitlines() if l.startswith("n/")]


def subtree(pid, procs):
    kids = {}
    for p, pp, _, _ in procs:
        kids.setdefault(pp, []).append(p)
    seen, todo = set(), [pid]
    while todo:
        x = todo.pop()
        if x in seen:
            continue
        seen.add(x)
        todo += kids.get(x, [])
    return seen


class PullRequests:
    """PR states from gh, looked up once per pass. None means "couldn't tell",
    and whatever depends on it is kept."""

    def __init__(self, runner=None):
        self.cache = {}
        self.run = runner or self._gh

    @staticmethod
    def _gh(args):
        try:
            r = subprocess.run(["gh"] + args, capture_output=True, text=True, timeout=60)
        except Exception:
            return None
        if r.returncode != 0:
            return None
        try:
            return json.loads(r.stdout)
        except ValueError:
            return None

    def number(self, repo, n):
        key = (repo, int(n))
        if key not in self.cache:
            d = self.run(["pr", "view", str(n), "-R", repo, "--json", "state"])
            self.cache[key] = d.get("state") if isinstance(d, dict) else None
        return self.cache[key]

    def commit(self, repo, sha):
        """{number: state} for the PRs that hold this commit, or None."""
        key = (repo, "commit:" + sha)
        if key not in self.cache:
            d = self.run(["api", "repos/%s/commits/%s/pulls" % (repo, sha)])
            if isinstance(d, list):
                self.cache[key] = {x["number"]: ("OPEN" if x.get("state") == "open" else
                                                 "MERGED" if x.get("merged_at") else "CLOSED") for x in d}
            else:
                self.cache[key] = None
        return self.cache[key]

    def branch(self, repo, branch):
        """{number: state} for every PR from this branch, or None."""
        key = (repo, "branch:" + branch)
        if key not in self.cache:
            d = self.run(["pr", "list", "-R", repo, "--head", branch, "--state", "all",
                          "--json", "number,state", "--limit", "100"])
            self.cache[key] = {x["number"]: x["state"] for x in d} if isinstance(d, list) else None
        return self.cache[key]


def pr_numbers(name):
    found = {int(n) for n in PR_IN_NAME.findall(name)}
    m = TAG_PR.match(name)
    if m and not DEVICE_WORDS.match(m.group(1)):
        found.add(int(m.group(2)))
    return sorted(found)


def git_out(path, *args):
    try:
        # No optional locks: `git status` must not refresh the index, or this
        # check itself would count as a change to the checkout.
        r = subprocess.run(["git", "--no-optional-locks", "-C", path] + list(args),
                           capture_output=True, text=True, timeout=30)
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


def clone_info(path):
    """(repo "owner/name" or "", branch or "", when the clone last changed)."""
    url = git_out(path, "config", "--get", "remote.origin.url")
    m = re.search(r"github\.com[:/]+([^/]+/[^/]+?)(?:\.git)?/?$", url)
    repo = m.group(1) if m else ""
    branch = git_out(path, "symbolic-ref", "-q", "--short", "HEAD")
    gitdir = git_out(path, "rev-parse", "--absolute-git-dir")
    touched = 0
    for f in ("HEAD", "index", os.path.join("logs", "HEAD")):
        try:
            touched = max(touched, os.path.getmtime(os.path.join(gitdir, f)))
        except OSError:
            pass
    return repo, branch, touched


def work_areas():
    """Thread work folders: one level under _threads, _wt, _dd, _tmp and
    _derived, plus the _pr<N>-ci folders, in ~/Developer/Agentic and on the
    external drive. A "pr611" run folder inside one of them (a review thread's
    pile of runs) counts on its own. Never GameScanner's."""
    out = []
    for root in work_roots():
        for sub in ("_threads", "_wt", "_dd", "_tmp", "_derived"):
            base = os.path.join(root, sub)
            try:
                entries = sorted(os.scandir(base), key=lambda e: e.name)
            except OSError:
                continue
            for e in entries:
                if not e.is_dir(follow_symlinks=False):
                    continue
                if sub == "_derived" and AC_SHARED_DD.match(e.name):
                    continue
                out.append(e.path)
                out += pr_run_folders(e.path)
        try:
            for e in sorted(os.scandir(root), key=lambda e: e.name):
                if e.is_dir(follow_symlinks=False) and re.match(r"_pr\d+", e.name, re.I):
                    out.append(e.path)
        except OSError:
            pass
    return [a for a in out if "gamescanner" not in a.lower()]


def pr_run_folders(area):
    """Folders right inside a work folder that carry their own PR number
    (review2-ci/pr611). Not checkouts: those are judged by their branch."""
    try:
        return sorted(e.path for e in os.scandir(area)
                      if e.is_dir(follow_symlinks=False) and PR_IN_NAME.search(e.name)
                      and not e.name.endswith(".xcresult")
                      and not os.path.exists(os.path.join(e.path, ".git")))
    except OSError:
        return []


def moved_shared_dd(now):
    """Shared DerivedData left on the internal disk after its job moved to the
    external drive: _derived/MangaReader* when the same name exists on the
    drive, and nothing touched the internal one for a day. A cache: the next
    build makes it again."""
    ext = external_root()
    if not ext:
        return []
    inner = os.path.join(HOME, "Developer", "Agentic", "_derived")
    out = []
    try:
        names = sorted(os.listdir(inner))
    except OSError:
        return out
    for n in names:
        a, b = os.path.join(inner, n), os.path.join(ext, "_derived", n)
        if (AC_SHARED_DD.match(n) and os.path.isdir(a) and not os.path.islink(a) and os.path.isdir(b)
                and now - newest_mtime(a) >= 86400):
            out.append((a, "moved to the external drive (%s)" % b))
    return out


def area_clones(area):
    clones = [area] if os.path.exists(os.path.join(area, ".git")) else []
    try:
        for e in os.scandir(area):
            if e.is_dir(follow_symlinks=False) and os.path.exists(os.path.join(e.path, ".git")):
                clones.append(e.path)
    except OSError:
        pass
    return clones


def judge(states, quiet=True):
    """("finished" | "open" | "unknown", why) from a list of (label, state).
    Finished only when there is at least one PR, every lookup worked and
    none is open."""
    if not states:
        return "unknown", "no pull request found for it"
    if any(s is None for _, s in states):
        return "unknown", "couldn't read %s from GitHub" % ", ".join(l for l, s in states if s is None)
    opened = [l for l, s in states if s == "OPEN"]
    if opened:
        return "open", "%s is open" % ", ".join(opened)
    if not quiet:
        return "open", "its checkout changed in the last %g hours" % (AC_QUIET_S / 3600)
    return "finished", ", ".join("%s %s" % (l, s.lower()) for l, s in states)


def area_state(area, prs, now, claims=None):
    """Is the work in this folder finished? PRs come from a claim
    (`mac_slot.py auto-clean --claim`), a "pr123" in the folder name, and the
    branches of the clones inside it."""
    states, quiet, no_pr = [], True, None
    for n in (claims or {}).get(area, []):
        states.append(("#%d" % n, prs.number(AC_REPO, n)))
    for n in pr_numbers(os.path.basename(area)):
        states.append(("#%d" % n, prs.number(AC_REPO, n)))
    for c in area_clones(area):
        repo, branch, touched = clone_info(c)
        if repo.lower() != AC_REPO.lower():
            return "unknown", "holds a checkout of another repository (%s)" % (repo or "no GitHub remote")
        if now - touched < AC_QUIET_S:
            quiet = False
        if not branch:
            # Detached (a PR's commit checked out): the PRs holding that commit.
            sha = git_out(c, "rev-parse", "HEAD")
            found = prs.commit(repo, sha) if sha else None
            if found is None:
                states.append(("commit " + sha[:8], None))
            elif found:
                states += [("#%d" % n, s) for n, s in sorted(found.items())]
            continue
        if branch in ("main", "master"):
            continue
        found = prs.branch(repo, branch)
        if found is None:
            states.append(("branch " + branch, None))
        elif not found:
            no_pr = no_pr or branch
        else:
            states += [("#%d" % n, s) for n, s in sorted(found.items())]
    seen, uniq = set(), []
    for l, s in states:
        if l not in seen:
            seen.add(l)
            uniq.append((l, s))
    verdict = judge(uniq, quiet)
    if no_pr and (not uniq or verdict[0] == "finished"):
        return "unknown", "branch %s has no pull request yet" % no_pr
    return verdict


def looks_like_derived_data(path):
    try:
        names = set(os.listdir(path))
    except OSError:
        return False
    return "Build" in names and bool(names & {"ModuleCache.noindex", "Logs", "info.plist", "Index.noindex", "SourcePackages"})


def build_output(area):
    """What a rebuild recreates inside a work folder: DerivedData folders and
    .xcresult bundles, down three levels. Never a checkout, logs or pictures,
    nor a run folder that work_areas() lists on its own."""
    if looks_like_derived_data(area):
        return [area]
    found, stack, own = [], [(area, 0)], set(pr_run_folders(area))
    while stack:
        p, d = stack.pop()
        try:
            entries = list(os.scandir(p))
        except OSError:
            continue
        for e in entries:
            if not e.is_dir(follow_symlinks=False) or e.path in own:
                continue
            if e.name.endswith(".xcresult"):
                found.append(e.path)
            elif (DD_NAME.match(e.name) or e.name.startswith("dd")) and looks_like_derived_data(e.path):
                found.append(e.path)
            elif os.path.exists(os.path.join(e.path, ".git")):
                continue  # a checkout: leave everything in it alone
            elif d + 1 < 3:
                stack.append((e.path, d + 1))
    return sorted(found)


def cleanable(area, verdict, why, now):
    """[(path, why)] of the build output that may go. Finished work: all of
    it. Work with no pull request at all: only build caches (DerivedData) that
    nothing touched for days, since the next build makes them again; its
    results stay. Open work, another repository's, or a pull request GitHub
    couldn't tell us about: nothing."""
    if verdict == "finished":
        return [(p, why) for p in build_output(area)]
    if verdict != "unknown" or "no pull request" not in why:
        return []
    return [(p, "build cache unused for %g days; %s" % (AC_ORPHAN_IDLE_S / 86400, why))
            for p in build_output(area)
            if not p.endswith(".xcresult") and now - newest_mtime(p, cap=200_000) >= AC_ORPHAN_IDLE_S]


def area_udids(area):
    """Simulator UDIDs written in a work folder's own small text files (sims
    lists, job scripts, logs), two levels down, outside checkouts, DerivedData
    and result bundles. A thread's logs name the simulators it ran on."""
    found, stack, seen = set(), [(area, 0)], 0
    while stack and seen < 600:
        p, d = stack.pop()
        try:
            entries = list(os.scandir(p))
        except OSError:
            continue
        for e in entries:
            if e.is_dir(follow_symlinks=False):
                if (d + 1 < 3 and not e.name.endswith(".xcresult") and not e.name.startswith(".")
                        and not os.path.exists(os.path.join(e.path, ".git"))
                        and not looks_like_derived_data(e.path)):
                    stack.append((e.path, d + 1))
                continue
            if not e.is_file(follow_symlinks=False):
                continue
            if not (re.search(r"udid|sim", e.name, re.I) or re.search(r"\.(txt|sh|env|log|out)$", e.name)):
                continue
            seen += 1
            try:
                if e.stat().st_size > 2_000_000:
                    continue
                with open(e.path, errors="ignore") as f:
                    found |= {u.upper() for u in UDID_ANY.findall(f.read())}
            except OSError:
                continue
    return found


def sim_owners(udid, name, areas, udids_by_area):
    """(work folders, PR numbers) a simulator belongs to: its UDID is written
    in the folder's files, its name starts with the folder's name, or its
    name carries a PR number."""
    owners = [a for a in areas if udid in udids_by_area.get(a, ())]
    low = name.lower()
    for a in areas:
        base = os.path.basename(a).lower()
        if len(base) >= 4 and a not in owners and re.match(re.escape(base) + r"[ _-]", low):
            owners.append(a)
    return owners, pr_numbers(name)


def sim_devices():
    """[{udid, name, state, lastBootedAt, dataPath}] for every simulator."""
    try:
        out = subprocess.run(["xcrun", "simctl", "list", "devices", "-j"],
                             capture_output=True, text=True, timeout=120).stdout
        return [x for v in json.loads(out)["devices"].values() for x in v]
    except Exception:
        return None


def iso_time(text):
    try:
        return time.mktime(time.strptime(text[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
    except Exception:
        return 0


def ac_busy(path, procs, cwds):
    """Why a folder can't go yet, or None."""
    jobs = path_jobs(path)
    if jobs:
        return "job #%d (%s) needs it" % (jobs[0]["ticket"], jobs[0]["cwd"])
    real = os.path.realpath(path)
    for _, _, _, cmd in procs:
        if real in cmd and "auto-clean" not in cmd:
            return "a running process names it"
    for c in cwds:
        if c == real or c.startswith(real + os.sep):
            return "a process is working in it"
    return None


def finished_checkouts(area, prs, now):
    """Checkouts in a finished folder that can go: nothing changed in their
    tracked files, their HEAD commit is in a merged or closed PR (so every
    commit is on GitHub), and nobody touched them for 24 hours."""
    out = []
    for c in area_clones(area):
        if c == area and len(area_clones(area)) > 1:
            continue
        repo, branch, touched = clone_info(c)
        if repo.lower() != AC_REPO.lower() or now - max(touched, newest_mtime(c, depth=1)) < AC_CHECKOUT_QUIET_S:
            continue
        if git_out(c, "status", "--porcelain", "--untracked-files=no"):
            continue
        sha = git_out(c, "rev-parse", "HEAD")
        held = prs.commit(repo, sha) if sha else None
        if held and all(v in ("MERGED", "CLOSED") for v in held.values()):
            out.append((c, ", ".join("#%d %s" % (n, v.lower()) for n, v in sorted(held.items()))))
    return out


def dir_gb(path):
    try:
        out = subprocess.run(["du", "-sk", path], capture_output=True, text=True, timeout=120).stdout
        return int(out.split()[0]) / 1048576
    except Exception:
        return 0.0


def erase_ci_when_low(dry, devices, st):
    """Under the low-disk mark, erase idle CI simulators, biggest first, until
    there is room again. Each CI run installs its app afresh, so an erase
    loses nothing (the CI jobs erase them every 3 days anyway)."""
    target = AC_LOW_DISK_GB + 5
    if free_gb() >= AC_LOW_DISK_GB:
        return 0
    os.makedirs(ERASED, exist_ok=True)
    now, cands = time.time(), []
    for d in devices:
        U, name = d["udid"].upper(), d.get("name", "")
        if not name.startswith("CI ") or d.get("state") != "Shutdown":
            continue
        mark = os.path.join(ERASED, U)
        if os.path.exists(mark) and now - os.path.getmtime(mark) < AC_CI_ERASE_GAP_S:
            continue
        size = dir_gb(os.path.dirname(d.get("dataPath", "")) or "/nonexistent")
        if size >= AC_CI_ERASE_MIN_GB:
            cands.append((size, U, name))
    n = 0
    for size, U, name in sorted(cands, reverse=True):
        if not dry and free_gb() >= target:
            break
        with Queue() as q:
            if [j for j in q.q["jobs"] if U in j.get("sims", []) or U in j["cmd"].upper()
                    or f"name={name}" in j["cmd"] or f'"{name}"' in j["cmd"] or f"'{name}'" in j["cmd"]]:
                ac_log("kept CI simulator %s: a job needs it" % name, dry)
                continue
            if sim_info().get(U, (None, ""))[1] != "Shutdown":
                continue
            ac_log("erase CI simulator %s (%s), %.1f GB, disk under %g GB" % (name, U, size, AC_LOW_DISK_GB), dry)
            n += 1
            if dry:
                continue
            r = subprocess.run(["xcrun", "simctl", "erase", U], capture_output=True, text=True, timeout=300)
        if r.returncode == 0:
            with open(os.path.join(ERASED, U), "w") as f:
                f.write(time.strftime("%Y-%m-%dT%H:%M:%S\n"))
        else:
            ac_log("FAILED to erase %s: %s" % (U, r.stderr.strip()))
    return n


DEVSUPPORT = re.compile(r"^(?P<model>\S+) (?P<ver>[0-9][0-9.]*)(?: \((?P<build>[^)]*)\))?")


def version_key(v):
    return tuple(int(x) for x in re.findall(r"\d+", v))


def old_device_support(base=None, now=None):
    """Xcode's copies of a device's system (iOS/tvOS/watchOS DeviceSupport)
    for versions older than the newest one of the same device model, untouched
    for 14 days. Xcode makes a fresh copy if that device ever runs it again."""
    base = base or os.path.join(HOME, "Library", "Developer", "Xcode")
    now = now or time.time()
    out = []
    for kind in ("iOS DeviceSupport", "tvOS DeviceSupport", "watchOS DeviceSupport"):
        folder = os.path.join(base, kind)
        try:
            names = os.listdir(folder)
        except OSError:
            continue
        models = {}
        for n in names:
            m = DEVSUPPORT.match(n)
            if m:
                models.setdefault(m.group("model"), []).append((version_key(m.group("ver")), n))
        for model, vers in models.items():
            vers.sort()
            for _, n in vers[:-1]:
                path = os.path.join(folder, n)
                if now - newest_mtime(path, depth=1) >= AC_DEVSUPPORT_AGE_S:
                    out.append((path, "%s has newer %s" % (model, vers[-1][1])))
    return out


def notify(title, text):
    """A Mac notification (the launchd job runs in John's login session)."""
    if sys.platform != "darwin":
        return
    script = 'display notification "%s" with title "%s"' % (text.replace('"', "'"), title.replace('"', "'"))
    subprocess.run(["osascript", "-e", script], capture_output=True, timeout=30)


def self_update(st, dry):
    """Once an hour, take the newest tools/mac_slot.py from main for the
    installed copy, if it passes its own self-test. Merged fixes then reach the
    Mac without running the installer again."""
    installed = os.path.join(AC_DIR, "mac_slot.py")
    if os.path.realpath(__file__) != os.path.realpath(installed) or os.environ.get("MAC_CLEAN_NO_UPDATE"):
        return
    try:
        import urllib.request
        with urllib.request.urlopen(AC_UPDATE_URL, timeout=30) as r:
            new = r.read()
    except Exception as e:
        ac_log("update check failed: %s" % e, dry)
        return
    with open(installed, "rb") as f:
        if f.read() == new:
            return
    tmp = installed + ".new"
    with open(tmp, "wb") as f:
        f.write(new)
    r = subprocess.run([sys.executable, tmp, "auto-clean", "--self-test"], capture_output=True, text=True, timeout=120)
    if r.returncode != 0:
        ac_log("update from main skipped: its self-test failed: %s" % (r.stdout + r.stderr).strip()[-300:], dry)
        os.remove(tmp)
        return
    os.replace(tmp, installed)
    # The queue copy every thread runs (~/Developer/Agentic/_ci/mac_slot.py)
    # follows main too. Jobs already running keep the code they started with.
    queue_copy = os.path.join(DIR, "mac_slot.py")
    shutil.copyfile(installed, queue_copy + ".new")
    os.replace(queue_copy + ".new", queue_copy)
    ac_log("updated to the newest tools/mac_slot.py from main (auto-clean and the queue copy)", dry)


def ac_clean(dry, why_now=""):
    """One cleaning pass. Returns (deleted, kept) counts."""
    now = time.time()
    prs = PullRequests()
    procs, cwds = processes(), working_dirs()
    try:
        with open(AC_OWNERS) as f:
            claims = {os.path.realpath(os.path.expanduser(k)): v for k, v in json.load(f).get("paths", {}).items()}
            f.seek(0)
            sim_claims = {k.upper(): v for k, v in json.load(f).get("sims", {}).items()}
    except (OSError, ValueError):
        claims, sim_claims = {}, {}
    before = free_gb()
    ac_log("pass started%s: %.0f GB free" % (" (%s)" % why_now if why_now else "", before), dry)
    deleted = kept = 0
    areas = work_areas()
    state = {}
    for a in areas:
        state[a] = area_state(a, prs, now, claims)
        parent = state.get(os.path.dirname(a))
        if parent and parent[0] == "open":
            state[a] = parent  # a run folder inside open work is part of it

    # 1. Build output of finished work, and build caches nobody uses any more.
    for a in areas:
        for path, why in cleanable(a, *state[a], now):
            real = os.path.realpath(path)
            reason = None
            if os.path.islink(path) or not any(real.startswith(os.path.realpath(r) + os.sep) for r in work_roots()):
                reason = "not a plain folder under ~/Developer/Agentic or the external work folder"
            elif "gamescanner" in real.lower():
                reason = "GameScanner's"
            else:
                reason = ac_busy(path, procs, cwds)
            if not reason and now - newest_mtime(path) < AC_IDLE_S:
                reason = "changed in the last %d minutes" % (AC_IDLE_S / 60)
            if reason:
                kept += 1
                ac_log("kept folder %s: %s" % (path, reason), dry)
                continue
            ac_log("delete folder %s (%s)" % (path, why), dry)
            if not dry:
                shutil.rmtree(path, ignore_errors=True)
                if os.path.exists(path):
                    ac_log("FAILED to delete %s" % path)
            deleted += 1

    # 1b. Checkouts of finished work (every commit is on GitHub), and Xcode's
    # copies of old device systems.
    extra = []
    for a in areas:
        if state[a][0] == "finished":
            extra += [(c, "checkout; " + why) for c, why in finished_checkouts(a, prs, now)]
    extra += old_device_support()
    extra += moved_shared_dd(now)
    for path, why in extra:
        reason = ac_busy(path, procs, cwds)
        if reason:
            kept += 1
            ac_log("kept folder %s: %s" % (path, reason), dry)
            continue
        ac_log("delete folder %s (%s)" % (path, why), dry)
        if not dry:
            common = git_out(path, "rev-parse", "--git-common-dir") if os.path.exists(os.path.join(path, ".git")) else ""
            shutil.rmtree(path, ignore_errors=True)
            if common and not os.path.isabs(common):
                common = ""
            if common and os.path.isdir(common) and not common.startswith(os.path.realpath(path)):
                subprocess.run(["git", "--git-dir", common, "worktree", "prune"], capture_output=True)
        deleted += 1

    # 2. Simulators of finished work.
    devices = sim_devices()
    if devices is None:
        ac_log("couldn't list simulators; none touched", dry)
        devices = []
    udids_by_area = {a: area_udids(a) for a in areas}
    unowned, mine = [], []
    for d in devices:
        U, name = d["udid"].upper(), d.get("name", "")
        if U.startswith(KEEP_UDIDS) or KEEP_NAMES.search(name):
            continue  # the maintainer's, GameScanner's, the CI runners': never
        owners, numbers = sim_owners(U, name, areas, udids_by_area)
        numbers = sorted(set(numbers) | set(sim_claims.get(U, [])))
        if not owners and not numbers:
            unowned.append(name)
            continue
        verdicts = [state[a] for a in owners]
        verdicts += [judge([("#%d" % n, prs.number(AC_REPO, n))]) for n in numbers]
        if any(v != "finished" for v, _ in verdicts):
            continue  # open or unknown work: not ours to judge, say nothing
        why = "; ".join(w for _, w in verdicts)
        reason = None
        if d.get("state") != "Shutdown":
            reason = "it is %s" % (d.get("state") or "not shut down").lower()
        else:
            jobs = sim_jobs(U, name)
            if jobs:
                reason = "job #%d (%s) needs it" % (jobs[0]["ticket"], jobs[0]["cwd"])
            elif any(U in cmd.upper() for _, _, _, cmd in procs):
                reason = "a running process names it"
            else:
                last = max(iso_time(d.get("lastBootedAt", "")),
                           newest_mtime(os.path.dirname(d.get("dataPath", "")) or "/nonexistent", depth=2))
                if now - last < AC_IDLE_S:
                    reason = "used in the last %d minutes" % (AC_IDLE_S / 60)
        if reason:
            kept += 1
            ac_log("kept simulator %s (%s): %s" % (name, U, reason), dry)
            continue
        ac_log("delete simulator %s (%s) (%s)" % (name, U, why), dry)
        if not dry:
            r = simctl_delete(U)
            if r.returncode != 0:
                ac_log("FAILED to delete simulator %s: %s" % (U, r.stderr.strip()))
            else:
                mine.append(U)
        deleted += 1

    # 3. What it left alone, and what went missing without it.
    waiting = sorted("%s (%s)" % (os.path.basename(a), w) for a, (v, w) in state.items() if v == "open" and build_output(a))
    if waiting:
        ac_log("waiting for their pull request: " + "; ".join(waiting), dry)
    unknown = sorted((os.path.relpath(a, AGENTIC) if a.startswith(AGENTIC + os.sep) else a)
                     for a, (v, w) in state.items() if v == "unknown" and build_output(a))
    if unknown:
        ac_log("no pull request found, left alone: " + ", ".join(unknown), dry)
    if unowned:
        ac_log("simulators with no thread, left alone: " + ", ".join(sorted(unowned)), dry)
    st = ac_load_state()
    if devices:
        erase_ci_when_low(dry, devices, st)
        known = st.get("sims", {})
        gone = [(u, n) for u, n in known.items() if u not in {d["udid"].upper() for d in devices}]
        for u, n in gone:
            ac_log("NOTE simulator %s (%s) is gone and this cleanup did not delete it" % (n, u), dry)
        # Remember what exists now, so the next pass can tell what vanished
        # in between (not counting what this pass deleted itself).
        st["sims"] = {d["udid"].upper(): d.get("name", "") for d in devices if d["udid"].upper() not in mine}
    left = free_gb()
    if left < AC_LOW_DISK_GB and not dry and time.time() - st.get("notified", 0) >= AC_NOTIFY_EVERY_S:
        notify("Mac disk low: %.0f GB free" % left,
               "The automatic cleanup found nothing more it may delete. Ask Claude for a disk list.")
        st["notified"] = time.time()
    ac_save_state(st)
    ac_log("pass done: %d %s, %d kept for now, %.0f GB free" % (
        deleted, "would be deleted" if dry else "deleted", kept, left), dry)
    return deleted, kept


def ac_reap(dry, st):
    """Stop xcodebuild jobs that hold a slot but have done nothing for 15
    minutes: no CPU used by the job or its simulator, nothing written to its
    DerivedData or result bundle. The queue's wrapper then frees the slot
    and shuts the simulator down; the half-written result bundle is removed."""
    now = time.time()
    with Queue() as q:
        jobs = [j for j in q.q["jobs"] if j.get("started")]
    procs = processes()
    samples, old = {}, st.get("jobs", {})
    for j in jobs:
        if "gamescanner" in (j["cwd"] + j["cmd"]).lower():
            continue
        tree = subtree(j["pid"], procs)
        builds = [p for p, _, _, cmd in procs if p in tree and re.search(r"(^|/)xcodebuild( |$)", cmd)]
        if not builds:
            continue
        sims = [u.upper() for u in j.get("sims", [])] + [u.upper() for u in UDID_ANY.findall(j["cmd"])]
        cpu = sum(c for p, _, c, cmd in procs if p in tree or any(u in cmd.upper() for u in sims))
        words = j["cmd"].split()
        bundles = [os.path.join(j["cwd"], words[i + 1]) for i, w in enumerate(words[:-1]) if w == "-resultBundlePath"]
        wrote = max([newest_mtime(p, depth=4) for p in j.get("dds", []) + bundles] or [0])
        key = str(j["ticket"])
        prev = old.get(key)
        # A long gap between checks means the Mac slept: start counting again,
        # so a job isn't called hung for the time the lid was closed.
        awake = prev and now - prev.get("seen", prev["t"]) < 2 * AC_TICK_S + 60
        if awake and cpu - prev["cpu"] < AC_HANG_CPU_S and wrote <= prev["wrote"]:
            samples[key] = dict(prev, seen=now)  # still idle since prev["t"]
        else:
            samples[key] = {"t": now, "seen": now, "cpu": cpu, "wrote": wrote}
        idle = now - samples[key]["t"]
        if idle < AC_HANG_S:
            continue
        ac_log("stop hung job #%s (%s): xcodebuild idle for %d minutes, %s" % (
            key, j["cwd"], idle / 60, j["cmd"][:100]), dry)
        if dry:
            continue
        for p in builds:
            try:
                os.kill(p, signal.SIGTERM)
            except OSError:
                pass
        for _ in range(20):
            if not any(alive(p) for p in builds):
                break
            time.sleep(1)
        for p in builds:
            if alive(p):
                try:
                    os.kill(p, signal.SIGKILL)
                except OSError:
                    pass
        for b in bundles:
            if b.endswith(".xcresult") and os.path.isdir(b):
                shutil.rmtree(b, ignore_errors=True)
                ac_log("removed its result bundle %s" % b)
        samples.pop(key, None)
    st["jobs"] = samples


def ac_plist(python, script):
    return {
        "Label": AC_LABEL,
        "ProgramArguments": [python, script, "auto-clean", "--tick"],
        "StartInterval": AC_TICK_S,
        "RunAtLoad": False,
        "ProcessType": "Background",
        "LowPriorityIO": True,
        "StandardOutPath": os.path.join(AC_DIR, "launchd.log"),
        "StandardErrorPath": os.path.join(AC_DIR, "launchd.log"),
        "EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"},
    }


def ac_install():
    """Copy this script next to the queue, register the launchd job, and
    print a dry run. The job checks every 5 minutes (free disk, hung jobs)
    and cleans once an hour, or right away under 30 GB free."""
    os.makedirs(AC_DIR, exist_ok=True)
    script = os.path.join(AC_DIR, "mac_slot.py")
    if os.path.realpath(__file__) != os.path.realpath(script):
        shutil.copyfile(os.path.realpath(__file__), script)
    python = "/usr/bin/python3" if os.path.exists("/usr/bin/python3") else sys.executable
    plist = os.path.join(HOME, "Library", "LaunchAgents", AC_LABEL + ".plist")
    os.makedirs(os.path.dirname(plist), exist_ok=True)
    with open(plist, "wb") as f:
        plistlib.dump(ac_plist(python, script), f)
    domain = "gui/%d" % os.getuid()
    subprocess.run(["launchctl", "bootout", domain + "/" + AC_LABEL], capture_output=True)
    r = subprocess.run(["launchctl", "bootstrap", domain, plist], capture_output=True, text=True)
    if r.returncode != 0:
        print("launchctl couldn't load %s: %s" % (plist, r.stderr.strip()))
        return 1
    st = ac_load_state()
    st.update({"installed": time.time(), "dry_runs_left": 1, "last_full": time.time(), "last_low": 0})
    ac_save_state(st)
    os.environ["MAC_CLEAN_ECHO"] = "1"
    print("Installed. Dry run (nothing is deleted this time):\n")
    ac_clean(dry=True, why_now="dry run at install")
    st = ac_load_state()
    st["dry_runs_left"] = 0
    ac_save_state(st)
    print("\nFrom the next hourly pass it deletes what this run listed under \"delete\".")
    print("Log: %s" % AC_LOG)
    print("Keep it in dry run: touch %s" % os.path.join(AC_DIR, "dry-run"))
    print("Remove it:          python3 %s auto-clean --uninstall" % script)
    return 0


def ac_uninstall():
    plist = os.path.join(HOME, "Library", "LaunchAgents", AC_LABEL + ".plist")
    subprocess.run(["launchctl", "bootout", "gui/%d/%s" % (os.getuid(), AC_LABEL)], capture_output=True)
    if os.path.exists(plist):
        os.remove(plist)
    print("Automatic cleanup removed. The log stays at %s" % AC_LOG)
    return 0


def ac_claim(argv):
    """auto-clean --claim <PR number> <simulator UDID | folder>...: say which
    pull request a simulator or folder belongs to, when its name doesn't."""
    if len(argv) < 2 or not argv[0].lstrip("#").isdigit():
        print("usage: mac_slot.py auto-clean --claim <PR number> <simulator UDID | folder>...")
        return 2
    n = int(argv[0].lstrip("#"))
    with Queue():  # the queue lock also guards owners.json
        try:
            with open(AC_OWNERS) as f:
                d = json.load(f)
        except (OSError, ValueError):
            d = {}
        for x in argv[1:]:
            if UDID.match(x):
                d.setdefault("sims", {}).setdefault(x.upper(), [])
                if n not in d["sims"][x.upper()]:
                    d["sims"][x.upper()].append(n)
            else:
                p = os.path.realpath(os.path.expanduser(x))
                d.setdefault("paths", {}).setdefault(p, [])
                if n not in d["paths"][p]:
                    d["paths"][p].append(n)
        with open(AC_OWNERS + ".tmp", "w") as f:
            json.dump(d, f, indent=1)
        os.replace(AC_OWNERS + ".tmp", AC_OWNERS)
    print("claimed for #%d: %s" % (n, ", ".join(argv[1:])))
    return 0


def auto_clean(argv):
    if "--self-test" in argv:
        return ac_self_test()
    if "--install" in argv:
        return ac_install()
    if "--uninstall" in argv:
        return ac_uninstall()
    if "--claim" in argv:
        return ac_claim(argv[argv.index("--claim") + 1:])
    if "--status" in argv:
        st = ac_load_state()
        loaded = subprocess.run(["launchctl", "print", "gui/%d/%s" % (os.getuid(), AC_LABEL)],
                                capture_output=True).returncode == 0
        print("launchd job: %s" % ("loaded" if loaded else "not installed"))
        print("mode: %s" % ("dry run" if os.path.exists(os.path.join(AC_DIR, "dry-run")) or st.get("dry_runs_left") else "live"))
        if st.get("last_full"):
            print("last hourly pass: %s" % time.strftime("%Y-%m-%d %H:%M", time.localtime(st["last_full"])))
        print("free disk: %.0f GB. Log: %s" % (free_gb(), AC_LOG))
        return 0
    os.makedirs(AC_DIR, exist_ok=True)
    lock = open(os.path.join(AC_DIR, "lock"), "a+")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0  # another pass is still running
    st = ac_load_state()
    forced_dry = ("--dry-run" in argv or os.environ.get("MAC_CLEAN_DRY") == "1"
                  or os.path.exists(os.path.join(AC_DIR, "dry-run")))
    dry = forced_dry or bool(st.get("dry_runs_left"))
    now = time.time()
    if "--tick" not in argv:
        ac_reap(dry, st)
        ac_save_state(st)
        ac_clean(dry, "by hand")
        return 0
    # The launchd tick: watch for hung jobs every time, clean hourly or when
    # the disk is low.
    ac_reap(dry, st)
    ac_save_state(st)
    low = free_gb() < AC_LOW_DISK_GB
    due = now - st.get("last_full", 0) >= AC_FULL_EVERY_S
    if due or (low and now - st.get("last_low", 0) >= AC_LOW_DISK_EVERY_S):
        if due:
            self_update(st, dry)
        ac_clean(dry, "hourly" if due else "free disk under %g GB" % AC_LOW_DISK_GB)
        st = ac_load_state()
        st["last_low"] = now
        if due:
            st["last_full"] = now
            if st.get("dry_runs_left") and not forced_dry:
                st["dry_runs_left"] -= 1
        ac_save_state(st)
    return 0


def ac_self_test():
    """python3 tools/mac_slot.py auto-clean --self-test (runs on Linux, in UI lint)."""
    import tempfile
    assert pr_numbers("PR292v3 Apple TV") == [292] and pr_numbers("_pr168-ci") == [168]
    assert pr_numbers("pr228-logs") == [228] and pr_numbers("PR299 iPhone") == [299]
    assert pr_numbers("sprint12") == [] and pr_numbers("iPhone 17 Pro") == [] and pr_numbers("iPhone16 Pro") == []
    assert pr_numbers("LKP286 iPad mini") == [286] and pr_numbers("Index222 iPhone 18 Pro") == [222]
    assert pr_numbers("iPad mini A17") == [] and pr_numbers("epub-iphone17") == [] and pr_numbers("Apple TV 4K") == []
    assert version_key("27.2.1") > version_key("27.0.1") > version_key("26.5")
    assert cpu_seconds("1:02.50") == 62.5 and cpu_seconds("1:02:03") == 3723 and cpu_seconds("2-00:00:01") == 172801
    assert judge([])[0] == "unknown"
    assert judge([("#1", "MERGED"), ("#2", "CLOSED")])[0] == "finished"
    assert judge([("#1", "MERGED"), ("#2", "OPEN")])[0] == "open"
    assert judge([("#1", "MERGED"), ("#2", None)])[0] == "unknown"
    assert judge([("#1", "MERGED")], quiet=False)[0] == "open"
    for name in ("John's iPhone", "GameScanner iPad", "CI Apple TV 3", "Apple TV", "iPhone 18 Pro Max", "iPhone 17",
                 "iPad mini (A20 Pro)", "checklist iPad mini"):
        assert KEEP_NAMES.search(name), name
    for name in ("PR292v3 Apple TV", "switch-rows iPhone", "vpinch iPad mini"):
        assert not KEEP_NAMES.search(name), name
    areas = ["/x/_threads/switch-rows", "/x/_threads/ondeck", "/x/_wt/pr299"]
    by = {"/x/_threads/ondeck": {"AAAAAAAA-0000-0000-0000-000000000000"}}
    assert sim_owners("B", "switch-rows iPad 13", areas, by) == (["/x/_threads/switch-rows"], [])
    assert sim_owners("AAAAAAAA-0000-0000-0000-000000000000", "odd name", areas, by) == (["/x/_threads/ondeck"], [])
    assert sim_owners("B", "PR299 iPhone", areas, by) == (["/x/_wt/pr299"], [299])
    assert sim_owners("B", "iPhone 16 Pro", areas, by) == ([], [])
    calls = []

    def fake(args):
        calls.append(args)
        if args[:2] == ["pr", "view"]:
            return {"292": {"state": "MERGED"}, "299": {"state": "OPEN"}}.get(args[2])
        return None
    prs = PullRequests(fake)
    assert prs.number("o/r", 292) == "MERGED" and prs.number("o/r", 299) == "OPEN" and prs.number("o/r", 5) is None
    assert prs.number("o/r", 292) == "MERGED" and len(calls) == 3  # looked up once
    with tempfile.TemporaryDirectory() as t:
        mk = lambda *p: os.makedirs(os.path.join(t, *p), exist_ok=True)
        mk("pr292", "dd", "Build"); mk("pr292", "dd", "Logs"); mk("pr292", "repo", ".git"); mk("pr292", "repo", "dd", "Build")
        mk("pr292", "repo", "dd", "Logs"); mk("pr292", "results", "a.xcresult"); mk("pr292", "shots"); mk("pr292", "ddnotes")
        area = os.path.join(t, "pr292")
        assert build_output(area) == [os.path.join(area, "dd"), os.path.join(area, "results", "a.xcresult")], build_output(area)
        # A checkout that isn't this repository's makes the whole folder unknown.
        assert area_state(area, prs, time.time())[0] == "unknown"
        shutil.rmtree(os.path.join(area, "repo"))
        assert area_state(area, prs, time.time()) == ("finished", "#292 merged")
        mk("pr299", "Build"); mk("pr299", "ModuleCache.noindex")
        assert build_output(os.path.join(t, "pr299")) == [os.path.join(t, "pr299")]
        assert area_state(os.path.join(t, "pr299"), prs, time.time())[0] == "open"
        mk("mystery", "dd", "Build")
        assert area_state(os.path.join(t, "mystery"), prs, time.time())[0] == "unknown"
        # Work with no pull request loses only its build cache, once it's old.
        now, mystery = time.time(), os.path.join(t, "mystery")
        mk("mystery", "a.xcresult"); mk("mystery", "pr292-run", "dd", "Build"); mk("mystery", "pr292-run", "dd", "Logs")
        mk("mystery", "dd", "Logs")
        dd, later = os.path.join(mystery, "dd"), now + AC_ORPHAN_IDLE_S + 60
        assert build_output(mystery) == [os.path.join(mystery, "a.xcresult"), dd], build_output(mystery)
        none = judge([])
        assert cleanable(mystery, *none, now) == [] and [p for p, _ in cleanable(mystery, *none, later)] == [dd]
        for v in (("open", "#1 is open"), judge([("#1", None)]), ("unknown", "holds a checkout of another repository (o/r)")):
            assert cleanable(mystery, *v, later) == [], v
        # A run folder with its own PR number is judged by that PR.
        run = os.path.join(mystery, "pr292-run")
        assert pr_run_folders(mystery) == [run] and area_state(run, prs, now) == ("finished", "#292 merged")
        assert cleanable(run, *area_state(run, prs, now), now) == [(os.path.join(run, "dd"), "#292 merged")]
        old = time.time() - 7200
        os.utime(os.path.join(area, "dd"), (old, old))
        assert newest_mtime(os.path.join(area, "dd")) > old  # children are newer
    def fake2(args):
        if args[0] == "api" and args[1].endswith("/aaa/pulls"):
            return [{"number": 198, "state": "closed", "merged_at": "2026-12-02"}]
        if args[0] == "api" and args[1].endswith("/bbb/pulls"):
            return [{"number": 264, "state": "open", "merged_at": None}]
        if args[0] == "api":
            return []
        return None
    p2 = PullRequests(fake2)
    assert p2.commit("o/r", "aaa") == {198: "MERGED"} and p2.commit("o/r", "bbb") == {264: "OPEN"}
    assert p2.commit("o/r", "ccc") == {}
    with tempfile.TemporaryDirectory() as t:
        old = time.time() - 30 * 86400
        for n in ("iPhone17,1 27.0.1 (24A446)", "iPhone17,1 27.2.1 (24B156)", "iPad14,10 27.2.1 (24B156)",
                  "iPhone17,1 26.5 (23F1)"):
            d = os.path.join(t, "iOS DeviceSupport", n)
            os.makedirs(d)
            os.utime(d, (old, old))
        got = sorted(os.path.basename(p) for p, _ in old_device_support(t))
        assert got == ["iPhone17,1 26.5 (23F1)", "iPhone17,1 27.0.1 (24A446)"], got
        recent = os.path.join(t, "iOS DeviceSupport", "iPhone17,1 26.5 (23F1)")
        os.utime(recent, None)
        assert [os.path.basename(p) for p, _ in old_device_support(t)] == ["iPhone17,1 27.0.1 (24A446)"]
        os.makedirs(os.path.join(t, "w", "logs"))
        with open(os.path.join(t, "w", "logs", "run.log"), "w") as f:
            f.write("-destination id=11111111-2222-3333-4444-555555555555\n")
        os.makedirs(os.path.join(t, "w", "repo", ".git"))
        with open(os.path.join(t, "w", "repo", "x.txt"), "w") as f:
            f.write("99999999-2222-3333-4444-555555555555")
        assert area_udids(os.path.join(t, "w")) == {"11111111-2222-3333-4444-555555555555"}
    global EXTERNAL_FILE
    saved = EXTERNAL_FILE
    with tempfile.TemporaryDirectory() as t:
        EXTERNAL_FILE = os.path.join(t, "external")
        assert external_root() is None  # no file
        with open(EXTERNAL_FILE, "w") as f:
            f.write("/Volumes/NoSuchDrive-mac-slot-test/Developer/Agentic\n")
        assert external_root() is None and not os.path.exists("/Volumes/NoSuchDrive-mac-slot-test")
        with open(EXTERNAL_FILE, "w") as f:
            f.write(os.path.join(t, "ext"))
        if shutil.disk_usage(t).free / 1e9 >= EXTERNAL_MIN_FREE_GB:
            assert external_root() == os.path.join(t, "ext")
            assert where("derived") == os.path.join(t, "ext", "_derived") and os.path.isdir(where("threads"))
    EXTERNAL_FILE = saved
    p = ac_plist("/usr/bin/python3", "/x/mac_slot.py")
    assert p["StartInterval"] == 300 and p["ProgramArguments"][-2:] == ["auto-clean", "--tick"]
    print("auto-clean self-test passed")
    return 0


def dd_self_test():
    import tempfile
    with tempfile.TemporaryDirectory() as t:
        home = os.path.join(t, "home")
        repo = os.path.join(home, "Developer", "Agentic", "repo")
        os.makedirs(os.path.join(repo, ".git"))
        dd = os.path.join(home, "Developer", "Agentic", "_derived", "x")
        os.makedirs(os.path.join(dd, "Build"))
        odd = os.path.join(t, "photos")
        os.makedirs(odd)
        open(os.path.join(odd, "a.jpg"), "w").close()
        empty = os.path.join(t, "empty")
        os.makedirs(empty)
        cases = [
            (repo, repo, False),            # --dd . inside a checkout
            (os.path.dirname(repo), repo, False),  # a parent of the working folder
            (home, t, False),               # the home folder
            (os.sep, t, False),             # /
            (odd, repo, False),             # a folder that isn't DerivedData
            (repo, t, False),               # a checkout elsewhere
            (dd, repo, True),               # a real DerivedData
            (empty, repo, True),            # an empty one (xcodebuild hadn't written yet)
            (os.path.join(t, "missing"), repo, True),
        ]
        bad = [(p, c, ok) for p, c, ok in cases if (dd_refusal(p, c, home) is None) != ok]
        for p, c, ok in bad:
            print(f"FAIL dd_refusal({p!r}, cwd={c!r}) should {'allow' if ok else 'refuse'}: {dd_refusal(p, c, home)}")
        if bad:
            return 1
    print("--dd guard self-test passed")
    return 0


def moved_sim_self_test():
    import tempfile
    u = "0123ABCD-0000-4000-8000-00000000ABCD"
    with tempfile.TemporaryDirectory() as t:
        devices = os.path.join(t, "home", "Devices")
        drive = os.path.join(t, "drive", "CoreSimulator", "Devices")
        os.makedirs(devices)
        os.makedirs(os.path.join(drive, u, "data"))
        os.symlink(os.path.join(drive, u), os.path.join(devices, u))
        other = "0123ABCD-0000-4000-8000-00000000FFFF"
        os.makedirs(os.path.join(devices, other))
        fails = []
        target = moved_sim_target(u, devices)
        if target != os.path.realpath(os.path.join(drive, u)):
            fails.append("moved sim target not found: %r" % target)
        if moved_sim_target(other, devices) is not None:
            fails.append("ordinary sim reported as moved")
        if remove_moved_sim(u, target, devices):
            fails.append("removed drive data while the link still existed")
        os.unlink(os.path.join(devices, u))  # what simctl delete does
        if not remove_moved_sim(u, target, devices) or os.path.exists(target):
            fails.append("drive data left behind after delete")
        odd = os.path.join(t, "photos")
        os.makedirs(odd)
        if remove_moved_sim(u, odd, devices) or not os.path.isdir(odd):
            fails.append("removed a folder that isn't a simulator")
        for f in fails:
            print("FAIL " + f)
        if fails:
            return 1
    print("moved-simulator delete self-test passed")
    return 0


def signal_self_test():
    """A job stopped while it holds the queue lock leaves the line, and the
    line stays open. `alarm` ends a child that locks itself out."""
    import tempfile
    global DIR, STATE, LOCK
    keep = DIR, STATE, LOCK
    with tempfile.TemporaryDirectory() as t:
        DIR, STATE, LOCK = t, os.path.join(t, "queue.json"), os.path.join(t, "queue.lock")
        try:
            for sig in Queue.STOP:
                pid = os.fork()
                if pid == 0:
                    signal.signal(signal.SIGALRM, signal.SIG_DFL)
                    signal.alarm(10)

                    def stop(*_):
                        with Queue() as q:
                            q.q["jobs"] = []
                        os._exit(7)
                    signal.signal(sig, stop)
                    with Queue() as q:
                        q.q["jobs"].append({"ticket": 1, "pid": os.getpid()})
                        os.kill(os.getpid(), sig)
                        time.sleep(0.05)
                    os._exit(1)  # the signal got lost
                code = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
                if code != 7:
                    print(f"FAIL {signal.Signals(sig).name} while holding the queue: exit {code}"
                          " (-14: it locked itself out)")
                    return 1
                with open(STATE) as f:
                    if json.load(f)["jobs"]:
                        print(f"FAIL {signal.Signals(sig).name}: the stopped job stayed in the line")
                        return 1
        finally:
            DIR, STATE, LOCK = keep
    print("queue signal self-test passed")
    return 0


def held_back_self_test():
    on = {"started": 1, "dds": ["/d/a"], "sims": ["A", "B"]}
    for job, want in (({"dds": ["/d/b"], "sims": ["B"]}, "simulator"), ({"dds": ["/d/a/x"], "sims": ["C"]}, "DerivedData"),
                      ({"dds": ["/d/b"], "sims": ["C"]}, None), ({}, None)):
        if held_back(job, [on, job]) != want or held_back(job, [dict(on, started=None), job]):
            print(f"FAIL held_back({job}): {held_back(job, [on, job])}")
            return 1
    print("busy simulator self-test passed")
    return 0


def simulator_app_self_test():
    from unittest import mock
    off, on, test = {"A": ("a", "Shutdown")}, {"A": ("a", "Booted")}, {"started": 1, "lane": "test"}
    for sims, jobs, quits in ((off, [], True), (off, [dict(test, started=None)], True),
                              (off, [test], False), (on, [], False), ({}, [], False)):  # {}: simctl failed
        with mock.patch(f"{__name__}.sim_info", return_value=sims), mock.patch("subprocess.run") as ran:
            quit_leftover_simulator_app(jobs)
        if ran.called != quits:
            print(f"FAIL Simulator app quit={ran.called} with {sims}, {jobs}")
            return 1
    app = "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator"
    if not re.search(THREAD_SIM_APP, app + " -CurrentDeviceUDID X") or re.search(THREAD_SIM_APP, app):
        print("FAIL Simulator app: must match a thread's launch only")
        return 1
    print("leftover Simulator app self-test passed")
    return 0


def quiet_self_test():
    ios, tv = "com.apple.CoreSimulator.SimRuntime.iOS-27-2", "com.apple.CoreSimulator.SimRuntime.tvOS-27-2"
    dev = lambda u, name, state="Booted": {"udid": u, "name": name, "state": state}
    devices = {ios: [dev("A1", "CI iPhone"), dev("A2", "CI iPad mini", "Shutdown"), dev("A3", "GameScanner iPhone"),
                     dev("07BBADF0-1", "iPhone 17 Pro"), dev("A4", "another job's"), dev("A5", "iPhone 18 Pro")], tv: [dev("B1", "CI Apple TV")]}
    mine = {"A1", "A2", "A3", "07BBADF0-1", "A5", "B1"}
    # GitHub's runners have only stock simulators, so none is kept there.
    for on_mac, want in ((True, ["A1"]), (False, ["A1", "A3", "07BBADF0-1", "A5"])):
        got = quiet_wanted(mine, devices, on_mac)
        if got != (want, ["A2"]):
            print(f"FAIL quiet_wanted on_mac={on_mac}: {got}")
            return 1
    print("quiet simulators self-test passed")
    return 0


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "self-test":
        # Runs on Linux in CI's UI lint job: a broken mac_slot.py would
        # otherwise merge and then fail every Mac job.
        return dd_self_test() or moved_sim_self_test() or signal_self_test() or held_back_self_test() or simulator_app_self_test() or quiet_self_test() or ac_self_test()
    if len(sys.argv) == 3 and sys.argv[1] == "in-use":
        return in_use(sys.argv[2])
    if len(sys.argv) >= 3 and sys.argv[1] == "delete-sim":
        return delete_sims(sys.argv[2:])
    if len(sys.argv) >= 3 and sys.argv[1] == "quiet-sims":
        quiet_sims(sys.argv[2:])
        return 0
    if len(sys.argv) >= 3 and sys.argv[1] == "erase-sims":
        return erase_sims(sys.argv[2:])
    if len(sys.argv) == 3 and sys.argv[1] == "where" and sys.argv[2] in WHERE_KINDS:
        print(where(sys.argv[2]))
        return 0
    if len(sys.argv) >= 2 and sys.argv[1] == "auto-clean":
        return auto_clean(sys.argv[2:])
    if len(sys.argv) < 2 or sys.argv[1] not in ("run", "build", "status"):
        print(__doc__)
        return 2
    if sys.argv[1] == "status":
        status()
        return 0
    return run(sys.argv[2:], "build" if sys.argv[1] == "build" else "test")


if __name__ == "__main__":
    sys.exit(main())
