import AppKit

// Relative travel in the usable portion of the screen. A card at the right
// edge stays at the right edge when the Dock moves or the resolution changes.
struct WidgetSpot: Codable, Equatable {
    var x: CGFloat = 0
    var y: CGFloat = 1
    static let padding: CGFloat = 24
    init() {}
    init(_ rect: CGRect, in area: CGRect) {
        let safe = area.insetBy(dx:Self.padding, dy:Self.padding)
        x = min(1, max(0, (rect.minX - safe.minX) / max(1, safe.width - rect.width)))
        y = min(1, max(0, (rect.minY - safe.minY) / max(1, safe.height - rect.height)))
    }
    func frame(size: CGSize, in area: CGRect) -> CGRect {
        let safe = area.insetBy(dx:Self.padding, dy:Self.padding)
        let left = safe.minX + max(0, safe.width-size.width) * min(1,max(0,x))
        let bottom = safe.minY + max(0, safe.height-size.height) * min(1,max(0,y))
        return CGRect(x:left.rounded(),y:bottom.rounded(),width:size.width,height:size.height)
    }
}

struct DeskWidget: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case custom = "Custom Widget", countdown = "Countdown", clock = "Clock", calendar = "Calendar", weather = "Weather"
        var symbol: String {
            switch self {
            case .custom: return "note.text"
            case .countdown: return "hourglass"
            case .clock: return "clock"
            case .calendar: return "calendar"
            case .weather: return "cloud.sun"
            }
        }
    }
    enum Tone: String, Codable, CaseIterable {
        case midnight = "Midnight", blue = "Blue", violet = "Violet", silver = "Silver"
        var colors: (NSColor, NSColor, NSColor) {
            func rgb(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
                NSColor(srgbRed: CGFloat(value >> 16)/255, green:CGFloat((value >> 8)&255)/255,
                        blue:CGFloat(value&255)/255, alpha:alpha)
            }
            switch self {
            case .midnight: return (rgb(0x202943,0.83),rgb(0x080c1a,0.8),rgb(0xb8d6ff))
            case .blue: return (rgb(0x2d61ba,0.87),rgb(0x101e53,0.87),rgb(0xc6e8ff))
            case .violet: return (rgb(0x674999,0.86),rgb(0x1b123e,0.86),rgb(0xe2ccff))
            case .silver: return (rgb(0xf6faff,0.93),rgb(0xc5d1ea,0.86),rgb(0x3b5078))
            }
        }
    }
    var id = UUID()
    var kind: Kind
    var spot = WidgetSpot()
    var title = ""
    var body = ""
    var icon = "sparkles"
    var tone = Tone.midnight
    var wide = false
    var date = Calendar.current.date(byAdding:.day,value:7,to:Date()) ?? Date()
    var zone = ""
    var size: CGSize { wide ? CGSize(width:336,height:154) : CGSize(width:214,height:115) }
    // Offer live values as data, without evaluating arbitrary scripts.
    enum Field: String, CaseIterable {
        case time = "Time", date = "Date", weekday = "Weekday", progress = "Year progress"
        var token: String { "{" + rawValue.lowercased() + "}" }
        func text(at now:Date) -> String {
            switch self {
            case .time: return now.formatted(date:.omitted,time:.shortened)
            case .date: return now.formatted(.dateTime.month().day().year())
            case .weekday: return now.formatted(.dateTime.weekday(.wide))
            case .progress:
                let cal = Calendar.current
                let elapsed = (cal.ordinality(of:.day,in:.year,for:now) ?? 1)-1
                let total = cal.range(of:.day,in:.year,for:now)?.count ?? 365
                return String(elapsed * 100 / total) + "%"
            }
        }
    }
    func expandedBody(at now:Date) -> String {
        Field.allCases.reduce(body) { value,field in
            guard value.contains(field.token) else { return value }
            return value.replacingOccurrences(of:field.token,with:field.text(at:now))
        }
    }
    var cadence: Calendar.Component? {
        switch kind {
        case .custom:
            if body.contains(Field.time.token) { return .minute }
            return Field.allCases.contains { body.contains($0.token) } ? .day : nil
        case .calendar, .countdown: return .day
        case .clock: return .minute
        case .weather: return nil
        }
    }
    var timeZone: TimeZone { TimeZone(identifier:zone) ?? .autoupdatingCurrent }
    init(_ kind: Kind) {
        self.kind = kind
        if kind != .custom { icon = kind.symbol }
    }
    func daysRemaining(_ now: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day],from:cal.startOfDay(for:now),to:cal.startOfDay(for:date)).day ?? 0
    }
    mutating func place(in area: CGRect, avoiding others: [CGRect]) {
        let safe = area.insetBy(dx:WidgetSpot.padding,dy:WidgetSpot.padding)
        var y = safe.maxY - size.height
        while y >= safe.minY {
            var x = safe.minX
            while x + size.width <= safe.maxX {
                let rect = CGRect(origin:CGPoint(x:x,y:y),size:size)
                let conflict = others.filter { $0.insetBy(dx:-15,dy:-15).intersects(rect) }
                if conflict.isEmpty { spot = WidgetSpot(rect,in:area); return }
                x = (conflict.map(\.maxX).max() ?? x) + 16
            }
            y -= size.height + 16
        }
        spot.x = 0.5
        spot.y = 0.5
    }

    @MainActor func render(at now: Date = Date()) -> CGImage {
        let width = size.width, height = size.height
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:Int(width)*2, pixelsHigh:Int(height)*2,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
            bytesPerRow:0,bitsPerPixel:0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        let gc = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current = gc
        defer { NSGraphicsContext.restoreGraphicsState() }
        let path = NSBezierPath(roundedRect:CGRect(origin:.zero,size:size).insetBy(dx:0.5,dy:0.5),
                                xRadius:22,yRadius:22)
        let (top,bottom,accent) = tone.colors
        let ink: NSColor = tone == .silver ? NSColor(srgbRed:0.09,green:0.13,blue:0.24,alpha:1) : .white
        NSGradient(starting:top,ending:bottom)?.draw(in:path,angle:-64)
        NSColor.white.withAlphaComponent(0.25).setStroke()
        path.lineWidth = 0.75
        path.stroke()
        let pad: CGFloat = wide ? 20 : 16
        let content = width - 2*pad
        func label(_ s: String, _ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ font: NSFont,
                   color: NSColor? = nil, center: Bool = false, lines: CGFloat? = nil) {
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = lines == nil ? .byTruncatingTail : .byWordWrapping
            p.alignment = center ? .center : .left
            let h = lines ?? (ceil(font.ascender-font.descender+font.leading)+3)
            (s as NSString).draw(with:CGRect(x:x,y:height-top-h,width:w,height:h),
                options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine,.usesFontLeading],
                attributes:[.font:font,.foregroundColor:color ?? ink,.paragraphStyle:p])
        }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        func format(_ day: Date, _ template: String) -> String {
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from:day)
        }
        let heading: String
        if !title.isEmpty { heading = title }
        else {
            switch kind {
            case .calendar: heading = format(now,"MMMM yyyy")
            case .clock: heading = zone.isEmpty ? "Local time" : String(zone.split(separator:"/").last ?? "").replacingOccurrences(of:"_",with:" ")
            case .custom: heading = "Note"
            default: heading = kind.rawValue
            }
        }
        label(heading,pad,pad-2,content-26,.systemFont(ofSize:wide ? 16 : 14,weight:.semibold))
        let cfg = NSImage.SymbolConfiguration(pointSize:16,weight:.medium).applying(.init(paletteColors:[accent]))
        if let image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)?.withSymbolConfiguration(cfg) {
            let scale = min(20/image.size.width,18/image.size.height)
            let w = image.size.width*scale, h = image.size.height*scale
            image.draw(in:CGRect(x:width-pad-10-w/2,y:height-pad-7-h/2,width:w,height:h))
        }
        let sub = NSFont.systemFont(ofSize:wide ? 15 : 13,weight:.medium)
        switch kind {
        case .custom:
            let bodyY: CGFloat = wide ? 49 : 40
            label(body.isEmpty ? "Write a note…" : expandedBody(at:now),pad,bodyY,content,
                  .systemFont(ofSize:wide ? 17 : 15,weight:.regular),color:ink.withAlphaComponent(0.92),
                  lines:height-bodyY-10)
        case .countdown:
            let d = daysRemaining(now)
            let unit = abs(d) == 1 ? "day" : "days"
            let text = d == 0 ? "Today" : "\(abs(d)) \(unit)" + (d < 0 ? " ago" : "")
            var fs: CGFloat = wide ? 46 : 32
            while fs > 15 && (text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:fs,weight:.medium)]).width > content { fs -= 1 }
            label(text,pad-1,wide ? 49 : 38,content+2,.systemFont(ofSize:fs,weight:.medium))
            label(format(date,"MMM d yyyy"),pad,height-pad-15,content,sub,color:accent)
        case .clock:
            let time = format(now,"jm")
            var fs: CGFloat = wide ? 52 : 36
            while fs > 17 && (time as NSString).size(withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:fs,weight:.light)]).width > content { fs -= 1 }
            label(time,pad-2,wide ? 44 : 35,content+4,.monospacedDigitSystemFont(ofSize:fs,weight:.light))
            label(format(now,"EEE MMM d"),pad,height-pad-15,content,sub,color:accent)
        case .calendar:
            let cal = Calendar.current
            let start = cal.dateInterval(of:.weekOfYear,for:now)?.start ?? now
            let step = (content+6)/7
            for i in 0..<7 {
                guard let day = cal.date(byAdding:.day,value:i,to:start) else { continue }
                let x = pad-3 + step*CGFloat(i)
                let highlight = cal.isDate(day,inSameDayAs:now)
                let y: CGFloat = wide ? 98 : 73
                let r: CGFloat = wide ? 17 : 12
                if highlight {
                    accent.setFill()
                    NSBezierPath(ovalIn:CGRect(x:x+step/2-r,y:height-y-9-r,width:2*r,height:2*r)).fill()
                }
                label(format(day,wide ? "EEE" : "EEEEE"),x,wide ? 60 : 47,step,.systemFont(ofSize:wide ? 12 : 11,weight:.medium),color:accent,center:true)
                label(format(day,"d"),x,y,step,.systemFont(ofSize:wide ? 16 : 13,weight:.semibold),
                    color:highlight ? (tone == .silver ? .white : .black) : ink, center:true)
            }
        case .weather: break // WeatherWidget supplies its live card.
        }
        gc.flushGraphics()
        return rep.cgImage!
    }
}

