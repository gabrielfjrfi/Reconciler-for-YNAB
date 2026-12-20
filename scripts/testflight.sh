#!/bin/bash
# Archive main and upload it to TestFlight (internal testing), run by the
# Remote Control agent on the owner's Mac. The coordinator decides when main
# is worth a TestFlight build and uploads without asking; App Store release
# still needs the owner (DRIVING.md). Works without Xcode Cloud's Release
# workflow, using the Apple account signed in to Xcode on the Mac.
#
#   scripts/testflight.sh [--no-upload] [.sync/main.bundle]
#
# 1. scripts/mac-git.sh sync main [bundle]: clean tree, current main.
# 2. Build number = UTC time (YYYYMMDD.HHMM), always above any earlier
#    build; passed on the command line, never committed.
# 3. xcodebuild archive (Release, generic iOS device, automatic signing).
# 4. xcodebuild -exportArchive with destination "upload": App Store
#    Connect, where the build reaches internal testers once processed.
#    --no-upload stops after the export, for a dry run.
# Archive and export go to a temporary folder that is always deleted.
# Never commits, pushes or changes a tracked file.
set -euo pipefail

# Filled in for this app by the template migration.
PROJECT="YNAB Reconciler.xcodeproj"   # or -workspace: change PROJECT_FLAG too
PROJECT_FLAG="-project"
SCHEME="YNAB Reconciler"
TEAM_ID="YL2729T2LZ"

cd "$(git rev-parse --show-toplevel)"
export GIT_TERMINAL_PROMPT=0
die() { echo "testflight: $*" >&2; exit 1; }
case "$PROJECT$SCHEME$TEAM_ID" in *"<"*) die "fill in PROJECT, SCHEME and TEAM_ID at the top of this script" ;; esac

UPLOAD=1
BUNDLE=""
for arg in "$@"; do
  case "$arg" in
    --no-upload) UPLOAD=0 ;;
    .sync/*.bundle|./.sync/*.bundle) BUNDLE="$arg" ;;
    *) sed -n '2,18p' "$0"; exit 2 ;;
  esac
done

scripts/mac-git.sh sync main ${BUNDLE:+"$BUNDLE"}
COMMIT="$(git rev-parse --short HEAD)"
BUILD="$(date -u +%Y%m%d.%H%M)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/testflight.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ARCHIVE="$WORK/$SCHEME.xcarchive"

echo "testflight: archiving main $COMMIT as build $BUILD"
xcodebuild archive \
  "$PROJECT_FLAG" "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  -quiet \
  CURRENT_PROJECT_VERSION="$BUILD" \
  || die "archive failed; nothing uploaded"

DEST=upload
[ "$UPLOAD" = 1 ] || DEST=export
cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DEST</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

echo "testflight: exporting ($DEST)"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" \
  -exportPath "$WORK/export" \
  -allowProvisioningUpdates \
  -quiet \
  || die "export/upload failed (is the Apple account signed in to Xcode > Settings > Accounts?)"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$ARCHIVE/Info.plist" 2>/dev/null || echo '?')"
if [ "$UPLOAD" = 1 ]; then
  echo "testflight: uploaded $SCHEME $VERSION ($BUILD) from main $COMMIT; App Store Connect processes it in ~5-30 min"
else
  echo "testflight: dry run OK, $SCHEME $VERSION ($BUILD) from main $COMMIT exported, not uploaded"
fi
