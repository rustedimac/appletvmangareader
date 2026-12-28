#!/usr/bin/env python3
"""Fails when a row of Settings isn't in the Mac's settings search.

A row is named with `.settingsRow("…")`; `MacSettingsEntry.all`
(App/Sources-iOS/Mac/MacSettingsSearch.swift) must have every one of them,
and nothing else. A row of these pages named with a plain
`.accessibilityIdentifier("…")` fails too, unless it's in NOT_FOUND below.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIST = "App/Sources-iOS/Mac/MacSettingsSearch.swift"
PAGES = [
    "App/Sources/Settings/ReaderDefaultsView.swift", "App/Sources-iOS/Mac/MacReaderSettings.swift",
    "App/Sources/Settings/SettingsView.swift", "App/Sources/Settings/BrowseSettingsView.swift",
    "App/Sources/Settings/LibraryDefaultsView.swift", "App/Sources/Library/LibraryOptionsView.swift",
    "App/Sources-iOS/Settings/IOSSettingsRoot.swift", "App/Sources-iOS/Settings/IOSServersPage.swift",
    "App/Sources-iOS/Settings/FoldersAndHistoryPages.swift", "App/Sources-iOS/Downloads/DownloadSettingsSection.swift",
    "App/Sources-iOS/Notifications/NotificationSettingsPage.swift", "App/Sources/Sync/ICloudSyncView.swift",
    "App/Sources/Profiles/GuestSettingsSection.swift",
]
PREFIX = r"(?:readerDefaults|settings|homeLayout|browse|libraryDefaults|libraryFilter|icloud|sync|googleDrive|tapZones)\.[\w.]+"
# In this order: other devices' rows; what isn't a setting (a preview, a
# status line); Diagnostics, which is in the Help menu; and rows inside a page
# or a state whose own row is found.
NOT_FOUND = set("""
readerDefaults.allReaders readerDefaults.manga readerDefaults.pdf readerDefaults.books readerDefaults.tapZones
readerDefaults.keepZoom readerDefaults.naturalScrolling readerDefaults.pageTimerBorder readerDefaults.brightnessSlide
readerDefaults.leftHanded readerDefaults.orientationLock readerDefaults.pencilDraws settings.readerDefaults settings.controls
settings.gridFocus homeLayout.onDeck homeLayout.hint browse.libraryDefaults settings.servers settings.search settings.lists
settings.icloud settings.historyPrivacy settings.annotationGestures

readerDefaults.part tapZones.diagram tapZones.preview tapZones.off settings.version settings.servers.awayFromHome.tailscale
settings.downloads.storage settings.downloads.lookAheadCacheSize settings.notifications.footer googleDrive.account
icloud.status icloud.lastSync icloud.explanation

settings.frameMeter settings.homeLoading

homeLayout.reset browse.releases.reset browse.bookmarksSection.reset browse.groupByVolume.reset browse.chapterLayout.reset
libraryDefaults.reset libraryDefaults.sort.direction settings.downloads.lookAheadCacheClear settings.notifications.on
settings.notifications.mode settings.notifications.addTime settings.notifications.every settings.notifications.days
icloud.putBack icloud.deleteMissing sync.uploadAgain icloud.restoreFirst icloud.confirmRestore googleDrive.signIn
""".split())


def main():
    entries = set(re.findall(r'"(%s)"' % PREFIX, open(os.path.join(ROOT, LIST)).read()))
    rows, problems = set(), []
    for page in PAGES:
        for number, line in enumerate(open(os.path.join(ROOT, page)), 1):
            rows.update(re.findall(r'(?:\.settingsRow\(|MacSettingsRow\(row: |CSVExportRow\(.*id: )"(%s)"\)' % PREFIX, line))
            for name in re.findall(r'\.accessibilityIdentifier\("(%s)"\)' % PREFIX, line):
                if name not in NOT_FOUND | entries:
                    problems.append(f"{page}:{number}: {name} is a plain identifier; use .settingsRow and add it to {LIST}")
    problems += [f"{name} is a row, but not in {LIST}" for name in sorted(rows - entries)]
    problems += [f"{name} is in {LIST}, but no row has that name" for name in sorted(entries - rows)]
    print("\n".join(problems) or f"{len(rows)} settings rows, all in the search.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
