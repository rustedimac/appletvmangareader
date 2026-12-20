#!/usr/bin/env python3
"""Run the checklist tours on the Mac, never in CI (docs/TESTING_GUIDE.md,
"Checklist tours").

    tools/checklist_run.py [--devices "iPhone,iPad Pro 13,iPad mini"] [--out DIR] [TourClass ...]

Builds the iOS app once (`mac_slot.py build`), then runs the tours
(App/UITests-iOS/Tour*UITests.swift, or the classes named) on each
device's own "checklist <device>" simulator through the simulator queue
(`mac_slot.py run`, which boots it and shuts it down), one device at a
time. Makes a missing simulator on the newest iOS runtime; never touches
any other simulator. Writes to DIR (default
~/Developer/Agentic/_threads/checklist/runs/<UTC time>):
  <device>/tours.xcresult, <device>/shots/ (tools/ci_shots.py: a folder
  per tour with each stop's screenshot and element tree, and index.md),
  results.json  {"commit", "devices": {device: {"Class/test": result}}}
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
DEVICE_TYPE = {"iPhone": r"^iPhone \d+ Pro$", "iPad Pro 13": r"^iPad Pro 13", "iPad mini": r"^iPad mini"}


def sh(*cmd, **kw):
    return subprocess.run(cmd, check=True, text=True, capture_output=True, **kw).stdout


def simulator(device):
    """UDID of "checklist <device>", made on the newest iOS runtime if missing."""
    name = f"checklist {device}"
    for runtime, sims in json.loads(sh("xcrun", "simctl", "list", "devices", "-j"))["devices"].items():
        for s in sims:
            if "iOS" in runtime and s["name"] == name and s.get("isAvailable", True):
                return s["udid"]
    # Newest runtime that runs this device: a model-only runtime (e.g. the
    # foldable's) can share the newest version number.
    runtimes = [(r, [t for t in r["supportedDeviceTypes"] if re.search(DEVICE_TYPE[device], t["name"])])
                for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "iOS", "-j"))["runtimes"] if r["isAvailable"]]
    runtimes = [(r, t) for r, t in runtimes if t]
    if not runtimes:
        sys.exit(f"No iOS runtime runs a {device} simulator")
    runtime, types = max(runtimes, key=lambda rt: [int(p) for p in rt[0]["version"].split(".")])
    kind = max(types, key=lambda t: t["name"])["identifier"]
    return sh("xcrun", "simctl", "create", name, kind, runtime["identifier"]).strip()


def results(bundle):
    """{"Class/test": "Passed" | "Failed" | "Skipped" ...} from a result bundle."""
    out = {}

    def walk(nodes, cls=""):
        for n in nodes:
            if n.get("nodeType") == "Test Suite":
                walk(n.get("children", []), n["name"])
            elif n.get("nodeType") == "Test Case":
                out[f"{cls}/{n['name'].rstrip('()')}"] = n.get("result", "?")
            else:
                walk(n.get("children", []), cls)

    try:
        walk(json.loads(sh("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)))["testNodes"])
    except (subprocess.CalledProcessError, json.JSONDecodeError, KeyError):
        pass
    return out


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--devices", default="iPhone,iPad Pro 13,iPad mini")
    p.add_argument("--out")
    p.add_argument("tours", nargs="*")
    a = p.parse_args()
    tours = a.tours or sorted(f.stem for f in (ROOT / "App/UITests-iOS").glob("Tour*UITests.swift"))
    out = pathlib.Path(a.out or os.path.expanduser("~/Developer/Agentic/_threads/checklist/runs/")
                       + datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d-%H%M"))
    out.mkdir(parents=True, exist_ok=True)
    commit = sh("git", "-C", str(ROOT), "rev-parse", "--short", "HEAD").strip()
    slot = [sys.executable, str(TOOLS / "mac_slot.py")]
    dd = sh(*slot, "where", "derived").strip() + "/checklist"

    subprocess.run(["xcodegen", "generate"], cwd=ROOT, check=True)
    subprocess.run([*slot, "build", "--lock", dd, "--", "xcodebuild", "build-for-testing",
                    "-project", "MangaReader.xcodeproj", "-scheme", "MangaReaderiOS",
                    "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", dd,
                    "ARCHS=arm64", "CODE_SIGNING_ALLOWED=NO", "-quiet"], cwd=ROOT, check=True)
    xctestrun = next(pathlib.Path(dd, "Build/Products").glob("*iphonesimulator*.xctestrun"))

    report = {"commit": commit, "devices": {}}
    for device in a.devices.split(","):
        udid = simulator(device)
        folder = out / device.replace(" ", "-")
        folder.mkdir(exist_ok=True)
        bundle = folder / "tours.xcresult"
        subprocess.run([*slot, "run", "--sim", udid, "--lock", dd, "--", "xcodebuild", "test-without-building",
                        "-xctestrun", str(xctestrun), "-destination", f"id={udid}", "-resultBundlePath", str(bundle),
                        *[f"-only-testing:MangaReaderiOSUITests/{t}" for t in tours]],
                       cwd=ROOT, env={**os.environ, "TEST_RUNNER_CHECKLIST_TOURS": "1"})
        with tempfile.TemporaryDirectory() as tmp:
            if subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle),
                               "--output-path", tmp]).returncode == 0:
                subprocess.run([sys.executable, str(TOOLS / "ci_shots.py"), tmp, str(folder / "shots")])
        report["devices"][device] = results(bundle)
    (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    print(out)


if __name__ == "__main__":
    main()
