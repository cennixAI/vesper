#!/bin/zsh
# With no arguments, create a new working directory. make-collection passes
# its own temporary directory and compiled renderer to avoid a second build.
set -eu
cd "$(dirname "$0")"
if (( $# > 0 )); then
    work="$1"
else
    work=$(mktemp -d /private/tmp/VesperDimensions.XXXXXXXX)
    cp Dimensions.metal "$work/"
    swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" Scenes.swift -o "$work/render-scenes"
fi
echo "Output directory $work"
maps="$HOME/Pictures/Wallpapers/Vesper Sources/Black Hole"
manifest="$PWD/BlackHole.sha256"
(cd "$maps" && shasum -a 256 -c "$manifest")
for name in Tesseract BlackHole; do
    if (( $# < 2 )) || [[ "$2" != "preview-only" ]]; then
        "$work/render-scenes" "$work" "$name" master "$maps"
        node check.cjs "$work/$name.mov" --palette
    fi
    "$work/render-scenes" "$work" "$name" preview "$maps"
done
cd "$work"
printf "file 'Tesseract-preview.mov'\nfile 'BlackHole-preview.mov'\n" > dimensions.concat
ffmpeg -v error -n -f concat -safe 1 -i dimensions.concat -map 0:v -c copy -tag:v hvc1 -movflags +faststart 'Dimensions Preview.mov'
