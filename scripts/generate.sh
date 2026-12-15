#!/bin/zsh
# Regenerates TAER.xcodeproj from project.yml. The generated project is not committed.
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

if ! command -v xcodegen >/dev/null; then
    echo "error: xcodegen not found (brew install xcodegen)" >&2
    exit 1
fi

xcodegen generate --quiet --spec project.yml
