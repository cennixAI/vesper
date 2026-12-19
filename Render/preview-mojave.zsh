#!/bin/zsh
# A 30-second comparison. Vesper queues the full, individual videos.
set -eu
collection="${1:-$HOME/Pictures/Wallpapers/Vesper Collection}"
output="${2:-$collection/Mojave Preview.mov}"
work=$(mktemp -d /private/tmp/VesperMojavePreview.XXXXXXXX)
swiftc -parse-as-library -swift-version 5 -module-cache-path "$work/cache" \
    "${0:A:h}/MojavePreview.swift" -o "$work/preview"
"$work/preview" "$collection" "$output"