@MainActor
final class WidgetBoard {
    private static let key = "DesktopWidgets"
    private let defaults: UserDefaults
    private let root: CALayer
    private var layers = [CALayer]()
    private var visible = false
    private var timer: Timer?
    private var area = CGRect.zero
    private(set) var cards: [DeskWidget]
    var scheduled: Bool { timer != nil }

    init(defaults: UserDefaults, root: CALayer) {
        self.defaults = defaults
        self.root = root
        cards = (defaults.data(forKey:Self.key).flatMap { try? JSONDecoder().decode([DeskWidget].self,from:$0) } ?? [])
            .filter { $0.kind != .weather }
        rebuild()
    }
    func save(_ widgets: [DeskWidget]) {
        cards = widgets.filter { $0.kind != .weather }
        defaults.set(try? JSONEncoder().encode(cards),forKey:Self.key)
        rebuild()
    }
    private func rebuild() {
        for layer in layers { layer.removeFromSuperlayer() }
        layers = cards.map { card in
            let layer = CALayer()
            layer.zPosition = 2
            layer.contentsScale = 2
            layer.contents = card.render()
            root.addSublayer(layer)
            return layer
        }
        layout(area)
        schedule()
    }
    func layout(_ bounds: CGRect) {
        area = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (card,layer) in zip(cards,layers) { layer.frame = card.spot.frame(size:card.size,in:area) }
        CATransaction.commit()
    }
    func setVisible(_ shown: Bool) {
        guard shown != visible else { return }
        visible = shown
        if shown { updateTime() } else { schedule() }
    }
    func updateTime(midnight: Bool = true) {
        guard visible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (card,layer) in zip(cards,layers) where card.cadence == .minute ||
            (midnight && card.cadence == .day) {
            layer.contents = card.render()
        }
        CATransaction.commit()
        schedule()
    }
    // One boundary timer for all clocks. Calendar-only layouts wake at local
    // midnight. Notes have no timers. Hidden layouts perform no scheduled work.
    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard visible, cards.contains(where: { $0.cadence != nil }) else { return }
        let now = Date()
        let component: Calendar.Component = cards.contains(where: { $0.cadence == .minute }) ? .minute : .day
        guard let next = Calendar.current.dateInterval(of:component,for:now)?.end else { return }
        let t = Timer(fire:next.addingTimeInterval(0.05),interval:0,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.updateTime(midnight:!Calendar.current.isDateInToday(now)) }
        }
        timer = t
        RunLoop.main.add(t,forMode:.common)
    }
}
