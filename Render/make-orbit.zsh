#!/bin/zsh
# Rebuild from the locally archived maps, keeping existing videos untouched.
set -eu
cd "${0:A:h}"
work=$(mktemp -d /private/tmp/VesperOrbitRender.XXXXXXXX)
maps="${1:-$HOME/Pictures/Wallpapers/Vesper Sources/Orbit}"
echo "Output directory $work"
manifest="$PWD/Orbit.sha256"
(cd "$maps" && shasum -a 256 -c "$manifest")
cp Orbit.metal "$work/"
swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" Scenes.swift -o "$work/render"
"$work/render" "$work" Orbit preview "$maps"
node orbit-check.cjs "$work/Orbit-preview.mov"
mv "$work/Orbit-preview.mov" "$work/Orbit Preview.mov"
"$work/render" "$work" Orbit master "$maps"
node check.cjs "$work/Orbit.mov"
node orbit-check.cjs "$work/Orbit.mov"
echo "Movies ready in $work"
