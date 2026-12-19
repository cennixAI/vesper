import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// Build the menu thumbnails and a side-by-side preview from actual video frames.
@main
struct Preview {
    static func canvas(_ width: Int, _ height: Int) -> CGContext {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        return ctx
    }

    static func draw(_ image: CGImage, in rect: CGRect, on ctx: CGContext, radius: CGFloat = 0) {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let width = scale * CGFloat(image.width), height = scale * CGFloat(image.height)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(image, in: CGRect(x: rect.midX - width/2, y: rect.midY - height/2, width: width, height: height))
        ctx.restoreGState()
    }

    static func save(_ ctx: CGContext, to url: URL) {
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
    }

    static func main() async throws {
        let args = CommandLine.arguments
        let resources = URL(fileURLWithPath: args[1], isDirectory: true)
        let sections = [DayCycle.monterey.scenes, DayCycle.mojave.scenes,
                        Wallpaper.allCases.filter { $0.cycle == .sonoma || ($0.cycle == nil && !$0.inSpace) },
                        Wallpaper.space]
        let width = 4892, height = 52 + 610 * sections.count
        let sheet = canvas(width, height)
        sheet.setFillColor(red: 0.067, green: 0.068, blue: 0.078, alpha: 1)
        sheet.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let style = [kCTFontAttributeName: CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 36, nil),
                     kCTForegroundColorAttributeName: CGColor(gray: 0.97, alpha: 1)] as CFDictionary
        var previews: [DayCycle: CGContext] = [:]
        for cycle in DayCycle.allCases where cycle.scenes.count >= 6 {
            let size = cycle == .mojave ? CGSize(width: 3104,height: 1352) : CGSize(width: 2480,height: 1272)
            let cards = canvas(Int(size.width), Int(size.height))
            cards.setFillColor(red: 0.06, green: 0.06, blue: 0.085, alpha: 1)
            cards.fill(CGRect(origin:.zero, size:size))
            previews[cycle] = cards
        }
        let timing = [kCTFontAttributeName: CTFontCreateWithName("HelveticaNeue" as CFString, 29, nil),
                      kCTForegroundColorAttributeName: CGColor(gray: 0.75, alpha: 1)] as CFDictionary
        for choice in Wallpaper.allCases {
            let url = resources.appendingPathComponent(choice.rawValue + ".mov")
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.requestedTimeToleranceAfter = .zero
            generator.requestedTimeToleranceBefore = .zero
            let frame = try await generator.image(at: .zero).image
            // A clean Display P3 poster for the native desktop and layout editor.
            // Build once, without decoding any additional movie during playback.
            do {
                let full = canvas(frame.width, frame.height)
                full.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
                let path = resources.appendingPathComponent(choice.rawValue + "-lock.jpg")
                let dest = CGImageDestinationCreateWithURL(path as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
                let quality = [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary
                CGImageDestinationAddImage(dest, full.makeImage()!, quality)
                precondition(CGImageDestinationFinalize(dest))
            }
            let thumb = canvas(208, 136)
            draw(frame, in: CGRect(x: 0, y: 0, width: 208, height: 136), on: thumb)
            save(thumb, to: resources.appendingPathComponent(choice.rawValue + "-thumb.png"))
            let row = sections.firstIndex { $0.contains(choice) }!
            let col = sections[row].firstIndex(of:choice)!
            let step = (width-68) / sections[row].count
            let rect = CGRect(x: 52 + step * col, y: height - 552 - 610 * row, width: step-36, height: 500)
            draw(frame, in: rect, on: sheet, radius: 22)
            let title = CFAttributedStringCreate(nil, choice.title as CFString, style)!
            sheet.textPosition = CGPoint(x: rect.minX + 3, y: rect.minY - 49)
            CTLineDraw(CTLineCreateWithAttributedString(title), sheet)
            if let group = choice.cycle, let cycle = previews[group], let n = group.scenes.firstIndex(of: choice) {
                let card: CGRect
                if group == .mojave {
                    card = n < 4 ? CGRect(x:52+759*n,y:830,width:723,height:470)
                                 : CGRect(x:52+1012*(n-4),y:110,width:976,height:610)
                } else {
                    card = CGRect(x:52+804*(n%3),y:720-610*(n/3),width:768,height:500)
                }
                draw(frame, in: card, on: cycle, radius: 22)
                let label = CFAttributedStringCreate(nil, choice.sceneTitle as CFString, style)!
                cycle.textPosition = CGPoint(x: card.minX+3, y: card.minY-49)
                CTLineDraw(CTLineCreateWithAttributedString(label), cycle)
                let time = group.startLabel(for: choice)
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, time as CFString, timing)!)
                cycle.textPosition = CGPoint(x: card.maxX - 3 - CTLineGetTypographicBounds(line,nil,nil,nil), y: card.minY-49)
                CTLineDraw(line, cycle)
            }
        }
        let output = URL(fileURLWithPath: args[2])
        save(sheet, to: output)
        for (group, cards) in previews {
            save(cards, to: output.deletingLastPathComponent().appendingPathComponent(group.rawValue + ".png"))
        }
    }
}
