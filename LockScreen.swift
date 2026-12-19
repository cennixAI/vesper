import AppKit
import CryptoKit

// Only the regular desktop picture is set. The system owns the Lock Screen,
// credentials, screen saver and login window. Never capture the user's screen.
@MainActor
final class LockScreenSync {
    static let key = "SyncLockScreen"
    private let defaults: UserDefaults
    private let directory: URL
    private let apply: (URL, NSScreen) throws -> Void
    private var last: (Wallpaper, Set<CGDirectDisplayID>)?
    private(set) var failed = false
    var enabled: Bool {
        get { defaults.bool(forKey: Self.key) }
        set {
            defaults.set(newValue, forKey: Self.key)
            invalidate()
            failed = false
        }
    }

    init(defaults: UserDefaults, directory: URL? = nil, apply: ((URL, NSScreen) throws -> Void)? = nil) {
        self.defaults = defaults
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory,
            in: .userDomainMask)[0].appendingPathComponent("Vesper/Lock Screens", isDirectory: true)
        self.apply = apply ?? { url, screen in
            let workspace = NSWorkspace.shared
            guard workspace.desktopImageURL(for: screen)?.standardizedFileURL != url.standardizedFileURL else { return }
            try workspace.setDesktopImageURL(url, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true
            ])
        }
    }

    func invalidate() { last = nil }

    func sync(_ scene: Wallpaper, on screen: NSScreen) {
        sync(scene, on: [screen])
    }

    func sync(_ scene: Wallpaper, on screens: [NSScreen]) {
        guard enabled, !screens.isEmpty else { return }
        let ids = Set(screens.map(\.vesperDisplayID))
        if let last, last.0 == scene, last.1 == ids { return }
        last = (scene, ids)
        do {
            guard let source = scene.poster else { throw CocoaError(.fileNoSuchFile) }
            let data = try Data(contentsOf: source, options: .mappedIfSafe)
            let revision = SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
            let url = directory.appendingPathComponent("\(scene.rawValue)-\(revision).jpg")
            // Keep the clean picture available independently of app updates.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !FileManager.default.contentsEqual(atPath: source.path, andPath: url.path) {
                try data.write(to: url, options: .atomic)
            }
            failed = false
            // Prepare one file per scene. A disconnected or unavailable
            // display must not prevent the other screens from updating.
            for screen in screens {
                do { try apply(url, screen) }
                catch {
                    failed = true
                    NSLog("Vesper could not sync %@: %@", screen.localizedName, error.localizedDescription)
                }
            }
        } catch {
            failed = true
            NSLog("Vesper could not update the native picture: %@", error.localizedDescription)
        }
    }
}
