import AppKit

struct WeatherCity: Codable, Equatable {
    let name: String
    let latitude, longitude: Double
    let admin1, country: String?
    var description: String {
        [name, admin1 == name ? nil : admin1, country].compactMap { $0 }.joined(separator: ", ")
    }
    // Public city center, never a device location.
    static let initial = WeatherCity(name: "Washington, DC", latitude: 38.90, longitude: -77.04,
                                     admin1: nil, country: "United States")
    var forecastURL: URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let locale = Locale(identifier: "en_US_POSIX")
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", locale: locale, latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", locale: locale, longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        return components.url!
    }
}

struct WeatherReport: Codable {
    let city: WeatherCity
    let fetched: Date
    let degrees, high, low: Double
    let code: Int
    let daytime: Bool
    struct Forecast: Decodable {
        struct Current: Decodable { let temperature_2m: Double; let weather_code, is_day: Int }
        struct Daily: Decodable { let temperature_2m_max, temperature_2m_min: [Double] }
        let current: Current
        let daily: Daily
    }
    init(_ data: Data, for city: WeatherCity) throws {
        let value = try JSONDecoder().decode(Forecast.self, from: data)
        guard let hi = value.daily.temperature_2m_max.first, let lo = value.daily.temperature_2m_min.first,
              hi >= lo, [hi, lo, value.current.temperature_2m].allSatisfy({ (-110...75).contains($0) })
            else { throw URLError(.cannotParseResponse) }
        self.city = city
        high = hi
        low = lo
        degrees = value.current.temperature_2m
        code = value.current.weather_code
        daytime = value.current.is_day == 1
        fetched = Date()
    }
    func text(_ number: Double, celsius: Bool) -> String {
        "\(Int((celsius ? number : number * 1.8 + 32).rounded()))°"
    }
    var condition: (String, String) {
        switch code {
        case 0: return daytime ? ("Sunny", "sun.max.fill") : ("Clear", "moon.stars.fill")
        case 1: return (daytime ? "Mostly sunny" : "Mostly clear", daytime ? "sun.max.fill" : "moon.fill")
        case 2: return ("Partly cloudy", daytime ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: return ("Cloudy", "cloud.fill")
        case 45,48: return ("Fog", "cloud.fog.fill")
        case 51...55: return ("Drizzle", "cloud.drizzle.fill")
        case 56,57,66,67: return ("Freezing rain", "cloud.sleet.fill")
        case 61...65: return ("Rain", "cloud.rain.fill")
        case 71...77,85,86: return ("Snow", "cloud.snow.fill")
        case 80...82: return ("Showers", "cloud.rain.fill")
        case 95...99: return ("Thunderstorm", "cloud.bolt.rain.fill")
        default: return ("Weather", "thermometer.medium")
        }
    }
}

// One small transparent Retina bitmap, regenerated only when its contents change.
@MainActor
enum WeatherCard {
    static let size = CGSize(width: 214, height: 115)
    static func render(city: String, report: WeatherReport?, celsius: Bool, message: String?) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width)*2,
            pixelsHigh: Int(size.height)*2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        let gc = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = gc
        defer { NSGraphicsContext.restoreGraphicsState() }
        let box = NSRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: box, xRadius: 22, yRadius: 22)
        let top = NSColor(srgbRed: 0.12, green: 0.16, blue: 0.28, alpha: 0.81)
        let bottom = NSColor(srgbRed: 0.033, green: 0.045, blue: 0.102, alpha: 0.78)
        NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -64)
        NSColor.white.withAlphaComponent(0.23).setStroke()
        path.lineWidth = 0.75
        path.stroke()
        func label(_ string: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ sz: CGFloat,
                   _ weight: NSFont.Weight, right: Bool = false, alpha: CGFloat = 1) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = right ? .right : .left
            let font = NSFont.systemFont(ofSize: sz, weight: weight)
            let attrs: [NSAttributedString.Key:Any] = [
                .font: font, .foregroundColor: NSColor.white.withAlphaComponent(alpha), .paragraphStyle: style
            ]
            let h = ceil(font.ascender - font.descender + font.leading) + 2
            (string as NSString).draw(in: NSRect(x:x,y:y,width:width,height:h), withAttributes:attrs)
        }
        label(city, 16, 82, 178, 14, .semibold)
        let condition = report?.condition ?? ("Weather", "cloud.fill")
        let degrees = report.map { $0.text($0.degrees, celsius:celsius) } ?? "–°"
        label(degrees, 14, 27, 134, 45, .light)
        let cfg = NSImage.SymbolConfiguration(pointSize: 31, weight: .regular)
            .applying(.init(paletteColors: [.white, NSColor(srgbRed: 0.69, green: 0.81, blue: 1, alpha: 1)]))
        if let icon = NSImage(systemSymbolName: condition.1, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let scale = min(49/icon.size.width, 38/icon.size.height)
            let sz = CGSize(width:icon.size.width*scale,height:icon.size.height*scale)
            icon.draw(in: NSRect(x:197-sz.width,y:58-sz.height/2,width:sz.width,height:sz.height))
        }
        label(message ?? condition.0,16,12,108,13,.medium)
        if let r = report {
            let limits = "H \(r.text(r.high,celsius:celsius))   L \(r.text(r.low,celsius:celsius))"
            label(limits,116,12,82,12,.medium,right:true,alpha:0.88)
        }
        gc.flushGraphics()
        return rep
    }
}

