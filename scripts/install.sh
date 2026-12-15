#!/bin/zsh
# Builds Release, replaces /Applications/TAER.app and opens it.
# The app needs iCloud Drive access and Open at Login afterwards; the setup window guides you.
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

scripts/generate.sh

xcodebuild \
    -project TAER.xcodeproj \
    -scheme TAER \
    -configuration Release \
    -destination "platform=macOS" \
    -derivedDataPath build/DerivedData \
    build \
    -quiet

source_app="$root/build/DerivedData/Build/Products/Release/TAER.app"
destination="/Applications/TAER.app"

if [[ ! -d "$source_app" ]]; then
    echo "error: build did not produce TAER.app" >&2
    exit 1
fi

if [[ -e "$destination" ]]; then
    echo "Replacing $destination"
    rm -rf "$destination"
fi

ditto "$source_app" "$destination"
echo "Installed $destination"
open "$destination"
