#!/bin/zsh
# Render into a new directory, keeping installed movies and system assets untouched.
set -eu
cd "${0:A:h}"
work=$(mktemp -d /private/tmp/VesperCollection.XXXXXXXX)
echo "$work"
cp Scenes.metal Aurora.metal Dimensions.metal Dunes.metal Sonoma.metal "$work/"
swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" Scenes.swift -o "$work/render-scenes"
for name in MontereySunrise MontereyMist MontereyDay MontereySunset MontereyNight MontereyMidnight Ember; do
    "$work/render-scenes" "$work" "$name" master
    node check.cjs "$work/$name.mov"
done
zsh make-dimensions.zsh "$work"
sources="$HOME/Pictures/Wallpapers/Vesper Sources/Mojave"
for name in MojaveSunrise MojaveSilver MojaveDay MojaveSunset MojaveNight MojaveAurora MojaveMidnight; do
    "$work/render-scenes" "$work" "$name" master "$sources"
    node check.cjs "$work/$name.mov" --palette
done
# The Sonoma movies on this Mac are 240 fps with a 240000-unit timebase.
# Use the 30 fps temporal subset as input to the offline blue/violet treatment.
swiftc -target arm64-apple-macosx14.0 -O -module-cache-path "$work/cache" render.swift -o "$work/render"
mkdir "$work/sources"
for variant in Light Dark; do
    src="/System/Library/Desktop Pictures/.wallpapers/Sonoma/Sonoma Graphic $variant Landscape.mov"
    info=$(ffprobe -v error -select_streams v:0 -show_entries stream=avg_frame_rate,time_base -of csv=p=0 "$src")
    if [[ "$info" != "240/1,1/240000" ]]; then
        echo "Unexpected timing for Sonoma $variant ($info)" >&2
        exit 1
    fi
    movie="$work/Sonoma$variant.mov"
    ffmpeg -loglevel error -n -i "$src" -map 0:v:0 -c:v copy \
        -bsf:v "noise=drop='mod(pts,8000)',setts=pts=PTS:dts='(N-1)*8000':duration=8000" \
        -video_track_timescale 240000 -tag:v hvc1 "$work/sources/Sonoma$variant.mov"
    "$work/render" "$work" master "Sonoma$variant" "$work/sources/Sonoma$variant.mov"
    node check.cjs "$movie"
done
echo "Movies ready in $work"
