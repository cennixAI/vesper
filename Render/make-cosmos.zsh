#!/bin/zsh
# Procedural scenes. No online assets or live rendering on the desktop.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d /private/tmp/VesperCosmos.XXXXXXXX)
echo "Output directory $work"
cp Cosmos.metal Pulsar.metal Wormhole.metal Nebula.metal Infinity.metal "$work/"
swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" Scenes.swift -o "$work/render"
swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" -parse-as-library -swift-version 5 ../Wallpaper.swift ../ShootingStars.swift CosmosPreview.swift -o "$work/reel"
for scene in Pulsar Wormhole Nebula Infinity; do
    "$work/render" "$work" "$scene" master
    node check.cjs "$work/$scene.mov" --palette
    "$work/render" "$work" "$scene" preview
done
"$work/reel" "$work"
echo "Movies ready in $work"
