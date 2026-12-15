#!/bin/zsh
# Regenerates TAER/Resources/AppIcon.icns from scripts/make-icon.swift.
set -euo pipefail

root="${0:A:h:h}"
cd "$root"

iconset_dir="build/AppIcon.iconset"
mkdir -p "$iconset_dir" build TAER/Resources

swift -module-cache-path build/modulecache scripts/make-icon.swift build/AppIcon-1024.png

sizes=(16 32 128 256 512)
for size in $sizes; do
    sips -z "$size" "$size" build/AppIcon-1024.png --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
    double=$(( size * 2 ))
    sips -z "$double" "$double" build/AppIcon-1024.png --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$iconset_dir" -o TAER/Resources/AppIcon.icns
echo "Wrote TAER/Resources/AppIcon.icns"
