# Vesper

A macOS live wallpaper engine (menu bar app, macOS 14+, Apple silicon). Plays looping 4K scenes on every connected display from one shared player, pauses when the desktop is covered, and adds shooting stars, desktop widgets, weather and a matching lock screen.

## Layout

- `main.swift`, `DesktopSurface.swift`, `DesktopCoverage.swift`, `Wallpaper.swift`, `LockScreen.swift`, `ShootingStars.swift`, `Widgets.swift`, `WidgetEditor.swift`, `Weather.swift`: the app.
- `Render/`: Metal shaders and scripts that render the wallpaper movies offline (`make-collection.zsh`).
- `WORK.md`: change log.

## Build

```zsh
zsh build.zsh [path-to-movie-collection]
```

Needs `swiftc`, `ffmpeg` and the rendered movies, which are not in this repo: `~/Pictures/Wallpapers/Vesper.mov` and `~/Pictures/Wallpapers/Vesper Collection/*.mov` by default.

Weather data: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). Orbit imagery credits: `Render/Orbit-Credits.txt`.
