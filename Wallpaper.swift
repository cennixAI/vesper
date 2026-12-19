import AppKit

enum Wallpaper: String, CaseIterable {
    case montereySunrise = "MontereySunrise"
    case montereyMist = "MontereyMist"
    case montereyDay = "MontereyDay"
    case montereySunset = "MontereySunset"
    case montereyNight = "MontereyNight"
    case montereyMidnight = "MontereyMidnight"
    case mojaveSunrise = "MojaveSunrise"
    case mojaveSilver = "MojaveSilver"
    case mojaveDay = "MojaveDay"
    case mojaveSunset = "MojaveSunset"
    case mojaveNight = "MojaveNight"
    case mojaveAurora = "MojaveAurora"
    case mojaveMidnight = "MojaveMidnight"
    case sonomaLight = "SonomaLight"
    case sonomaDark = "SonomaDark"
    case vesper = "Vesper"
    case tesseract = "Tesseract"
    case blackHole = "BlackHole"
    case ember = "Ember"
    case orbit = "Orbit"
    case pulsar = "Pulsar"
    case wormhole = "Wormhole"
    case nebula = "Nebula"
    case infinity = "Infinity"

    static let space: [Wallpaper] = [.orbit, .blackHole, .pulsar, .wormhole, .nebula]
    var inSpace: Bool { Self.space.contains(self) }

    var duration: TimeInterval {
        switch self {
        case .vesper: return 120
        case .orbit: return 20 * 60
        default: return 90
        }
    }

    static let preference = "SelectedWallpaper"

    var sceneTitle: String {
        switch self {
        case .montereySunrise, .mojaveSunrise: return "Sunrise"
        case .montereyMist: return "Mist"
        case .mojaveSilver: return "Silver"
        case .montereyDay, .mojaveDay: return "Daytime"
        case .montereySunset, .mojaveSunset: return "Sunset"
        case .montereyNight, .mojaveNight: return "Night"
        case .montereyMidnight: return "Midnight"
        case .mojaveAurora: return "Aurora"
        case .mojaveMidnight: return "Moonlight"
        case .sonomaLight: return "Light"
        case .sonomaDark: return "Dark"
        case .blackHole: return "Black Hole"
        default: return rawValue
        }
    }

    var cycle: DayCycle? {
        DayCycle.allCases.first { $0.periods.contains { $0.scene == self } }
    }
    var title: String {
        if let cycle { return "\(cycle.rawValue) · \(sceneTitle)" }
        return sceneTitle
    }

    var poster: URL? { Bundle.main.url(forResource: rawValue + "-lock", withExtension: "jpg") }
    var movie: URL? { Bundle.main.url(forResource: rawValue, withExtension: "mov") }

    static func restored(from defaults: UserDefaults) -> Wallpaper {
        guard let id = defaults.string(forKey: preference) else { return .vesper }
        let replacements: [String: Wallpaper] = ["Cove": .tesseract, "Orchard": .blackHole]
        guard let wallpaper = replacements[id] ?? Wallpaper(rawValue: id),
              wallpaper.movie != nil else { return .vesper }
        if wallpaper.rawValue != id { defaults.set(wallpaper.rawValue, forKey: preference) }
        return wallpaper
    }

    @MainActor var thumbnail: NSImage? {
        guard let url = Bundle.main.url(forResource: rawValue + "-thumb", withExtension: "png"),
              let source = NSImage(contentsOf: url) else { return nil }
        return NSImage(size: NSSize(width: 52, height: 34), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).addClip()
            source.draw(in: rect)
            return true
        }
    }
}

enum DayCycle: String, CaseIterable {
    case monterey = "Monterey"
    case mojave = "Mojave"
    case sonoma = "Sonoma"
    static let preference = "WallpaperMode"

    // Local clock hours, independent of location permission or a network service.
    var periods: [(hour: Int, scene: Wallpaper)] {
        switch self {
        case .monterey:
            return [(0,.montereyMidnight), (6,.montereySunrise), (8,.montereyMist),
                    (10,.montereyDay), (17,.montereySunset), (19,.montereyNight)]
        case .mojave:
            return [(0,.mojaveAurora), (4,.mojaveMidnight), (6,.mojaveSunrise), (8,.mojaveSilver),
                    (10,.mojaveDay), (17,.mojaveSunset), (19,.mojaveNight)]
        case .sonoma:
            return [(7,.sonomaLight), (19,.sonomaDark)]
        }
    }
    var scenes: [Wallpaper] { Wallpaper.allCases.filter { $0.cycle == self } }
    func scene(at date: Date, calendar: Calendar = .current) -> Wallpaper {
        let hour = calendar.component(.hour, from: date)
        return periods.last { $0.hour <= hour }?.scene ?? periods.last!.scene
    }
    func nextChange(after date: Date, calendar: Calendar = .current) -> Date? {
        let hour = calendar.component(.hour, from: date)
        let target = periods.first { $0.hour > hour } ?? periods[0]
        return calendar.nextDate(after: date, matching: DateComponents(hour: target.hour, minute: 0, second: 0),
                                 matchingPolicy: .nextTime)
    }
    func startLabel(for scene: Wallpaper) -> String {
        guard let hour = periods.first(where: { $0.scene == scene })?.hour else { return "" }
        let display = hour % 12 == 0 ? 12 : hour % 12
        return "\(display) \(hour < 12 ? "AM" : "PM")"
    }
    static func restored(from defaults: UserDefaults, selected: Wallpaper) -> DayCycle? {
        // Existing Monterey and Sonoma users join their cycle once. An explicit
        // scene selection, including one made before quit, always stays fixed.
        guard let saved = defaults.string(forKey: preference) else { return selected.cycle }
        guard let cycle = DayCycle(rawValue: saved), cycle == selected.cycle else { return nil }
        return cycle
    }
}

// Evaluate just the optical-axis ray from Render/Orbit.metal when the menu
// opens. This is the center of the picture, not a device location. No timer.
enum OrbitTrack {
    static func center(at elapsed: TimeInterval) -> (latitude: Double, longitude: Double) {
        let deg = Double.pi/180
        let radius = 1.61, node = -110 * deg, tilt = 7 * deg, yaw = -28 * deg
        let seconds = elapsed.isFinite ? max(0,elapsed) : 0
        let phase = seconds.truncatingRemainder(dividingBy: Wallpaper.orbit.duration) / Wallpaper.orbit.duration
        let u = (phase*360 - 73)*deg - node
        let lat = asin(sin(u)*sin(tilt))
        let lon = node + atan2(sin(u)*cos(tilt),cos(u))
        let pitch = acos(1/radius) + 0.055
        let angle = asin(radius*cos(pitch)) - (.pi/2 - pitch)
        let y = sin(lat)*cos(angle) + cos(lat)*sin(angle)*cos(yaw)
        let x = lon + atan2(sin(yaw)*sin(angle)*cos(lat),cos(angle)-sin(lat)*y)
        return (asin(y)/deg, atan2(sin(x),cos(x))/deg)
    }
    static func caption(at elapsed: TimeInterval) -> String {
        let point = center(at: elapsed)
        let ns = point.latitude >= 0 ? "N" : "S"
        let ew = point.longitude >= 0 ? "E" : "W"
        let lat = Int(abs(point.latitude).rounded()), lon = Int(abs(point.longitude).rounded())
        return "\(lat)°\(ns)  \(lon)°\(ew)  ·  20 min"
    }
}
