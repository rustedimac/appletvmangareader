#!/bin/sh
# Generates MangaReader.xcodeproj for a paid Apple Developer Program team:
# project.yml plus User Management (Apple TV users), iCloud (CloudKit) and
# push, from project-paid.yml. See docs/PAID_MEMBERSHIP.md.
#
#   tools/paid_project.sh <TEAM_ID> [development|production]
#
# development (the default) is for builds from Xcode and the install
# scripts; production is for TestFlight and the App Store (the upload
# script passes it). Run plain `xcodegen generate` to go back to the free
# Personal Team build.
#
# Before the first paid build, the team needs the App ID
# com.rustedimac.MangaReader with iCloud (container
# iCloud.com.rustedimac.MangaReader) and Push Notifications ticked; Xcode's
# automatic signing creates the rest. docs/ICLOUD.md has the steps.
set -eu
TEAM="${1:?usage: $0 <TEAM_ID> [development|production]}"
APS="${2:-development}"
case "$APS" in
  development|production) ;;
  *) echo "The second argument is development or production, not '$APS'." >&2; exit 2 ;;
esac
case "$TEAM" in
  *[!A-Z0-9]*|"") echo "'$TEAM' doesn't look like a team ID (10 letters and digits, from developer.apple.com > Membership)." >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
MR_TEAM_ID="$TEAM" MR_APS_ENVIRONMENT="$APS" xcodegen generate --spec project-paid.yml >/dev/null
# xcodegen leaves an unset ${VAR} as it is; make sure nothing slipped through.
if grep -q '\${MR_' MangaReader.xcodeproj/project.pbxproj App/*.entitlements 2>/dev/null; then
  echo "project-paid.yml still has an unexpanded \${MR_...} value." >&2; exit 1
fi
echo "Generated the paid build for team $TEAM (push: $APS): Apple TV users, iCloud sync, push."
