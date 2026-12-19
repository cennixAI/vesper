#!/bin/zsh
set -eu
cd "${0:A:h}"
work=$(mktemp -d /private/tmp/VesperBuild.XXXXXXXX)
app="$work/Vesper.app"
movie="$HOME/Pictures/Wallpapers/Vesper.mov"
collection="${1:-$HOME/Pictures/Wallpapers/Vesper Collection}"
test -s "$movie"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Vesper.iconset"
cp Info.plist "$app/Contents/Info.plist"
cp Render/Orbit-Credits.txt "$app/Contents/Resources/"
cp -c "$movie" "$app/Contents/Resources/Vesper.mov" || cp "$movie" "$app/Contents/Resources/Vesper.mov"
for name in MontereySunrise MontereyMist MontereyDay MontereySunset MontereyNight MontereyMidnight \
            MojaveSunrise MojaveSilver MojaveDay MojaveSunset MojaveNight MojaveAurora MojaveMidnight \
            SonomaLight SonomaDark Tesseract BlackHole Ember Orbit Pulsar Wormhole Nebula Infinity; do
    src="$collection/$name.mov"
    test -s "$src"
    cp -c "$src" "$app/Contents/Resources/$name.mov" || cp "$src" "$app/Contents/Resources/$name.mov"
done
swiftc -target arm64-apple-macosx14.0 -parse-as-library -swift-version 5 -module-cache-path "$work/cache" Wallpaper.swift Render/Preview.swift -o "$work/preview"
"$work/preview" "$app/Contents/Resources" "$work/Preview.png"
ffmpeg -v error -i "$movie" -frames:v 1 -vf 'crop=1964:1964,scale=1024:1024' -update 1 "$work/art.png"
swift -module-cache-path "$work/cache" icon.swift "$work/art.png" "$work/Vesper.iconset"
iconutil -c icns "$work/Vesper.iconset" -o "$app/Contents/Resources/Vesper.icns"
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -swift-version 5 -module-cache-path "$work/cache" main.swift DesktopSurface.swift ShootingStars.swift DesktopCoverage.swift Wallpaper.swift Weather.swift Widgets.swift WidgetEditor.swift LockScreen.swift -o "$app/Contents/MacOS/Vesper"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"
echo "$app"
