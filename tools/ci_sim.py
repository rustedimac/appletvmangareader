#!/usr/bin/env python3
"""Pick (or make) the simulator a CI test job runs on, and print its UDID.

  ci_sim.py "Apple TV" | "iPhone" | "iPad Pro 13" | "iPad mini"

Used by the daily full run (.github/workflows/daily.yml); the same rules as
the PR jobs in ci.yml:
  - On the Mac (runner.environment self-hosted, CI_MAC=1) and on GitHub's
    xcode-27 image: a dedicated "CI <kind><N>" simulator (N from the runner
    name, " 2" for runner ...-2) on the newest runtime this Xcode can run,
    made again when a newer runtime is installed. Never the maintainer's
    own simulators.
  - On GitHub, an Apple TV is the newest existing tvOS simulator (a 4K one
    first), as in ci.yml's tvOS job.
  - iPhones: a plain numbered model (iPhone-18, iPhone-18-Pro), judged by
    the device type ID, never an Air, e, Plus, Max or the foldable.
  - CI_SIM_OS=26 (the daily run's minimum-OS job): only that major OS
    version's runtimes, newest first, on a "CI <kind> 26<N>" simulator, on
    the Mac and on GitHub alike (Apple TV too).
Prints nothing and exits 1 when no simulator fits.
"""
import json
import os
import re
import subprocess
import sys


def sh(*a):
    return subprocess.check_output(["xcrun", "simctl", *a], text=True)


def ver(s):
    return tuple(int(p) for p in s.split(".")[:2])


def main():
    kind = sys.argv[1]
    tv = kind == "Apple TV"
    plat = "tvOS" if tv else "iOS"
    mac = os.environ.get("CI_MAC") == "1"
    rn = os.environ.get("RUNNER_NAME", "").rsplit("-", 1)[-1]
    n = f" {rn}" if rn.isdigit() else ""
    sdk = subprocess.check_output(
        ["xcrun", "--sdk", "appletvsimulator" if tv else "iphonesimulator", "--show-sdk-version"], text=True).strip()
    devs = json.loads(sh("list", "devices", "-j"))["devices"]
    major = os.environ.get("CI_SIM_OS", "")
    if tv and not mac and not major:
        c = [(r, x) for r, v in devs.items() if "tvOS" in r for x in v if x.get("isAvailable", True)]
        c.sort(key=lambda t: (t[0], "4K" in t[1]["name"]))
        if not c:
            return 1
        print(c[-1][1]["udid"])
        return 0
    rts = [r for r in json.loads(sh("list", "runtimes", plat, "-j"))["runtimes"]
           if r["isAvailable"] and ver(r["version"]) <= ver(sdk)
           and (not major or r["version"].split(".")[0] == major)]
    if not rts:
        if major:
            print(f"No {plat} {major}.x simulator runtime here; install one in Xcode > Settings > Components.",
                  file=sys.stderr)
        return 1
    # Device-specific runtimes (like iOS-27-2-iPhone19-4) share the version
    # number but run one model; prefer the general one.
    rt = max(rts, key=lambda r: (ver(r["version"]), len(r.get("supportedDeviceTypes", []))))
    if tv:
        want = "com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K-3rd-generation-4K"
    else:
        std = lambda t: not t["name"].startswith("iPhone") or re.search(r"\.iPhone-\d+(-Pro)?$", t["identifier"]) is not None
        num = lambda t: int(m.group()) if (m := re.search(r"\d+", t["name"])) else 0
        types = sorted((t for t in rt["supportedDeviceTypes"] if t["name"].startswith(kind)),
                       key=lambda t: (std(t), num(t), "Pro" in t["name"], t["name"]))
        if not types:
            return 1
        want = types[-1]["identifier"]
    name = f"CI {kind} {major}{n}" if major else f"CI {kind}{n}"
    for r, xs in devs.items():
        for x in xs:
            if plat in r and x["name"] == name:
                if r == rt["identifier"] and x.get("isAvailable", True) and \
                        (tv or x.get("deviceTypeIdentifier") == want):
                    print(x["udid"])
                    return 0
                subprocess.run(["xcrun", "simctl", "shutdown", x["udid"]], capture_output=True)
                subprocess.run(["xcrun", "simctl", "delete", x["udid"]])
    print(sh("create", name, want, rt["identifier"]).strip())
    return 0


if __name__ == "__main__":
    sys.exit(main())
