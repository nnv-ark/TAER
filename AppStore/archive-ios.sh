#!/bin/zsh
# Builds and exports the App Store IPA for the iPhone/iPad app.
# Requires the "TAER iOS App Store" distribution profile installed in Xcode and a
# DEVELOPMENT_TEAM in Config/Secrets.xcconfig or the environment.
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

team="${DEVELOPMENT_TEAM:-}"
if [[ -z "$team" && -f Config/Secrets.xcconfig ]]; then
    team=$(awk -F= '/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); print $2}' Config/Secrets.xcconfig | tail -1)
fi
if [[ -z "$team" ]]; then
    echo "error: set DEVELOPMENT_TEAM in Config/Secrets.xcconfig or the environment" >&2
    exit 1
fi

profile="TAER iOS App Store"
version=$(awk '/^  TAERMobile:/{f=1} f&&/MARKETING_VERSION:/{gsub(/[" ]/, "", $2); print $2; exit}' project.yml)
build=$(awk '/^  TAERMobile:/{f=1} f&&/CURRENT_PROJECT_VERSION:/{gsub(/[" ]/, "", $2); print $2; exit}' project.yml)

scripts/generate.sh
mkdir -p build/AppStore
archive="$root/build/AppStore/TAER-$version-$build.xcarchive"
export_dir="$root/build/AppStore/export-$version-$build"

rm -rf "$archive" "$export_dir"
xcodebuild archive \
    -project TAER.xcodeproj \
    -scheme TAERMobile \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -archivePath "$archive" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="Apple Distribution" \
    DEVELOPMENT_TEAM="$team" \
    PROVISIONING_PROFILE_SPECIFIER="$profile" \
    -quiet

# ExportOptions needs the team id; keep it out of the committed plist.
export_options="$root/build/AppStore/ExportOptions-$version-$build.plist"
cp AppStore/ExportOptions.plist "$export_options"
/usr/libexec/PlistBuddy -c "Add :teamID string $team" "$export_options"

xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$export_options" \
    -exportPath "$export_dir" \
    -quiet

echo "Archive: $archive"
echo "Export:  $export_dir"
find "$export_dir" -maxdepth 1 -type f -print
