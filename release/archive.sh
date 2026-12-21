#!/bin/zsh
# Archive ALBERT for TestFlight. Run from anywhere once your Apple Developer
# Program team is signed in to Xcode (Xcode › Settings › Accounts).
#
#   release/archive.sh TEAMID BUILD            # archive + signed .ipa (local check)
#   release/archive.sh TEAMID BUILD upload     # archive + upload to App Store Connect
#
# TEAMID: the 10-character Team ID (developer.apple.com › Account › Membership).
# BUILD:  a whole number higher than any build already uploaded (start at 2).
set -euo pipefail
team=${1:?Team ID required}; build=${2:?Build number required}; mode=${3:-export}
root=${0:A:h:h}
proj=$root/ios/AlbertTracker
out=$proj/build/archive-$build
mkdir -p "$out"

echo "1/3 Engine tests"
"$root/ios/AlbertCore/test.sh" 2>&1 | grep -E "Test run|✘" | tail -3

echo "2/3 Archive build $build for team $team"
xcodebuild -project "$proj/AlbertTracker.xcodeproj" -scheme AlbertTracker -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$out/ALBERT.xcarchive" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build" archive \
  | grep -E "error:|ARCHIVE" | tail -5

plist=$root/release/ExportOptions-$mode.plist
echo "3/3 Export ($mode)"
xcodebuild -exportArchive -archivePath "$out/ALBERT.xcarchive" -exportOptionsPlist "$plist" \
  -exportPath "$out/export" -allowProvisioningUpdates DEVELOPMENT_TEAM="$team" \
  | grep -E "error:|EXPORT|Upload" | tail -5

if [[ $mode == export ]]; then
  ls -lh "$out/export"/*.ipa
  codesign -dv --verbose=2 "$out/ALBERT.xcarchive/Products/Applications/AlbertTracker.app" 2>&1 | grep -E "Authority|TeamIdentifier" | head -3
  echo "Signed .ipa ready. Run again with 'upload' to send build $build to App Store Connect."
fi