@MainActor
final class WeatherWidget: NSObject {
    private let preferences: UserDefaults
    private let layer = CALayer()
    let item = NSMenuItem(title: "Weather", action: nil, keyEquivalent: "")
    private let toggle = NSMenuItem()
    private let refresh = NSMenuItem()
    private var corners = [NSMenuItem]()
    private var units = [NSMenuItem]()
    private let place = NSMenuItem()
    private let positions = ["Top Left","Top Right","Bottom Left","Bottom Right"]
    private var timer: Timer?
    private var pending: URLSessionDataTask?
    private var lookup: URLSessionDataTask?
    private var requestID = 0
    private var visible = false
    private var busy = false
    private(set) var enabled: Bool
    private var celsius: Bool
    private var corner: Int
    private(set) var customSpot: WidgetSpot?
    private(set) var city: WeatherCity
    private var report: WeatherReport?
    private var due = Date.distantPast
    private var lastAttempt = Date.distantPast
    private var failed = false
    private var bounds = CGRect.zero
    private static let interval: TimeInterval = 1800
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 18
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config)
    }()
    init(defaults: UserDefaults) {
        preferences = defaults
        enabled = defaults.object(forKey:"WeatherShown") as? Bool ?? true
        celsius = defaults.bool(forKey:"WeatherCelsius")
        corner = min(3,max(0,defaults.integer(forKey:"WeatherCorner")))
        city = defaults.data(forKey:"WeatherCity").flatMap { try? JSONDecoder().decode(WeatherCity.self,from:$0) } ?? .initial
        customSpot = defaults.data(forKey:"WeatherPosition").flatMap { try? JSONDecoder().decode(WidgetSpot.self,from:$0) }
        super.init()
        if let data = defaults.data(forKey:"WeatherCache"),
           let cached = try? JSONDecoder().decode(WeatherReport.self,from:data), cached.city == city,
           (0...7200).contains(Date().timeIntervalSince(cached.fetched)) {
            report = cached
            due = cached.fetched.addingTimeInterval(Self.interval)
        }
        layer.contentsScale = 2
        layer.zPosition = 1
        layer.bounds = CGRect(origin:.zero,size:WeatherCard.size)
        layer.isHidden = !enabled
        makeMenu()
        paint()
    }

    func attach(to parent: CALayer) { parent.addSublayer(layer) }
    var widgetFrame: CGRect { layer.frame }
    var preview: CGImage {
        WeatherCard.render(city:city.name, report:report, celsius:celsius, message:nil).cgImage!
    }
    func commit(shown: Bool, spot: WidgetSpot?) {
        customSpot = spot
        preferences.set(spot.flatMap { try? JSONEncoder().encode($0) }, forKey:"WeatherPosition")
        layout(bounds)
        if shown != enabled { toggleWidget() } else { updateMenu() }
    }
    func layout(_ area: CGRect) {
        bounds = area
        let x = corner % 2 == 0 ? area.minX + 24 : area.maxX - 24 - WeatherCard.size.width
        let y = corner < 2 ? area.maxY - 24 - WeatherCard.size.height : area.minY + 24
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = customSpot?.frame(size:WeatherCard.size, in:area) ??
            CGRect(origin: CGPoint(x:x.rounded(),y:y.rounded()),size:WeatherCard.size)
        CATransaction.commit()
    }

    private func makeMenu() {
        let list = NSMenu(title:"Weather")
        list.autoenablesItems = false
        item.submenu = list
        item.image = NSImage(systemSymbolName:"cloud.sun",accessibilityDescription:nil)
        func add(_ row:NSMenuItem,_ title:String,_ selector:Selector,_ container:NSMenu) {
            row.title = title
            row.target = self
            row.action = selector
            container.addItem(row)
        }
        add(toggle,"Show on Desktop",#selector(toggleWidget),list)
        add(place,"Change City…",#selector(changeCity),list)
        add(refresh,"Refresh Now",#selector(refreshNow),list)
        list.addItem(.separator())
        let position = NSMenuItem(title:"Position",action:nil,keyEquivalent:"")
        let choices = NSMenu(title:"Position")
        choices.autoenablesItems = false
        for title in positions {
            let choice = NSMenuItem()
            choice.tag = corners.count
            add(choice,title,#selector(move(_:)),choices)
            corners.append(choice)
        }
        position.submenu = choices
        list.addItem(position)
        for title in ["Fahrenheit (°F)","Celsius (°C)"] {
            let choice = NSMenuItem()
            choice.tag = units.count
            add(choice,title,#selector(unit(_:)),list)
            units.append(choice)
        }
        list.addItem(.separator())
        add(NSMenuItem(),"Weather by Open-Meteo ↗",#selector(source),list)
        add(NSMenuItem(),"CC BY 4.0 ↗",#selector(license),list)
    }
    @objc private func source() { NSWorkspace.shared.open(URL(string:"https://open-meteo.com/")!) }
    @objc private func license() { NSWorkspace.shared.open(URL(string:"https://creativecommons.org/licenses/by/4.0/")!) }
    @objc private func move(_ sender:NSMenuItem) {
        corner = sender.tag
        preferences.set(corner,forKey:"WeatherCorner")
        commit(shown:enabled, spot:nil)
    }
    @objc private func unit(_ sender:NSMenuItem) {
        celsius = sender.tag == 1
        preferences.set(celsius,forKey:"WeatherCelsius")
        paint()
    }
    @objc private func toggleWidget() {
        enabled.toggle()
        preferences.set(enabled,forKey:"WeatherShown")
        if !enabled { cancel() }
        paint()
        schedule()
    }
    @objc private func refreshNow() {
        guard enabled, !busy, Date().timeIntervalSince(lastAttempt)>15 else { return }
        fetch()
    }
    private func updateMenu() {
        toggle.state = enabled ? .on : .off
        for row in corners { row.state = customSpot == nil && row.tag == corner ? .on : .off }
        for row in units { row.state = (row.tag == 1) == celsius ? .on : .off }
        refresh.isEnabled = enabled && !busy
        refresh.title = busy ? "Refreshing…" : failed ? "Retry Weather" : "Refresh Now"
        if #available(macOS 14.4, *) {
            let summary = report.map { $0.text($0.degrees,celsius:celsius) + " · " + $0.condition.0 }
            item.subtitle = enabled ? (summary ?? city.name) : "Off"
            place.subtitle = city.name
            refresh.subtitle = report.map { "Updated " + $0.fetched.formatted(date:.omitted,time:.shortened) }
        }
    }
    private func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = !enabled
        if enabled {
            let message = failed ? (report == nil ? "Unavailable" : "Last update") :
                report == nil ? (busy ? "Updating…" : "Weather") : nil
            layer.contents = WeatherCard.render(city:city.name,report:report,celsius:celsius,message:message).cgImage
        } else { layer.contents = nil }
        CATransaction.commit()
        updateMenu()
    }
    func setVisible(_ value: Bool) {
        guard value != visible else { return }
        visible = value
        if visible, let saved = report, Date().timeIntervalSince(saved.fetched) > 7200 {
            report = nil
            due = .distantPast
            paint()
        }
        schedule()
    }
    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard enabled, visible, !busy else { return }
        if due <= Date() { fetch(); return }
        let wake = Timer(fire:due,interval:0,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.schedule() }
        }
        wake.tolerance = 60
        RunLoop.main.add(wake,forMode:.common)
        timer = wake
    }
    private func cancel() {
        requestID += 1
        pending?.cancel()
        pending = nil
        busy = false
        timer?.invalidate()
        timer = nil
    }
    func stop() { cancel(); lookup?.cancel() }
    private func fetch() {
        guard !busy else { return }
        timer?.invalidate()
        timer = nil
        busy = true
        lastAttempt = Date()
        requestID += 1
        let id = requestID
        let requested = city
        if report == nil { paint() } else { updateMenu() }
        pending = session.dataTask(with:requested.forecastURL) { [weak self] data,response,_ in
            var forecast: WeatherReport?
            if let data, (response as? HTTPURLResponse)?.statusCode == 200 {
                forecast = try? WeatherReport(data,for:requested)
            }
            let answer = forecast
            Task { @MainActor in self?.receive(answer,id:id) }
        }
        pending?.resume()
    }
    private func receive(_ answer: WeatherReport?,id:Int) {
        guard id == requestID else { return }
        pending = nil
        busy = false
        failed = answer == nil
        if let answer {
            report = answer
            preferences.set(try? JSONEncoder().encode(answer),forKey:"WeatherCache")
        } else if let cached = report, Date().timeIntervalSince(cached.fetched) > 7200 { report = nil }
        due = Date().addingTimeInterval(failed ? 900 : Self.interval)
        paint()
        schedule()
    }


    struct Locations: Decodable { let results: [WeatherCity]? }
    private func prompt(_ title: String, _ detail: String) -> NSAlert {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        return alert
    }
    @objc private func changeCity() {
        let alert = prompt("Weather location", "Enter a city or ZIP code. Open-Meteo looks up the city center. Vesper doesn’t use your device location.")
        let entry = NSTextField(frame:NSRect(x:0,y:0,width:285,height:26))
        entry.placeholderString = "City or ZIP code"
        alert.accessoryView = entry
        alert.addButton(withTitle:"Search")
        alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder = entry
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let query = entry.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard query.count >= 2 else { return }
        search(query)
    }
    private func search(_ query:String) {
        var request = URLComponents(string:"https://geocoding-api.open-meteo.com/v1/search")!
        request.queryItems = [URLQueryItem(name:"name",value:query),URLQueryItem(name:"count",value:"8"),
                              URLQueryItem(name:"language",value:"en")]
        place.isEnabled = false
        place.title = "Searching…"
        lookup = session.dataTask(with:request.url!) { [weak self] data,response,_ in
            let results = (response as? HTTPURLResponse)?.statusCode == 200
                ? data.flatMap { try? JSONDecoder().decode(Locations.self, from:$0) } : nil
            Task { @MainActor in self?.pickCity(results,query:query) }
        }
        lookup?.resume()
    }
    private func pickCity(_ response: Locations?, query:String) {
        lookup = nil
        place.isEnabled = true
        place.title = "Change City…"
        guard let response else {
            prompt("Couldn’t reach Open-Meteo", "Check your connection and try again. Your current city is unchanged.").runModal()
            return
        }
        guard let options = response.results, !options.isEmpty else {
            if let comma = query.firstIndex(of:",") { search(String(query[..<comma])); return }
            prompt("No matching city", "Try another spelling or a ZIP code.").runModal()
            return
        }
        let alert = prompt("Choose a city", "The forecast will use this city’s coordinates.")
        let picker = NSPopUpButton(frame:NSRect(x:0,y:0,width:315,height:28))
        for city in options {
            let row = NSMenuItem(title:city.description,action:nil,keyEquivalent:"")
            picker.menu?.addItem(row)
        }
        picker.selectItem(at:0)
        alert.accessoryView = picker
        alert.addButton(withTitle:"Use City")
        alert.addButton(withTitle:"Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, options.indices.contains(picker.indexOfSelectedItem) else { return }
        cancel()
        city = options[picker.indexOfSelectedItem]
        preferences.set(try? JSONEncoder().encode(city),forKey:"WeatherCity")
        preferences.removeObject(forKey:"WeatherCache")
        report = nil
        failed = false
        due = .distantPast
        enabled = true
        preferences.set(true,forKey:"WeatherShown")
        fetch()
    }

    // Only used by diagnostic launches, never writes to the live preferences.
    func verify(_ output: URL) async throws {
        guard enabled else { throw URLError(.unknown) }
        let (data, response) = try await session.data(from: city.forecastURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoded = try WeatherReport(data,for: city)
        receive(decoded,id: requestID)
        let bitmap = WeatherCard.render(city:city.name,report:decoded,celsius:celsius,message:nil)
        try bitmap.representation(using:.png,properties:[:])!.write(to:output)
        let cached = WeatherWidget(defaults:preferences)
        precondition(cached.report?.fetched == decoded.fetched && cached.timer == nil)
        cached.setVisible(true)
        precondition(cached.timer != nil && !cached.busy)
        cached.setVisible(false)
        precondition(cached.timer == nil)
        let frame = CGRect(x:0,y:0,width:1512,height:950)
        cached.layout(frame)
        for corner in cached.corners {
            cached.move(corner)
            precondition(frame.contains(cached.layer.frame))
        }
        cached.unit(cached.units[1])
        precondition(cached.celsius && decoded.text(0,celsius:true) == "0°" && decoded.text(0,celsius:false) == "32°")
        cached.receive(nil,id:cached.requestID)
        precondition(cached.failed && cached.report != nil)
        cached.toggleWidget()
        precondition(cached.timer == nil && cached.layer.contents == nil && cached.layer.isHidden)
        cached.stop()
        print("PASS city forecast, card, cache, sleep, positions, units, offline fallback and disable")
    }
}

