#!/bin/zsh
# The one gate: format lint, package build + tests, app build. CI and the pre-commit hook run it.
#
#   scripts/check.sh          everything (CI)
#   scripts/check.sh --fast   lint + package tests only (pre-commit hook)
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

fast=false
[[ "${1:-}" == "--fast" ]] && fast=true

step() { print -P "%B==> $1%b" }

swift_sources=(TAER TaerKit/Sources TaerKit/Tests TaerKit/Package.swift)

step "swift format lint"
swift format lint --strict --recursive --parallel "${swift_sources[@]}"

step "TaerKit: build and test (warnings are errors)"
swift build --package-path TaerKit --build-tests
swift test --package-path TaerKit --skip-build --parallel

if $fast; then
    step "fast checks passed"
    exit 0
fi

step "Generate Xcode project"
scripts/generate.sh

step "TAER app: build (warnings are errors)"
xcodebuild \
    -project TAER.xcodeproj \
    -scheme TAER \
    -configuration Debug \
    -destination "platform=macOS" \
    -derivedDataPath build/DerivedData \
    build \
    -quiet

step "TAER Mobile: iOS simulator build (warnings are errors)"
xcodebuild \
    -project TAER.xcodeproj \
    -scheme TAERMobile \
    -configuration Debug \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath build/DerivedDataMobile \
    CODE_SIGNING_ALLOWED=NO \
    build \
    -quiet

step "all checks passed"
