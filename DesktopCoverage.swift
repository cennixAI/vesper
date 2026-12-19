import AppKit

/// AppKit reports the full window as visible even when only the menu bar,
/// the Dock, or small tiling gaps expose the wallpaper.
enum DesktopCoverage {
    static func workArea(_ screen: NSScreen) -> CGRect {
        let frame = screen.visibleFrame
        // Core Graphics uses the top left of the primary screen as its origin.
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    static func appRects() -> [CGRect] {
        guard let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return [] }
        // No titles, document contents, or pixels are used or saved.
        return info.compactMap { item in
            guard item[kCGWindowLayer as String] as? Int == 0,
                  (item[kCGWindowAlpha as String] as? Double ?? 1) >= 0.98,
                  let bounds = item[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  !rect.isEmpty else { return nil }
            return rect
        }
    }

    static func covered(_ area: CGRect, by rects: [CGRect]) -> Bool {
        guard !area.isEmpty else { return false }
        let inset = min(12, min(area.width, area.height) / 20)
        let usable = area.insetBy(dx: inset, dy: inset)
        let threshold = usable.width * usable.height * 0.015
        // Subtract the union of all windows, counting overlapping areas once.
        // Keeping the remaining rectangles disjoint also handles split views.
        var remaining = [usable]
        for rect in rects where rect.intersects(usable) {
            var next: [CGRect] = []
            for r in remaining {
                let overlap = r.intersection(rect)
                if overlap.isEmpty { next.append(r); continue }
                if overlap.minY > r.minY {
                    next.append(CGRect(x: r.minX, y: r.minY, width: r.width, height: overlap.minY-r.minY))
                }
                if overlap.maxY < r.maxY {
                    next.append(CGRect(x: r.minX, y: overlap.maxY, width: r.width, height: r.maxY-overlap.maxY))
                }
                if overlap.minX > r.minX {
                    next.append(CGRect(x: r.minX, y: overlap.minY, width: overlap.minX-r.minX, height: overlap.height))
                }
                if overlap.maxX < r.maxX {
                    next.append(CGRect(x: overlap.maxX, y: overlap.minY, width: r.maxX-overlap.maxX, height: overlap.height))
                }
            }
            remaining = next
            if remaining.isEmpty { return true }
        }
        return remaining.reduce(CGFloat.zero) { $0 + $1.width * $1.height } <= threshold
    }
}
