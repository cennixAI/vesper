import AppKit
import AVFoundation

final class Background: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// The screen saver, session, and display power can change independently.
struct PlaybackState {
    enum Block { case screenLock, screenSaver, session, sleep, displaySleep, noDisplay }
    var blocked: Set<Block> = []
    var paused = false
    var hidden = false
    var visible: Bool { blocked.isEmpty && !hidden }
    var covered = true
    var playing: Bool { visible && !paused && !covered }
}

@MainActor
final class Vesper: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var primary: DesktopSurface!
    private var desktops: [DesktopSurface] = []
    private var layer: AVPlayerLayer { primary.layer }
    private var window: Background { primary.window }
    private var meteors: ShootingStars { primary.meteors }
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let spaceMenu = NSMenu(title:"Space")
    private let spaceItem = NSMenuItem(title:"Space",action:nil,keyEquivalent:"")
    private var starsItem: NSMenuItem!
    private var starsEnabled = true
    private var weather: WeatherWidget?
    private var board: WidgetBoard?
    private var editor: WidgetEditor?
    private var lockSync: LockScreenSync?
    private var syncItem: NSMenuItem!
    private var widgetsItem: NSMenuItem!
    private var groups: [DayCycle: NSMenuItem] = [:]
    private var autoItems: [DayCycle: NSMenuItem] = [:]
    private var activeCycle: DayCycle?
    private var sceneTimer: Timer?
    private var testDate: Date?
    private var currentDate: Date { testDate ?? Date() }
    private var state = PlaybackState()
    private var coverageTimer: Timer?
    private var testRects: [CGRect]?
    private var pauseItem: NSMenuItem!
    private var hideItem: NSMenuItem!
    private var choices: [Wallpaper: NSMenuItem] = [:]
    private var selected: Wallpaper = .vesper
    private var preferences = UserDefaults.standard
    private var logging = CommandLine.arguments.contains("--verify")
    private let orbitTest = CommandLine.arguments.contains("--test-orbit")
    private var test = CommandLine.arguments.contains("--test") || CommandLine.arguments.contains("--test-orbit")
    private let galleryTest = CommandLine.arguments.contains("--test-gallery")
    private let measuring = CommandLine.arguments.contains("--measure-weather")

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of:"--test-widgets"), index+1 < CommandLine.arguments.count {
            let out = URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true)
            DispatchQueue.main.async {
                do { try WidgetEditor.verify(out) } catch { print("FAIL widgets",error) }
                fflush(stdout)
                NSApp.terminate(nil)
            }
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--test-weather"), index + 1 < CommandLine.arguments.count {
            let output = URL(fileURLWithPath:CommandLine.arguments[index+1])
            let suite = "local.anderson.Vesper.Tests." + UUID().uuidString
            let temp = UserDefaults(suiteName:suite)!
            Task { @MainActor in
                defer { temp.removePersistentDomain(forName:suite) }
                do { try await WeatherWidget(defaults:temp).verify(output) }
                catch { print("FAIL weather",error) }
                fflush(stdout)
                NSApp.terminate(nil)
            }
            return
        }
        if galleryTest || test {
            preferences = UserDefaults(suiteName: "local.anderson.Vesper.CollectionTests")!
            preferences.removeObject(forKey: Wallpaper.preference)
            preferences.removeObject(forKey: DayCycle.preference)
            preferences.set(false,forKey:"WeatherShown")
            preferences.removeObject(forKey:ShootingStars.key)
        }
        starsEnabled = preferences.object(forKey:ShootingStars.key) as? Bool ?? true
        if orbitTest { selected = .orbit }
        if !test {
            selected = Wallpaper.restored(from: preferences)
            activeCycle = DayCycle.restored(from: preferences, selected: selected)
            if let cycle = activeCycle {
                selected = cycle.scene(at: currentDate)
                rememberChoice()
            }
        }
        guard let movie = selected.movie else {
            NSApp.terminate(nil)
            return
        }
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: movie))
        primary = DesktopSurface(player: player)
        let view = primary.view
        if !measuring, let root = view.layer {
            weather = WeatherWidget(defaults:preferences)
            weather?.attach(to:root)
            board = WidgetBoard(defaults:preferences,root:root)
            if !galleryTest && !test { lockSync = LockScreenSync(defaults:preferences) }
        }
        buildMenu()
        if test || galleryTest || measuring { testRects = [] }
        subscribe()
        layout()
        if logging || test {
            for t in [1.0, 3.5, 9.0, 123.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.sample("playback") }
            }
        }
        if measuring {
            // Compare one process, queue and playhead, with no user settings changed.
            let suite = "local.anderson.Vesper.Measure." + UUID().uuidString
            let temporary = UserDefaults(suiteName:suite)!
            DispatchQueue.main.asyncAfter(deadline:.now()+5.5) { self.sample("before") }
            DispatchQueue.main.asyncAfter(deadline:.now()+7) {
                self.weather = WeatherWidget(defaults:temporary)
                self.weather?.attach(to:view.layer!)
                self.layout()
                self.weather?.setVisible(true)
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+16.5) {
                self.sample("after")
                print("weatherCache",temporary.data(forKey:"WeatherCache") != nil)
                fflush(stdout)
                temporary.removePersistentDomain(forName:suite)
                NSApp.terminate(nil)
            }
        } else if test {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.runChecks() }
        } else if galleryTest {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.checkCollection() }
        }
    }

    private func buildMenu() {
        // AppKit persists status item visibility across launches. The diagnostic
        // menu can exercise its actions without registering a status item at all.
        if !galleryTest && !test && !measuring {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            statusItem?.isVisible = true
        }
        menu.delegate = self
        menu.autoenablesItems = false
        func action(in list: NSMenu, _ text: String, _ selector: Selector,
                    symbol: String? = nil, key: String = "") -> NSMenuItem {
            let item = list.addItem(withTitle: text, action: selector, keyEquivalent: key)
            item.target = self
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            return item
        }
        func addScene(_ scene: Wallpaper, to list: NSMenu) {
            guard scene.movie != nil else { return }
            let item = action(in: list, scene.sceneTitle, #selector(choose(_:)))
            item.image = scene.thumbnail
            item.representedObject = scene.rawValue
            if #available(macOS 14.4, *) {
                if scene == .montereyMidnight { item.subtitle = "Northern Lights" }
                if scene == .mojaveAurora { item.subtitle = "Midnight – 4 AM in Automatic" }
            }
            if scene == .pulsar {
                item.toolTip = "Twin beams sweep past a rotating neutron star."
            } else if scene == .wormhole {
                item.toolTip = "Starlight spirals into a portal onto a second sky."
            } else if scene == .nebula {
                item.toolTip = "Layers of violet and blue dust drift across the stars."
            } else if scene == .infinity {
                item.toolTip = "A luminous Möbius strip twists through a figure eight."
            } else if scene == .tesseract {
                item.toolTip = "A 4D hypercube turns through itself once every 90 seconds."
            } else if scene == .blackHole {
                item.toolTip = "Violet streams race around a black hole beneath a rippling blue jet."
            } else if scene == .orbit {
                item.toolTip = "NASA Blue Marble and Black Marble imagery. Coordinates mark the center of the view."
            }
            choices[scene] = item
        }
        menu.addItem(.sectionHeader(title: "Dynamic Wallpapers"))
        for cycle in DayCycle.allCases {
            let item = NSMenuItem(title: cycle.rawValue, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: cycle.rawValue)
            submenu.autoenablesItems = false
            let automatic = action(in: submenu, "Automatic", #selector(chooseCycle(_:)), symbol: "clock")
            automatic.representedObject = cycle.rawValue
            autoItems[cycle] = automatic
            submenu.addItem(.separator())
            submenu.addItem(.sectionHeader(title: "Keep One Scene"))
            for scene in cycle.scenes { addScene(scene, to: submenu) }
            item.submenu = submenu
            menu.addItem(item)
            groups[cycle] = item
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Single Wallpapers"))
        spaceMenu.autoenablesItems = false
        for scene in Wallpaper.space { addScene(scene,to:spaceMenu) }
        spaceItem.submenu = spaceMenu
        menu.addItem(spaceItem)
        for scene in Wallpaper.allCases where scene.cycle == nil && !scene.inSpace { addScene(scene, to: menu) }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:"Desktop"))
        widgetsItem = action(in:menu,"Edit Widgets…",#selector(editWidgets),symbol:"square.grid.2x2",key:"e")
        if let weather { menu.addItem(weather.item) }
        starsItem = action(in:menu,"Shooting Stars",#selector(toggleStars),symbol:"sparkles")
        starsItem.toolTip = "Occasional streaks in space, on Tesseract and Infinity, and in night scenes. Vesper and Ember follow local night."
        syncItem = action(in:menu,"Sync Lock Screen",#selector(toggleSync),symbol:"lock")
        menu.addItem(.separator())
        pauseItem = action(in: menu, "Pause Motion", #selector(togglePause), symbol: "pause")
        hideItem = action(in: menu, "Show Original Wallpaper", #selector(toggleWallpaper), symbol: "desktopcomputer")
        menu.addItem(.separator())
        _ = action(in: menu, "Quit Vesper", #selector(quit), symbol: "power", key: "q")
        statusItem?.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) { refreshMenu() }

    private func refreshMenu() {
        let now = currentDate
        for (wallpaper, item) in choices {
            item.state = activeCycle == nil && wallpaper == selected && !state.hidden ? .on : .off
        }
        for (cycle, group) in groups {
            let active = !state.hidden && selected.cycle == cycle
            let automatic = activeCycle == cycle
            group.state = active ? .on : .off
            autoItems[cycle]?.state = active && automatic ? .on : .off
            let timed = cycle.scene(at: now)
            group.image = choices[active ? selected : timed]?.image
            if #available(macOS 14.4, *) {
                let detail = automatic ? "Automatic · \(selected.sceneTitle)" : selected.sceneTitle
                group.subtitle = active ? detail : "\(cycle.scenes.count) scenes"
                if let next = cycle.nextChange(after: now) {
                    let until = cycle.startLabel(for: cycle.scene(at: next))
                    autoItems[cycle]?.subtitle = "\(timed.sceneTitle) until \(until)"
                }
            }
        }
        let showingSpace = selected.inSpace && !state.hidden
        spaceItem.state = showingSpace ? .on : .off
        spaceItem.image = choices[showingSpace ? selected : .pulsar]?.image
        starsItem.state = starsEnabled ? .on : .off
        if #available(macOS 14.4, *) {
            spaceItem.subtitle = showingSpace ? selected.title : "5 scenes"
            choices[.orbit]?.subtitle = selected == .orbit && !state.hidden ?
                OrbitTrack.caption(at: player.currentTime().seconds) : "Earth at night  ·  20 min"
        }
        let syncing = lockSync?.enabled == true
        syncItem.state = syncing ? .on : .off
        syncItem.isEnabled = lockSync != nil && !state.hidden
        widgetsItem.isEnabled = board != nil && !state.hidden
        if #available(macOS 14.4, *) {
            syncItem.subtitle = lockSync?.failed == true ? "Couldn’t apply picture · toggle to retry" :
                syncing ? "Still · " + selected.title : "Use a matching still without widgets"
        }
        let symbol = state.hidden ? "moon" : state.paused ? "pause.circle" : "moon.stars.fill"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Vesper")
        image?.isTemplate = true
        statusItem?.button?.image = image
        let autoPaused = state.visible && !state.paused && state.covered
        statusItem?.button?.toolTip = state.hidden ? "Vesper · Hidden" :
            autoPaused ? "\(selected.title) paused while desktop is covered" : "Vesper · \(selected.title)"
        pauseItem.title = state.paused ? "Resume Motion" : "Pause Motion"
        pauseItem.image = NSImage(systemSymbolName: state.paused ? "play" : "pause", accessibilityDescription: nil)
        if #available(macOS 14.4, *) { pauseItem.subtitle = autoPaused ? "Paused while covered" : nil }
        pauseItem.isEnabled = !state.hidden
        hideItem.title = state.hidden ? "Show Vesper" : "Hide Vesper"
    }

    @objc private func editWidgets() {
        guard state.visible, let screen = window.screen, let board, let weather else { return }
        if let editor { editor.refocus(); return }
        let view = WidgetEditor(screen:screen,scene:selected,board:board,weather:weather)
        editor = view
        view.show(on:screen) { [weak self] in
            self?.editor = nil
            self?.layout()
        }
        updatePlayback()
    }

    @objc private func toggleStars() {
        starsEnabled.toggle()
        preferences.set(starsEnabled,forKey:ShootingStars.key)
        updatePlayback()
        if starsEnabled { desktops.forEach { $0.meteors.emit() } }
        refreshMenu()
    }

    @objc private func toggleSync() {
        guard let lockSync else { return }
        lockSync.enabled.toggle()
        reconcile()
    }

    @objc private func spaceChanged() {
        lockSync?.invalidate()
        layout()
    }

    // Only the current scene is decoded. Time changes use a single one-shot timer
    // and are re-evaluated when the Mac wakes, unlocks or changes time zone.
    private func loadScene(_ choice: Wallpaper) {
        guard choice != selected, let url = choice.movie else { return }
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        selected = choice
    }

    private func rememberChoice() {
        preferences.set(selected.rawValue, forKey: Wallpaper.preference)
        preferences.set(activeCycle?.rawValue ?? "Fixed", forKey: DayCycle.preference)
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let choice = Wallpaper(rawValue: id),
              choice.movie != nil else { return }
        activeCycle = nil
        loadScene(choice)
        rememberChoice()
        state.hidden = false
        reconcile()
    }

    @objc private func chooseCycle(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let cycle = DayCycle(rawValue: id),
              cycle.scenes.allSatisfy({ $0.movie != nil }) else { return }
        activeCycle = cycle
        loadScene(cycle.scene(at: currentDate))
        rememberChoice()
        state.hidden = false
        reconcile()
    }

    @objc private func clockChanged() {
        board?.updateTime()
        reconcile()
    }

    private func syncCycle() {
        sceneTimer?.invalidate()
        sceneTimer = nil
        guard let cycle = activeCycle, state.visible, !state.paused else { return }
        let now = currentDate
        let due = cycle.scene(at: now)
        if selected != due {
            loadScene(due)
            rememberChoice()
        }
        guard let next = cycle.nextChange(after: now) else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.clockChanged() }
        }
        sceneTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func subscribe() {
        for name in [NSNotification.Name.NSSystemClockDidChange, NSNotification.Name.NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
        let work = NSWorkspace.shared.notificationCenter
        for key in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                    NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                    NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            work.addObserver(self, selector: #selector(power(_:)), name: key, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screensaver.didstart", "com.apple.screensaver.didstop"] {
            distributed.addObserver(self, selector: #selector(screen(_:)), name: Notification.Name(name),
                                    object: nil, suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(layout),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        work.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            work.addObserver(self, selector: #selector(visibilityChanged), name: name, object: nil)
        }
    }

    @objc private func power(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.screensDidSleepNotification: state.blocked.insert(.displaySleep)
        case NSWorkspace.screensDidWakeNotification: state.blocked.remove(.displaySleep)
        case NSWorkspace.willSleepNotification: state.blocked.insert(.sleep)
        case NSWorkspace.didWakeNotification: state.blocked.remove(.sleep)
        case NSWorkspace.sessionDidResignActiveNotification: state.blocked.insert(.session)
        case NSWorkspace.sessionDidBecomeActiveNotification: state.blocked.remove(.session)
        default: return
        }
        layout()
    }

    @objc private func screen(_ notification: Notification) {
        switch notification.name.rawValue {
        case "com.apple.screenIsLocked": state.blocked.insert(.screenLock)
        case "com.apple.screenIsUnlocked":
            state.blocked.remove(.screenLock)
            state.blocked.remove(.screenSaver)
        case "com.apple.screensaver.didstart": state.blocked.insert(.screenSaver)
        case "com.apple.screensaver.didstop": state.blocked.remove(.screenSaver)
        default: return
        }
        reconcile()
    }

    @objc private func layout() {
        // The single-window occlusion diagnostic uses its own physical cover.
        arrange(NSScreen.screens, single: test)
    }

    private func arrange(_ screens: [NSScreen], single: Bool = false) {
        let anchor = screens.first { CGDisplayIsBuiltin($0.vesperDisplayID) != 0 } ?? screens.first
        let old = desktops
        var next = [DesktopSurface]()
        if let anchor {
            primary.place(on: anchor)
            next.append(primary)
            if !single {
                for screen in screens where screen.vesperDisplayID != anchor.vesperDisplayID {
                    let surface = old.first {
                        $0 !== primary && $0.screen?.vesperDisplayID == screen.vesperDisplayID
                    } ?? DesktopSurface(player: player)
                    surface.place(on: screen)
                    next.append(surface)
                }
            }
            let area = anchor.visibleFrame.offsetBy(dx: -anchor.frame.minX, dy: -anchor.frame.minY)
            weather?.layout(area)
            board?.layout(area)
            state.blocked.remove(.noDisplay)
        } else {
            state.blocked.insert(.noDisplay)
        }
        desktops = next
        for surface in old where !next.contains(where: { $0 === surface }) {
            if surface === primary {
                primary.uncovered = false
                primary.meteors.set(nil)
                primary.window.orderOut(nil)
            } else { surface.detach() }
        }
        if next.isEmpty { lockSync?.invalidate() }
        reconcile()
    }

    private func reconcile() {
        syncCycle()
        if state.visible {
            for surface in desktops where !surface.window.isVisible {
                // Keep the test gallery underneath the user's real wallpaper.
                if galleryTest {
                    surface.window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
                }
                surface.window.orderFrontRegardless()
            }
            lockSync?.sync(selected, on: desktops.compactMap(\.screen))
        } else {
            desktops.forEach { $0.window.orderOut(nil) }
            editor?.cancel()
        }
        updatePlayback()
        refreshMenu()
    }

    @objc private func visibilityChanged() {
        // Recheck on the next run loop after window ordering and Space changes.
        DispatchQueue.main.async { [weak self] in self?.updatePlayback() }
    }

    @objc private func checkForResize(_ timer: Timer) { updatePlayback() }

    private func updatePlayback() {
        let wasCovered = state.covered
        // One window-list read covers every display. Never stop the shared
        // clock just because a different display has a maximized window.
        var rects = testRects
        var needsResizeCheck = false
        for surface in desktops {
            let w = surface.window
            let exposed = galleryTest || (w.isOnActiveSpace && w.occlusionState.contains(.visible))
            surface.uncovered = state.visible && editor == nil && w.isVisible && exposed
            if surface.uncovered, !state.paused, let screen = surface.screen {
                needsResizeCheck = true
                if rects == nil { rects = DesktopCoverage.appRects() }
                surface.uncovered = !DesktopCoverage.covered(DesktopCoverage.workArea(screen), by: rects ?? [])
            }
        }
        state.covered = !desktops.contains(where: { $0.uncovered })
        if needsResizeCheck {
            if coverageTimer == nil {
                let timer = Timer(timeInterval: 1.5, target: self,
                    selector: #selector(checkForResize(_:)), userInfo: nil, repeats: true)
                timer.tolerance = 0.25
                RunLoop.main.add(timer, forMode: .common)
                coverageTimer = timer
            }
        } else {
            coverageTimer?.invalidate()
            coverageTimer = nil
        }
        if state.playing {
            if player.timeControlStatus == .paused { player.play() }
        } else if player.timeControlStatus != .paused {
            player.pause()
        }
        let skyVisible = !measuring && state.playing && starsEnabled && selected.showsMeteors(at:currentDate)
        for surface in desktops {
            surface.meteors.set(skyVisible && surface.uncovered ? selected : nil)
        }
        weather?.setVisible(state.visible && primary.uncovered)
        board?.setVisible(state.visible && primary.uncovered)
        if wasCovered != state.covered { refreshMenu() }
    }

    @objc private func togglePause() { state.paused.toggle(); reconcile() }
    @objc private func toggleWallpaper() { state.hidden.toggle(); reconcile() }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem?.button?.performClick(nil)
        return false
    }
    func applicationWillTerminate(_ notification: Notification) {
        desktops.forEach { $0.detach() }
        board?.setVisible(false)
        weather?.stop()
        coverageTimer?.invalidate()
        sceneTimer?.invalidate()
        player.pause()
        looper?.disableLooping()
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    // Verification runs on demand, never records the screen or other windows.
    private func sample(_ name: String) {
        let own = CGWindowListCopyWindowInfo(.optionIncludingWindow,CGWindowID(window.windowNumber)) as? [[String:Any]]
        let actualLevel = own?.first?[kCGWindowLayer as String] ?? "?"
        let onscreen = own?.first?[kCGWindowIsOnscreen as String] ?? "?"
        print("\(name) time=\(player.currentTime().seconds) rate=\(player.rate) ready=\(layer.isReadyForDisplay) loops=\(looper?.loopCount ?? -1) frame=\(window.frame) scale=\(layer.contentsScale) level=\(actualLevel) desktop=\(CGWindowLevelForKey(.desktopWindow)) icons=\(CGWindowLevelForKey(.desktopIconWindow)) onscreen=\(onscreen) clickThrough=\(window.ignoresMouseEvents) menu=\(statusItem?.isVisible ?? false) covered=\(state.covered) exposed=\(window.occlusionState.contains(.visible)) manual=\(state.paused) timer=\(coverageTimer != nil)")
        print("selected=\(selected.rawValue) mode=\(activeCycle?.rawValue ?? "Fixed") groups=\(groups.count) choices=\(choices.count) thumbnails=\(choices.values.filter { $0.image != nil }.count)")
        print("shootingStars=\(starsEnabled) scheduled=\(meteors.scheduled) streak=\(meteors.animating)")
        print("widgets=\(board?.cards.count ?? 0) weather=\(weather?.enabled == true) widgetTimer=\(board?.scheduled == true) sync=\(lockSync?.enabled == true) syncFailed=\(lockSync?.failed == true) poster=\(window.screen.flatMap { NSWorkspace.shared.desktopImageURL(for:$0)?.lastPathComponent } ?? "-")")
        for surface in desktops {
            guard let screen = surface.screen else { continue }
            let w = surface.window, video = surface.layer
            let poster = NSWorkspace.shared.desktopImageURL(for:screen)?.lastPathComponent ?? "-"
            print("display=\(screen.localizedName) frame=\(w.frame) matched=\(w.frame == screen.frame && w.screen?.vesperDisplayID == screen.vesperDisplayID) scale=\(video.contentsScale) ready=\(video.isReadyForDisplay) shared=\(video.player === player) visible=\(w.isVisible) uncovered=\(surface.uncovered) poster=\(poster)")
        }
        fflush(stdout)
    }
    private func checkCollection() {
        let all = Wallpaper.allCases
        let areas = desktops.compactMap(\.screen).map(DesktopCoverage.workArea)
        var failures = [String]()
        func check(_ result: Bool, _ title: String) {
            print(result ? "PASS" : "FAIL", title)
            if !result { failures.append(title) }
            fflush(stdout)
        }
        func pick(_ wallpaper: Wallpaper) {
            guard let item = self.choices[wallpaper] else { fatalError("Missing menu item") }
            item.menu!.performActionForItem(at: item.menu!.index(of: item))
        }
        let screens = NSScreen.screens
        let connected = Set(screens.map(\.vesperDisplayID))
        check(!screens.isEmpty && desktops.count == screens.count &&
              Set(desktops.compactMap { $0.window.screen?.vesperDisplayID }) == connected,
              "one window per connected display")
        check(desktops.allSatisfy {
            guard let screen = $0.screen else { return false }
            return $0.window.frame == screen.frame && $0.layer.frame == $0.view.bounds &&
                $0.layer.contentsScale == screen.backingScaleFactor &&
                $0.layer.videoGravity == .resizeAspectFill && $0.window.ignoresMouseEvents &&
                $0.window.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow))
        }, "per-display dimensions, scale and click-through")
        check(desktops.allSatisfy { $0.layer.player === player && $0.layer.isReadyForDisplay },
              "all AVPlayerLayers ready on one player")
        let before = desktops.map(ObjectIdentifier.init)
        arrange(screens)
        check(desktops.map(ObjectIdentifier.init) == before, "repeated layout reuses windows")
        if screens.count > 1, let anchor = primary.screen, let external = desktops.last {
            let ids = desktops.map { $0.window.windowNumber }
            testRects = [DesktopCoverage.workArea(anchor)]
            updatePlayback()
            check(!primary.uncovered && external.uncovered && player.rate > 0,
                  "a visible secondary desktop keeps playback moving")
            testRects = areas
            updatePlayback()
            check(state.covered && player.rate == 0, "all desktops covered pauses playback")
            testRects = []
            updatePlayback()
            check(!state.covered && player.rate > 0, "revealing displays resumes playback")
            togglePause()
            let current = player.currentItem
            arrange([anchor])
            check(desktops.count == 1 && !external.window.isVisible && external.layer.player == nil &&
                  !external.meteors.scheduled, "removing external displays releases surfaces")
            arrange(screens.filter { $0.vesperDisplayID != anchor.vesperDisplayID })
            check(desktops.count == screens.count-1 && primary.screen?.vesperDisplayID != anchor.vesperDisplayID,
                  "external-only layout moves the widget desktop")
            arrange([])
            check(desktops.isEmpty && !primary.window.isVisible && state.blocked.contains(.noDisplay),
                  "no display hides all desktops")
            arrange(screens)
            check(desktops.count == screens.count && desktops.allSatisfy { $0.window.isVisible && $0.layer.player === player }
                  && primary.window.windowNumber == ids.first && state.paused && player.rate == 0 &&
                  player.currentItem === current, "reconnecting preserves queue and manual pause")
            togglePause()
        }
        check(choices.count == all.count && choices.values.allSatisfy { $0.image?.isValid == true }, "all \(all.count) thumbnails")
        for (old, replacement) in [("Cove", Wallpaper.tesseract), ("Orchard", .blackHole)] {
            preferences.set(old, forKey: Wallpaper.preference)
            check(Wallpaper.restored(from: preferences) == replacement &&
                  preferences.string(forKey: Wallpaper.preference) == replacement.rawValue &&
                  replacement.poster != nil && choices[replacement]?.menu === (replacement.inSpace ? spaceMenu : menu) &&
                  choices[replacement]?.title == replacement.title, "\(old) migrates to \(replacement.title)")
        }
        preferences.set("Missing", forKey: Wallpaper.preference)
        check(Wallpaper.restored(from: preferences) == .vesper, "fallback")
        check(groups.count == DayCycle.allCases.count && menu.items.compactMap(\.submenu).map(\.title) == ["Monterey", "Mojave", "Sonoma", "Space", "Weather"],
              "three day cycles, Space and weather controls")
        check(all.count == 24 && choices.filter { $0.value.menu === menu }.count == 4 &&
              choices[.infinity]?.menu === menu && spaceMenu.items.count == 5 &&
              Wallpaper.space.allSatisfy { choices[$0]?.menu === spaceMenu }, "24 wallpapers including five Space scenes")
        check(starsItem.state == .on && starsEnabled, "shooting stars default on")
        for (time, lat, lon) in [(0.0,32.80,-90.94),(300.0,34.11,-0.81),(600.0,24.76,90.42),
                                 (900.0,23.43,-179.00),(1200.0,32.80,-90.94)] {
            let center = OrbitTrack.center(at: time)
            check(abs(center.latitude-lat) < 0.02 && abs(center.longitude-lon) < 0.02, "Orbit view at \(Int(time)) seconds")
        }
        check(DayCycle.restored(from: preferences, selected: .montereyNight) == .monterey &&
              DayCycle.restored(from: preferences, selected: .sonomaDark) == .sonoma &&
              DayCycle.restored(from: preferences, selected: .tesseract) == nil, "migration from 1.3")
        func selectCycle(_ cycle: DayCycle) {
            let item = self.autoItems[cycle]!
            item.menu!.performActionForItem(at: item.menu!.index(of: item))
        }
        let calendar = Calendar.current
        func at(_ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2091, month: 7, day: 12, hour: hour))!
        }
        for cycle in DayCycle.allCases {
            let scenes = cycle.scenes
            check(scenes.count == cycle.periods.count && Set(scenes) == Set(cycle.periods.map(\.scene)) &&
                  scenes.allSatisfy { choices[$0]?.menu === groups[cycle]?.submenu }, "\(cycle) nested scenes")
            for period in cycle.periods {
                let start = at(period.hour)
                let previous = start.addingTimeInterval(-1)
                check(cycle.scene(at: previous) != period.scene && cycle.scene(at: start) == period.scene &&
                      cycle.nextChange(after: previous) == start, "\(period.scene) clock boundary")
            }
            testDate = at(12)
            selectCycle(cycle)
            check(selected == cycle.scene(at: currentDate) && groups[cycle]?.state == .on &&
                  autoItems[cycle]?.state == .on && !choices.values.contains { $0.state == .on } &&
                  DayCycle.restored(from: preferences, selected: selected) == cycle &&
                  sceneTimer?.fireDate == cycle.nextChange(after: currentDate), "\(cycle) automatic mode and one timer")
            testDate = at(21)
            clockChanged()
            check(selected == cycle.scene(at: currentDate), "\(cycle) evening switch")
        }
        selectCycle(.mojave)
        testDate = at(8)
        clockChanged()
        check(selected == .mojaveSilver && groups[.mojave]?.state == .on && autoItems[.mojave]?.state == .on,
              "Mojave silver morning")
        screenEvent("com.apple.screenIsLocked")
        testDate = at(0)
        clockChanged()
        check(sceneTimer == nil && selected == .mojaveSilver && player.rate == 0, "Mojave remains paused while locked")
        screenEvent("com.apple.screenIsUnlocked")
        check(selected == .mojaveAurora && sceneTimer?.fireDate == at(4), "Mojave aurora begins at midnight")
        testDate = at(4).addingTimeInterval(-1)
        clockChanged()
        check(selected == .mojaveAurora, "aurora through 3:59 AM")
        testDate = at(4)
        clockChanged()
        check(selected == .mojaveMidnight && sceneTimer?.fireDate == at(6), "moonlight replaces aurora at 4 AM")
        pick(.mojaveMidnight)
        testDate = at(21)
        clockChanged()
        check(selected == .mojaveMidnight && sceneTimer == nil && DayCycle.restored(from: preferences, selected: selected) == nil,
              "fixed Mojave midnight ignores the clock")
        selectCycle(.monterey)
        power(Notification(name: NSWorkspace.screensDidSleepNotification))
        testDate = at(2)
        check(sceneTimer == nil && player.rate == 0, "cycle suspended during display sleep")
        power(Notification(name: NSWorkspace.screensDidWakeNotification))
        check(selected == .montereyMidnight && sceneTimer != nil, "wake into midnight")
        togglePause()
        testDate = at(6)
        clockChanged()
        check(sceneTimer == nil && player.rate == 0 && selected == .montereyMidnight, "pause holds the current phase")
        togglePause()
        check(selected == .montereySunrise, "resume catches up to sunrise")
        testRects = areas
        testDate = at(8)
        clockChanged()
        check(state.covered && selected == .montereyMist && player.rate == 0, "clock does not play while covered")
        testRects = []
        pick(.montereyMist)
        testDate = at(20)
        clockChanged()
        check(sceneTimer == nil && selected == .montereyMist && activeCycle == nil &&
              DayCycle.restored(from: preferences, selected: .montereyMist) == nil, "pin even if scene matches the clock")
        testDate = at(21)
        pick(.pulsar)
        check(desktops.allSatisfy { $0.meteors.active == .pulsar && $0.meteors.scheduled } && spaceItem.state == .on, "Pulsar schedules a shooting star")
        meteors.emit()
        check(meteors.animating, "native streak animation")
        toggleStars()
        check(!meteors.scheduled && !meteors.animating && starsItem.state == .off &&
              preferences.object(forKey:ShootingStars.key) as? Bool == false, "stars switch cancels and persists")
        toggleStars()
        check(meteors.scheduled && meteors.animating && starsItem.state == .on, "re-enabling stars previews one")
        pick(.montereyDay)
        check(!meteors.animating && !meteors.scheduled, "no stars on pinned daytime")
        let always:Set<Wallpaper> = [.montereyNight,.montereyMidnight,.mojaveAurora,.mojaveMidnight,
            .mojaveNight,.sonomaDark,.orbit,.blackHole,.pulsar,.wormhole,.nebula,.tesseract,.infinity]
        check(Set(all.filter{$0.showsMeteors(at:at(12))}) == always &&
              Set(all.filter{$0.showsMeteors(at:at(21))}) == always.union([.ember,.vesper]),
              "space and night scene eligibility")
        for scene in always.union([.ember,.vesper]) {
            let size = CGSize(width:1512,height:982)
            let valid=(0..<50).allSatisfy { _ in
                guard let path=MeteorFlight.make(scene,in:size,flipped:false) else {return false}
                return path.start.y>path.end.y && path.end.y>size.height*0.55 &&
                        path.start.y<size.height*0.97 && path.length>40 &&
                        path.start.x>0 && path.end.x<size.width
            }
            check(valid,"visible sky paths for "+scene.title)
        }
        testDate = nil
        togglePause()
        pick(.tesseract)
        check(state.paused && player.rate == 0 && coverageTimer == nil && !meteors.scheduled, "manual pause while switching")
        testRects = areas
        togglePause()
        pick(.blackHole)
        check(state.covered && player.rate == 0 && !meteors.scheduled, "covered while switching")
        screenEvent("com.apple.screenIsLocked")
        pick(.ember)
        check(desktops.allSatisfy { !$0.window.isVisible && !$0.meteors.scheduled } && player.rate == 0, "lock while switching")
        screenEvent("com.apple.screenIsUnlocked")
        testRects = []
        toggleWallpaper()
        pick(.vesper)
        check(window.isVisible && !state.hidden, "select from original wallpaper")
        func run(_ index: Int) {
            if index == all.count {
                self.preferences.removeObject(forKey: Wallpaper.preference)
                self.preferences.removeObject(forKey: DayCycle.preference)
                self.preferences.removeObject(forKey:ShootingStars.key)
                print("Collection failures", failures)
                fflush(stdout)
                NSApp.terminate(nil)
                return
            }
            let wallpaper = all[index]
            pick(wallpaper)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let items = self.player.items()
                let urls = items.compactMap { ($0.asset as? AVURLAsset)?.url.standardizedFileURL }
                let checked = self.choices.filter { $0.value.state == .on }
                check(checked.count == 1 && checked[wallpaper] != nil &&
                      Wallpaper.restored(from: self.preferences) == wallpaper &&
                      DayCycle.restored(from: self.preferences, selected: wallpaper) == nil &&
                      self.sceneTimer == nil, "\(wallpaper.title) checkmark and saved choice")
                check(!items.isEmpty && urls.count == items.count && urls.allSatisfy { $0 == wallpaper.movie?.standardizedFileURL },
                      "\(wallpaper.title) single movie in queue")
                check(!self.desktops.isEmpty && self.desktops.allSatisfy {
                    $0.layer.player === self.player && $0.layer.isReadyForDisplay &&
                    ($0.layer.player?.currentItem?.asset as? AVURLAsset)?.url.standardizedFileURL == wallpaper.movie?.standardizedFileURL
                } && self.player.currentTime().seconds > 0.05 && self.player.rate > 0,
                      "\(wallpaper.title) playback")
                check(self.meteors.scheduled == wallpaper.showsMeteors(at:self.currentDate) &&
                      (self.spaceItem.state == .on) == wallpaper.inSpace, "\(wallpaper.title) shooting stars and menu")
                let seconds = wallpaper.duration
                if [.pulsar,.wormhole,.nebula,.infinity,.blackHole,.tesseract].contains(wallpaper) {
                    let actual = self.player.currentItem?.duration.seconds ?? 0
                    check(abs(actual-seconds) < 0.001 && seconds == 90, "\(wallpaper.title) is exactly 90 seconds")
                }
                if wallpaper == .orbit {
                    let actual = self.player.currentItem?.duration.seconds ?? 0
                    check(abs(actual-seconds) < 0.001 && seconds == 1200, "Orbit is exactly 20 minutes")
                }
                self.player.seek(to: CMTime(seconds: seconds - 0.5, preferredTimescale: 600),
                                 toleranceBefore: .zero, toleranceAfter: .zero)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    check((self.looper?.loopCount ?? 0) > 0 && self.player.rate > 0 && self.player.currentTime().seconds < 2.0,
                          "\(wallpaper.title) loop boundary")
                    run(index + 1)
                }
            }
        }
        run(0)
    }
    private func runChecks() {
        guard let screen = window.screen else { NSApp.terminate(nil); return }
        let area = DesktopCoverage.workArea(screen)
        var failed: [String] = []
        func check(_ label: String, _ passed: Bool) {
            if !passed { failed.append(label) }
            print(passed ? "PASS" : "FAIL", label)
            fflush(stdout)
        }
        func simulate(_ rectangles: [CGRect]) {
            testRects = rectangles
            updatePlayback()
        }
        check("initial motion", layer.isReadyForDisplay && player.rate > 0 && window.isVisible)
        let left = CGRect(x:area.minX,y:area.minY,width:area.width/2 - 4,height:area.height)
        let right = CGRect(x:area.midX + 4,y:area.minY,width:area.width/2 - 4,height:area.height)
        simulate([left, left, area.offsetBy(dx: area.width,dy:0)])
        check("overlap and another display do not count twice", player.rate > 0)
        simulate([left,right])
        check("tiled coverage", state.covered && player.rate == 0 && window.isVisible)
        simulate([area])
        check("full coverage", state.covered && player.rate == 0 && window.isVisible)
        simulate([left])
        check("partial exposure", !state.covered && player.rate > 0)
        togglePause()
        simulate([area])
        simulate([])
        check("manual pause survives reveal", state.paused && player.rate == 0 && coverageTimer == nil)
        screenEvent("com.apple.screenIsLocked")
        check("lock hides", !window.isVisible && player.rate == 0)
        screenEvent("com.apple.screenIsUnlocked")
        check("manual pause survives unlock", window.isVisible && player.rate == 0)
        togglePause()
        toggleWallpaper()
        check("original wallpaper", !window.isVisible && player.rate == 0)
        toggleWallpaper()
        power(Notification(name: NSWorkspace.screensDidSleepNotification))
        check("display sleep", !window.isVisible && player.rate == 0)
        power(Notification(name: NSWorkspace.screensDidWakeNotification))
        check("wake", window.isVisible && window.ignoresMouseEvents)
        simulate([CGRect(x:area.minX,y:area.minY,width:area.width,height:area.height-10)])
        let pausedAt = player.currentTime().seconds
        sample("maximized")
        // A temporary, click-through test surface below the icons allows real
        // AppKit occlusion events without changing the user's active application.
        let cover = Background(contentRect: window.frame,styleMask:.borderless,backing:.buffered,defer:false)
        cover.isReleasedWhenClosed = false
        cover.isOpaque = true
        cover.hasShadow = false
        cover.animationBehavior = .none
        cover.ignoresMouseEvents = true
        cover.level = window.level
        cover.collectionBehavior = window.collectionBehavior
        cover.backgroundColor = .black
        let still = AVPlayer(url:selected.movie!)
        still.preventsDisplaySleepDuringVideoPlayback = false
        still.isMuted = true
        let poster = AVPlayerLayer(player:still)
        poster.videoGravity = .resizeAspectFill
        cover.contentView?.wantsLayer = true
        poster.frame = cover.contentView!.bounds
        cover.contentView?.layer?.addSublayer(poster)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.8) {
            check("no clock advancement while covered", abs(self.player.currentTime().seconds-pausedAt)<0.04 && self.player.rate == 0)
            // No activation event. The resize timer must pick this up by itself.
            self.testRects = [left]
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+3.0) {
            self.sample("resize-reveal")
            check("resize resumes from paused playhead", self.player.rate > 0 && self.player.currentTime().seconds>pausedAt && self.player.currentTime().seconds<pausedAt+3.1)
            cover.order(.above, relativeTo:self.window.windowNumber)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+3.8) {
            self.sample("opaque-cover")
            check("real occlusion pauses", self.state.covered && self.player.rate == 0 && self.coverageTimer == nil)
            cover.orderOut(nil)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+4.7) {
            self.sample("uncover")
            check("real uncover resumes", !self.state.covered && self.player.rate > 0)
            self.player.seek(to:CMTime(seconds:self.selected.duration-1.2,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+8.0) {
            self.sample("after-loop")
            check("loop", (self.looper?.loopCount ?? 0) >= 1 && self.player.rate > 0)
            print("Failures", failed)
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }

    private func screenEvent(_ name: String) { screen(Notification(name: .init(name))) }
}

@main
struct Entry {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Vesper()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
