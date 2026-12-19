import AppKit
import AVFoundation

/// Every desktop owns a window and a presentation layer. The shared player
/// owns the queue, clock and video decoding, including across display changes.
@MainActor
final class DesktopSurface {
    let window = Background(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    let layer: AVPlayerLayer
    let view = NSView()
    let meteors = ShootingStars()
    private(set) var screen: NSScreen?
    var uncovered = false

    init(player: AVPlayer) {
        layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.backgroundColor = NSColor.black.cgColor
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        window.title = "Vesper"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isMovable = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        view.wantsLayer = true
        view.layer!.addSublayer(layer)
        meteors.attach(to: view.layer!, flipped: view.isFlipped)
        window.contentView = view
    }

    func place(on screen: NSScreen) {
        self.screen = screen
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
        if layer.frame != view.bounds { meteors.set(nil) }
        layer.frame = view.bounds
        layer.contentsScale = screen.backingScaleFactor
        CATransaction.commit()
    }

    func detach() {
        meteors.set(nil)
        uncovered = false
        window.orderOut(nil)
        layer.player = nil
        screen = nil
    }
}

extension NSScreen {
    var vesperDisplayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? kCGNullDirectDisplay
    }
}
