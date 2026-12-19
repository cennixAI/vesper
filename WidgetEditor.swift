import AppKit

private final class EditWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
private final class WidgetForm: NSPanel, NSTextFieldDelegate, NSTextViewDelegate {
    private var model: DeskWidget
    private let insertField = NSPopUpButton(frame:.zero,pullsDown:true)
    private let preview = NSImageView()
    private let name = NSTextField()
    private let text = NSTextView()
    private let tone = NSPopUpButton()
    private let sizePicker = NSSegmentedControl(labels:["Compact","Large"],trackingMode:.selectOne,target:nil,action:nil)
    private let symbol = NSPopUpButton()
    private let date = NSDatePicker()
    private let zone = NSPopUpButton()
    private let icons = ["sparkles","star.fill","heart.fill","moon.stars.fill","sunrise.fill","bolt.fill",
                         "flag.fill","pin.fill","target","checkmark.circle","note.text","hourglass","clock","calendar",
                         "airplane","mountain.2.fill","music.note","gift.fill","cup.and.saucer.fill"]
    private let zones = [""] + TimeZone.knownTimeZoneIdentifiers.sorted()
    var value: DeskWidget { model }

    init(_ card: DeskWidget, adding: Bool) {
        model = card
        let custom = card.kind == .custom
        let height: CGFloat = custom ? 562 : (card.kind == .calendar ? 408 : 450)
        super.init(contentRect:CGRect(x:0,y:0,width:410,height:height),
                   styleMask:[.titled],backing:.buffered,defer:false)
        isReleasedWhenClosed = false
        isRestorable = false
        title = (adding ? "Add " : "Edit ") + card.kind.rawValue
        let root = contentView!
        preview.imageScaling = .scaleNone
        preview.frame = CGRect(x:22,y:height-177,width:366,height:164)
        root.addSubview(preview)
        var y = height-220
        func row(_ title:String, _ control:NSView, height h:CGFloat = 28) {
            let label = NSTextField(labelWithString:title)
            label.textColor = .secondaryLabelColor
            label.frame = CGRect(x:24,y:y+4,width:67,height:20)
            root.addSubview(label)
            control.frame = CGRect(x:96,y:y+28-h,width:290,height:h)
            root.addSubview(control)
            if let c = control as? NSControl { c.target = self; c.action = #selector(change) }
            y -= h + 14
        }
        name.stringValue = card.title
        name.placeholderString = card.kind == .countdown ? "Event name" : "Optional title"
        name.delegate = self
        name.cell?.usesSingleLineMode = true
        row("Title",name)
        name.action = #selector(save)
        if custom {
            let scroll = NSScrollView()
            scroll.borderType = .bezelBorder
            scroll.hasVerticalScroller = true
            text.isRichText = false
            text.allowsUndo = true
            text.font = NSFont.systemFont(ofSize:14)
            text.textContainerInset = CGSize(width:4,height:5)
            text.string = card.body
            text.delegate = self
            text.isVerticallyResizable = true
            text.isHorizontallyResizable = false
            text.autoresizingMask = [.width]
            text.textContainer?.widthTracksTextView = true
            row("Text",scroll,height:90)
            text.frame = CGRect(origin:.zero,size:scroll.contentSize)
            scroll.documentView = text
            insertField.addItem(withTitle:"Insert Live Value")
            insertField.addItems(withTitles:DeskWidget.Field.allCases.map(\.rawValue))
            insertField.frame = CGRect(x:95,y:y+7,width:154,height:25)
            insertField.target = self
            insertField.action = #selector(insertLiveValue)
            root.addSubview(insertField)
            y -= 32
        } else if card.kind == .countdown {
            date.datePickerElements = .yearMonthDay
            date.datePickerStyle = .textFieldAndStepper
            date.dateValue = card.date
            row("Date",date)
        } else if card.kind == .clock {
            zone.addItems(withTitles:zones.map { $0.isEmpty ? "Local time" : $0.replacingOccurrences(of:"_",with:" ") })
            zone.selectItem(at:zones.firstIndex(of:card.zone) ?? 0)
            row("Zone",zone)
        }
        for key in icons {
            let item = NSMenuItem(title:key.replacingOccurrences(of:".fill",with:"")
                .replacingOccurrences(of:".",with:" ").capitalized,action:nil,keyEquivalent:"")
            item.image = NSImage(systemSymbolName:key,accessibilityDescription:key)
            symbol.menu?.addItem(item)
        }
        symbol.selectItem(at:icons.firstIndex(of:card.icon) ?? 0)
        row("Icon",symbol)
        tone.addItems(withTitles:DeskWidget.Tone.allCases.map(\.rawValue))
        tone.selectItem(at:DeskWidget.Tone.allCases.firstIndex(of:card.tone) ?? 0)
        row("Color",tone)
        sizePicker.selectedSegment = card.wide ? 1 : 0
        row("Size",sizePicker)
        let ok = NSButton(title:adding ? "Add Widget" : "Save",target:self,action:#selector(save))
        let cancel = NSButton(title:"Cancel",target:self,action:#selector(discard))
        ok.frame = CGRect(x:268,y:14,width:124,height:34)
        cancel.frame = CGRect(x:173,y:14,width:88,height:34)
        ok.keyEquivalent = "\r"
        cancel.keyEquivalent = "\u{1b}"
        root.addSubview(ok)
        root.addSubview(cancel)
        initialFirstResponder = name
        change()
    }
    @objc private func insertLiveValue() {
        let index = insertField.indexOfSelectedItem - 1
        guard DeskWidget.Field.allCases.indices.contains(index) else { return }
        makeFirstResponder(text)
        text.insertText(DeskWidget.Field.allCases[index].token,replacementRange:text.selectedRange())
        change()
    }
    // The accessory app has no main Edit menu to route standard shortcuts.
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers {
            case "v": editor.pasteAsPlainText(nil)
            case "c": editor.copy(nil)
            case "a": editor.selectAll(nil)
            case "x": editor.cut(nil)
            case "z": editor.undoManager?.undo()
            default: return super.performKeyEquivalent(with:event)
            }
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
    func controlTextDidChange(_ obj:Notification) { change() }
    func textDidChange(_ notification:Notification) { change() }
    @objc private func change() {
        model.title = name.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        model.wide = sizePicker.selectedSegment == 1
        model.icon = icons[max(0,symbol.indexOfSelectedItem)]
        model.tone = DeskWidget.Tone.allCases[max(0,tone.indexOfSelectedItem)]
        if model.kind == .custom { model.body = text.string }
        if model.kind == .countdown { model.date = date.dateValue }
        if model.kind == .clock { model.zone = zones[max(0,zone.indexOfSelectedItem)] }
        preview.image = NSImage(cgImage:model.render(),size:model.size)
    }
    @objc private func save() {
        makeFirstResponder(nil)
        change()
        sheetParent?.endSheet(self,returnCode:.OK)
    }
    @objc private func discard() { sheetParent?.endSheet(self,returnCode:.cancel) }
    override func cancelOperation(_ sender:Any?) { discard() }
}

// This canvas exists only in Edit Widgets. The actual desktop window stays
// click-through, and receives only the finished bitmap layers on Done.
@MainActor
final class WidgetEditor: NSView {
    private let board: WidgetBoard
    private let weather: WeatherWidget
    private let background: NSImage?
    private var area: CGRect
    private var draft: [DeskWidget]
    private var images = [UUID:NSImage]()
    private var activeDrag: (index:Int,offset:CGPoint)?
    private let toolbar = NSView()
    private let addButton = NSButton()
    private var editorWindow: NSWindow?
    private var completed: (() -> Void)?
    private var weatherMoved = false
    private var bottom = true
    private var form: WidgetForm?
    override var acceptsFirstResponder: Bool { true }

    init(screen:NSScreen, scene:Wallpaper, board:WidgetBoard, weather:WeatherWidget) {
        self.board = board
        self.weather = weather
        area = screen.visibleFrame.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY)
        background = scene.poster.flatMap { NSImage(contentsOf:$0) }
        draft = board.cards
        if weather.enabled {
            var card = DeskWidget(.weather)
            card.spot = WidgetSpot(weather.widgetFrame,in:area)
            draft.insert(card,at:0)
        }
        super.init(frame:CGRect(origin:.zero,size:screen.frame.size))
        for card in draft { paint(card) }
        setupBar()
    }
    required init?(coder:NSCoder) { fatalError() }
    func show(on screen:NSScreen, completion:@escaping () -> Void) {
        completed = completion
        let win = EditWindow(contentRect:screen.frame, styleMask:.borderless,backing:.buffered,defer:false)
        win.title = "Edit Vesper Widgets"
        win.isRestorable = false
        win.isReleasedWhenClosed = false
        win.hasShadow = false
        win.isMovable = false
        win.animationBehavior = .none
        win.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        win.appearance = NSAppearance(named:.darkAqua)
        win.contentView = self
        editorWindow = win
        NSApp.activate()
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(self)
    }
    func refocus() {
        NSApp.activate()
        editorWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func cancel() { finish(save:false) }
    @objc private func done() { finish(save:true) }
    override func cancelOperation(_ sender:Any?) { cancel() }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53: cancel()
        case 36,76: done()
        default:
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" { cancel() }
            else { super.keyDown(with:event) }
        }
    }
    private func finish(save:Bool) {
        if let form { editorWindow?.endSheet(form,returnCode:.cancel) }
        if save {
            let card = draft.first { $0.kind == .weather }
            weather.commit(shown:card != nil, spot:weatherMoved ? card?.spot : weather.customSpot)
            board.save(draft)
        }
        editorWindow?.orderOut(nil)
        editorWindow?.contentView = nil
        editorWindow = nil
        let finish = completed
        completed = nil
        finish?()
    }
    private func setupBar() {
        toolbar.wantsLayer = true
        let layer = toolbar.layer!
        layer.cornerRadius = 25
        layer.cornerCurve = .continuous
        layer.backgroundColor = NSColor(srgbRed:0.045,green:0.055,blue:0.105,alpha:0.94).cgColor
        layer.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        layer.borderWidth = 0.75
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width:0,height:-3)
        toolbar.frame.size = CGSize(width:590,height:54)
        addSubview(toolbar)
        func button(_ b:NSButton,_ title:String,_ x:CGFloat,_ w:CGFloat,_ action:Selector) {
            b.title = title
            b.frame = CGRect(x:x,y:10,width:w,height:34)
            b.bezelStyle = .rounded
            b.target = self
            b.action = action
            toolbar.addSubview(b)
        }
        button(addButton,"Add Widget",10,131,#selector(addMenu))
        addButton.image = NSImage(systemSymbolName:"plus",accessibilityDescription:nil)
        addButton.imagePosition = .imageLeading
        let hint = NSTextField(labelWithString:"Drag to move  ·  Double-click to edit")
        hint.textColor = NSColor.white.withAlphaComponent(0.8)
        hint.font = NSFont.systemFont(ofSize:13,weight:.medium)
        hint.alignment = .center
        hint.frame = CGRect(x:141,y:17,width:268,height:20)
        toolbar.addSubview(hint)
        button(NSButton(),"Cancel",410,78,#selector(cancel))
        let doneButton = NSButton()
        button(doneButton,"Done",495,85,#selector(done))
        doneButton.keyEquivalent = "\r"
        doneButton.bezelColor = .systemBlue
        positionBar()
    }
    private func positionBar() {
        let width = toolbar.frame.width
        func location(_ low:Bool) -> CGRect {
            CGRect(x:(area.midX-width/2).rounded(),y:low ? area.minY+20 : area.maxY-74,width:width,height:54)
        }
        func hits(_ rect:CGRect) -> Int {
            draft.filter { $0.spot.frame(size:$0.size,in:area).insetBy(dx:-15,dy:-15).intersects(rect) }.count
        }
        if let moving = activeDrag?.index {
            let target = rect(moving).insetBy(dx:-18,dy:-18)
            if target.intersects(location(bottom)) { bottom.toggle() }
        } else if hits(location(bottom)) > hits(location(!bottom)) { bottom.toggle() }
        toolbar.frame = location(bottom)
    }
    @objc private func addMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (i,kind) in DeskWidget.Kind.allCases.enumerated() {
            if i == 2 { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle:kind.rawValue + (kind == .weather ? "" : "…"),
                                    action:#selector(insert(_:)),keyEquivalent:"")
            item.target = self
            item.tag = i
            item.image = NSImage(systemSymbolName:kind.symbol,accessibilityDescription:nil)
            if kind == .weather && draft.contains(where: { $0.kind == kind }) {
                item.isEnabled = false
                item.state = .on
            }
        }
        let y = bottom ? addButton.bounds.maxY+menu.size.height+6 : -6
        menu.popUp(positioning:nil,at:CGPoint(x:0,y:y),in:addButton)
    }
    @objc private func insert(_ sender:NSMenuItem) {
        let kind = DeskWidget.Kind.allCases[sender.tag]
        let card = DeskWidget(kind)
        if kind == .weather { add(card) }
        else { configure(card,adding:true) }
    }
    private func add(_ value:DeskWidget) {
        var card = value
        if card.kind == .weather { weatherMoved = true }
        card.place(in:area,avoiding:draft.indices.map(rect) + [toolbar.frame])
        if card.kind == .weather { draft.insert(card,at:0) }
        else { draft.append(card) }
        paint(card)
        positionBar()
        needsDisplay = true
    }
    private func configure(_ card:DeskWidget, adding:Bool) {
        guard let host = window, form == nil else { return }
        if card.kind == .weather {
            let info = NSAlert()
            info.messageText = "Weather"
            info.informativeText = "Choose the city and temperature units in Vesper’s Weather menu. Drag this widget to move it."
            info.beginSheetModal(for:host)
            return
        }
        let panel = WidgetForm(card,adding:adding)
        form = panel
        host.beginSheet(panel) { [weak self, weak panel] response in
            guard let self, let panel else { return }
            self.form = nil
            if response == .OK {
                if adding { self.add(panel.value) }
                else { self.replace(panel.value) }
            }
            self.window?.makeFirstResponder(self)
        }
    }
    private func replace(_ value:DeskWidget) {
        guard let i = draft.firstIndex(where:{ $0.id == value.id }) else { return }
        var changed = value
        if changed.size != draft[i].size {
            changed.spot = WidgetSpot(CGRect(x:rect(i).minX,y:rect(i).maxY-changed.size.height,
                                              width:changed.size.width,height:changed.size.height),in:area)
        }
        draft[i] = changed
        paint(changed)
        positionBar()
        needsDisplay = true
    }
    private func paint(_ card:DeskWidget) {
        let bitmap = card.kind == .weather ? weather.preview : card.render()
        images[card.id] = NSImage(cgImage:bitmap,size:card.size)
    }
    private func rect(_ i:Int) -> CGRect { draft[i].spot.frame(size:draft[i].size,in:area) }
    private func handle(_ box:CGRect,_ right:Bool) -> CGRect {
        CGRect(x:(right ? box.maxX-6 : box.minX+6)-12,y:box.maxY-18,width:24,height:24)
    }
    private func remove(_ index:Int) {
        images.removeValue(forKey:draft.remove(at:index).id)
        positionBar()
        needsDisplay = true
    }
    override func mouseDown(with event:NSEvent) {
        let point = convert(event.locationInWindow,from:nil)
        window?.makeFirstResponder(self)
        activeDrag = nil
        for i in draft.indices.reversed() {
            let box = rect(i)
            if handle(box,false).contains(point) { remove(i); return }
            if handle(box,true).contains(point) || (box.contains(point) && event.clickCount == 2) {
                configure(draft[i],adding:false)
                return
            }
            if box.contains(point) {
                activeDrag = (i,CGPoint(x:point.x-box.minX,y:point.y-box.minY))
                NSCursor.closedHand.set()
                needsDisplay = true
                return
            }
        }
        // Free either edge if a crowded layout leaves a card behind the bar.
        if draft.indices.contains(where:{ rect($0).intersects(toolbar.frame) }) {
            bottom.toggle()
            toolbar.frame.origin.y = bottom ? area.minY+20 : area.maxY-74
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let drag = activeDrag else { return }
        let point = convert(event.locationInWindow,from:nil)
        var frame = rect(drag.index)
        frame.origin = CGPoint(x:point.x-drag.offset.x,y:point.y-drag.offset.y)
        if !event.modifierFlags.contains(.option) {
            let peers = draft.indices.filter { $0 != drag.index }.map(rect)
            let xGuides = peers.flatMap { [$0.minX,$0.maxX-frame.width,$0.maxX+16,$0.minX-frame.width-16] }
            let yGuides = peers.flatMap { [$0.minY,$0.maxY-frame.height,$0.maxY+16,$0.minY-frame.height-16] }
            let x = frame.minX, y = frame.minY
            frame.origin.x = xGuides.first(where:{ abs($0-x)<7 }) ?? x
            frame.origin.y = yGuides.first(where:{ abs($0-y)<7 }) ?? y
        }
        draft[drag.index].spot = WidgetSpot(frame,in:area)
        if draft[drag.index].kind == .weather { weatherMoved = true }
        positionBar()
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        activeDrag = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        if let image = background {
            let k = max(bounds.width/image.size.width,bounds.height/image.size.height)
            let w = image.size.width*k, h = image.size.height*k
            image.draw(in:CGRect(x:bounds.midX-w/2,y:bounds.midY-h/2,width:w,height:h))
        }
        for i in draft.indices {
            let box = rect(i)
            images[draft[i].id]?.draw(in:box)
            let path = NSBezierPath(roundedRect:box.insetBy(dx:-1,dy:-1),xRadius:23,yRadius:23)
            NSColor.white.withAlphaComponent(activeDrag?.index == i ? 0.95 : 0.35).setStroke()
            path.lineWidth = activeDrag?.index == i ? 2 : 0.7
            path.stroke()
            for right in [false,true] {
                let frame = handle(box,right)
                NSColor(white:0.96,alpha:0.97).setFill()
                NSBezierPath(ovalIn:frame).fill()
                let icon = right ? (draft[i].kind == .weather ? "info" : "pencil") : "minus"
                let cfg = NSImage.SymbolConfiguration(pointSize:13,weight:.bold).applying(.init(paletteColors:[.black]))
                NSImage(systemSymbolName:icon,accessibilityDescription:nil)?.withSymbolConfiguration(cfg)?
                    .draw(in:frame.insetBy(dx:5,dy:5))
            }
        }
    }
}

extension WidgetEditor {
    // Exercise the same views, event handlers and settings as a real layout
    // without showing any window, writing live defaults or setting a picture.
    static func verify(_ out:URL) throws {
        guard let screen = NSScreen.screens.first else { throw CocoaError(.fileNoSuchFile) }
        let suite = "local.anderson.Vesper.WidgetTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        func check(_ value:Bool, _ label:String) {
            print(value ? "PASS" : "FAIL",label)
            fflush(stdout)
        }
        func snapshot(_ view:NSView, _ name:String) throws {
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
        }
        let root = CALayer()
        let board = WidgetBoard(defaults:defaults,root:root)
        let weather = WeatherWidget(defaults:defaults)
        let area = screen.visibleFrame.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY)
        weather.layout(area)
        board.layout(area)
        let host = EditWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        host.isReleasedWhenClosed = false
        host.appearance = NSAppearance(named:.darkAqua)
        func edit() -> WidgetEditor {
            let editor = WidgetEditor(screen:screen,scene:.mojaveAurora,board:board,weather:weather)
            host.contentView = editor
            return editor
        }
        let view = edit()
        check(view.draft.count == 1 && board.cards.isEmpty && weather.enabled,"existing weather preserved")
        var note = DeskWidget(.custom)
        note.title = "Today"
        note.body = "Take a walk before the sun goes down."
        note.tone = .violet
        note.wide = true
        view.add(note)
        let panel = WidgetForm(note,adding:true)
        panel.appearance = NSAppearance(named:.darkAqua)
        check(panel.value == note,"custom editor round trip")
        try snapshot(panel.contentView!,"custom")
        check(panel.testInsert(),"custom editor inserts a live value")
        for kind in [DeskWidget.Kind.clock,.countdown,.calendar] {
            var value = DeskWidget(kind)
            if kind == .calendar { value.tone = .silver }
            if kind == .countdown {
                value.title = "Road trip"
                value.tone = .blue
                check(value.daysRemaining(Date()) == 7 && value.daysRemaining(value.date) == 0,"calendar days and today")
            }
            let form = WidgetForm(value,adding:false)
            check(form.value == value,"edit " + kind.rawValue)
            try snapshot(form.contentView!,kind.rawValue)
            view.add(value)
        }
        check(view.draft.count == 5 && view.draft.indices.allSatisfy { i in
            view.draft.indices.allSatisfy { j in i == j || !view.rect(i).intersects(view.rect(j)) }
        },"non-overlapping default placement")
        func event(_ type:NSEvent.EventType,_ point:CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:0,windowNumber:host.windowNumber,
                               context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        func drag(_ index:Int, _ dest:CGPoint) {
            let box = view.rect(index)
            view.mouseDown(with:event(.leftMouseDown,CGPoint(x:box.midX,y:box.midY)))
            view.mouseDragged(with:event(.leftMouseDragged,dest))
            view.mouseUp(with:event(.leftMouseUp,dest))
        }
        drag(0,CGPoint(x:-500,y:-500))
        check(view.rect(0).minX == area.minX+24 && view.rect(0).minY == area.minY+24,"drag weather and clamp")
        drag(1,CGPoint(x:area.minX+192,y:area.maxY-101))
        check(view.rect(1).minX == area.minX+24 && view.rect(1).maxY == area.maxY-24,"drag custom note")
        note = view.draft[1]
        note.icon = "moon.stars.fill"
        view.replace(note)
        try snapshot(view,"layout")
        view.done()
        let restored = WidgetBoard(defaults:defaults,root:CALayer())
        let restoredWeather = WeatherWidget(defaults:defaults)
        restoredWeather.layout(area)
        check(restored.cards == board.cards && restored.cards.first == note && restored.cards.count == 4 &&
              restoredWeather.widgetFrame == weather.widgetFrame && weather.customSpot != nil,"edit, save, and relaunch positions")
        let canceled = edit()
        canceled.remove(0)
        canceled.remove(0)
        canceled.cancel()
        check(board.cards.count == 4 && weather.enabled,"cancel changes")
        let removing = edit()
        removing.remove(0)
        removing.remove(0)
        removing.done()
        check(board.cards.count == 3 && !weather.enabled,"remove widgets")
        let adding = edit()
        adding.add(DeskWidget(.weather))
        adding.done()
        check(weather.enabled && area.contains(weather.widgetFrame),"add weather back")
        board.setVisible(true)
        check(board.scheduled,"shared clock timer")
        board.setVisible(false)
        check(!board.scheduled,"timer stopped when covered")
        board.save([note])
        board.setVisible(true)
        check(!board.scheduled,"static note has no timer")
        var live = note
        live.body = "It is {time} · {weekday}, {date}. Year complete {year progress}"
        board.save([live])
        check(board.scheduled && live.cadence == .minute && !live.expandedBody(at:Date()).contains("{"),"custom live values and minute schedule")
        live.body = "Today is {weekday}"
        board.save([live])
        check(board.scheduled && live.cadence == .day,"date-only custom layout uses midnight")
        board.save([])
        check(root.sublayers?.isEmpty ?? true,"layers released on removal")
        var applied = [URL]()
        let sync = LockScreenSync(defaults:defaults,directory:out.appendingPathComponent("Test Posters")) { url,_ in
            applied.append(url)
        }
        sync.sync(.mojaveDay,on:screen)
        check(applied.isEmpty,"sync is opt-in")
        sync.enabled = true
        for scene in Wallpaper.allCases {
            sync.sync(scene,on:screen)
            sync.sync(scene,on:screen)
            let size = scene.poster.flatMap { NSImage(contentsOf:$0)?.representations.first }
            check(!sync.failed && applied.last?.lastPathComponent.hasPrefix(scene.rawValue+"-") == true &&
                (size?.pixelsWide ?? 0) >= 2500 && FileManager.default.contentsEqual(atPath:applied.last!.path, andPath:scene.poster!.path),
                "full-resolution lock frame " + scene.rawValue)
        }
        sync.enabled = false
        sync.sync(.vesper,on:screen)
        check(applied.count == Wallpaper.allCases.count,"no redundant sync writes, off holds picture")
        let screens = NSScreen.screens
        var synced = [CGDirectDisplayID]()
        let multi = LockScreenSync(defaults:defaults,directory:out.appendingPathComponent("Test Posters")) { _,display in
            synced.append(display.vesperDisplayID)
        }
        multi.enabled = true
        multi.sync(.nebula,on:screens)
        multi.sync(.nebula,on:Array(screens.reversed()))
        check(synced.count == screens.count && Set(synced) == Set(screens.map(\.vesperDisplayID)), "one still per screen without repeats on reorder")
        if screens.count > 1 {
            synced.removeAll()
            let partial = LockScreenSync(defaults:defaults,directory:out.appendingPathComponent("Test Posters")) { _,display in
                synced.append(display.vesperDisplayID)
                if synced.count == 1 { throw CocoaError(.fileWriteNoPermission) }
            }
            partial.sync(.nebula,on:screens)
            check(partial.failed && synced.count == screens.count, "sync failure on one screen allows the others to update")
        }
        let failed = LockScreenSync(defaults:defaults,directory:out) { _,_ in throw CocoaError(.fileWriteNoPermission) }
        failed.enabled = true
        failed.sync(.mojaveDay,on:screen)
        check(failed.failed,"sync error is reported")
    }
}

private extension WidgetForm {
    func testInsert() -> Bool {
        let previous = model.body
        text.setSelectedRange(NSRange(location:(previous as NSString).length,length:0))
        insertField.selectItem(at:1)
        insertLiveValue()
        return model.body == previous + "{time}"
    }
}
