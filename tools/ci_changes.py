#!/usr/bin/env python3
"""Decide which macOS CI jobs a pull request needs (see docs/CI.md).

Usage:
  ci_changes.py <base-commit>     print core=…, tvos=…, ios=… lines for
                                  $GITHUB_OUTPUT (CI passes HEAD^1 of the
                                  PR merge commit, or the previous main
                                  for a merge)
  ci_changes.py --self-test       check the rules below

The free plan has 5 macOS runners for every open PR, so a PR only takes
the macOS jobs its files can affect. The rules are conservative: a file no
rule knows runs every job. Merges to main use it too, against the previous
main (a docs-only merge takes no macOS runner); manual runs never call
this and always run every job.

- Docs, Markdown and the Linux-only checks (tools/check_*.py) need no
  macOS job. UI lint still runs on every PR.
- MangaCore unit tests (core) run when Packages/MangaCore or
  tools/learner-dict (which those tests run) changes.
- The tvOS job runs for files the tvOS app, its Top Shelf extension or its
  UI tests build from; the iOS job for files the iPhone/iPad app or its UI
  tests build from. Shared code (App/Sources, App/Resources, MangaCore,
  project.yml) runs both.
"""
import subprocess
import sys

# No macOS job: nothing in an app target or the UI test selection reads these.
NONE = (
    "docs/",
    "tools/check_",
    "tools/test-servers/",
    "tools/book-bench/",
    "tools/ci_changes.py",
    "tools/ci_infra.js",
    "tools/ci_retry.js",
    "tools/ci_route.py",
    "tools/mac_runner_setup.sh",
    "tools/mac_slot.py",
    ".github/pull_request_template.md",
    ".github/workflows/ci-retry.yml",
    ".github/workflows/features.yml",
    ".github/workflows/learner-dict.yml",
    ".gitignore",
)
NONE_SUFFIXES = (".md",)

CORE = ("Packages/MangaCore/",)
# Read by the MangaCore tests only (LookupDictionaryBuilderTests runs
# tools/learner-dict/build.py); the apps download the built dictionary.
CORE_TESTS_ONLY = ("tools/learner-dict/",)
TVOS_ONLY = (
    "App/UITests/",
    "TopShelf/",
    "App/Info.plist",
    "App/TopShelf-Info.plist",
    "App/MangaReader.entitlements",
    "App/TopShelf.entitlements",
    "tools/ui_smoke_tests.txt",
    "tools/tvos_device_install.sh",
)
IOS_ONLY = (
    "App/Sources-iOS/",
    "App/UITests-iOS/",
    "App/iOS-Info.plist",
    "App/Widgets-iOS/",
    "App/Widgets-iOS-Info.plist",
    "App/MangaReaderiOS.entitlements",
    "App/MangaReaderMac.entitlements",
    "App/MacBridge/",
    "App/Widgets-iOS.entitlements",
    "App/WidgetsMac.entitlements",
    "App/Notification-iOS/",
    "App/Notification-iOS-Info.plist",
    "tools/ios_device_install.sh",
    "tools/ios_ui_smoke_tests.txt",
)
BOTH = (
    "App/Sources/",
    "App/Resources/",
    "project.yml",
    "project-paid.yml",
    "tools/paid_project.sh",
    "tools/testflight_upload.sh",
    # Picks the PR's UI tests for both apps.
    "tools/select_ui_tests.py",
)


def classify(paths):
    """Return {"core", "tvos", "ios"} -> bool for a list of changed paths."""
    need = {"core": False, "tvos": False, "ios": False}
    for p in paths:
        if p.startswith(CORE):
            # The apps build against MangaCore, so both apps run too.
            need.update(core=True, tvos=True, ios=True)
        elif p.startswith(CORE_TESTS_ONLY):
            need["core"] = True
        elif p.startswith(TVOS_ONLY):
            need["tvos"] = True
        elif p.startswith(IOS_ONLY):
            need["ios"] = True
        elif p.startswith(BOTH):
            need.update(tvos=True, ios=True)
        elif p.startswith(NONE) or p.endswith(NONE_SUFFIXES):
            pass
        else:
            # Unknown (a workflow, a new tool, a new folder): run everything.
            need.update(core=True, tvos=True, ios=True)
    return need


def self_test():
    cases = [
        (["docs/CI.md", "README.md"], (False, False, False)),
        (["tools/check_design_tokens.py"], (False, False, False)),
        (["tools/ci_infra.js", "tools/ci_retry.js", ".github/workflows/ci-retry.yml"], (False, False, False)),
        (["App/Sources-iOS/IOSMainTabs.swift", "docs/IOS.md"], (False, False, True)),
        (["App/UITests-iOS/SmokeUITests.swift"], (False, False, True)),
        (["App/UITests/HomeUITests.swift"], (False, True, False)),
        (["TopShelf/ContentProvider.swift"], (False, True, False)),
        (["tools/ui_smoke_tests.txt"], (False, True, False)),
        (["tools/ios_ui_smoke_tests.txt"], (False, False, True)),
        (["tools/select_ui_tests.py"], (False, True, True)),
        (["tools/learner-dict/build.py"], (True, False, False)),
        ([".github/workflows/learner-dict.yml"], (False, False, False)),
        (["App/Sources/RootView.swift"], (False, True, True)),
        (["App/Resources/PrivacyInfo.xcprivacy"], (False, True, True)),
        (["project.yml"], (False, True, True)),
        (["Packages/MangaCore/Sources/MangaCore/X.swift"], (True, True, True)),
        ([".github/workflows/ci.yml"], (True, True, True)),
        (["something/new.swift"], (True, True, True)),
        ([], (False, False, False)),
    ]
    bad = 0
    for paths, want in cases:
        got = classify(paths)
        got = (got["core"], got["tvos"], got["ios"])
        if got != want:
            bad += 1
            print(f"FAIL {paths}: got {got}, want {want}", file=sys.stderr)
    print(f"{len(cases) - bad}/{len(cases)} cases pass", file=sys.stderr)
    return 1 if bad else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    base = sys.argv[1]
    changed = subprocess.run(
        ["git", "diff", "--name-only", base, "HEAD"],
        check=True, capture_output=True, text=True,
    ).stdout.splitlines()
    need = classify(changed)
    print(f"{len(changed)} changed files: " + ", ".join(f"{k}={v}" for k, v in need.items()), file=sys.stderr)
    for k, v in need.items():
        print(f"{k}={'true' if v else 'false'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
