import CoreGraphics
import ImageIO
import Foundation
let args = CommandLine.arguments
let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL,nil)!
let im = CGImageSourceCreateImageAtIndex(src,0,nil)!
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = base * scale
        let cg = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
        cg.interpolationQuality = .high
        let rect = CGRect(x:100,y:100,width:824,height:824)
        let path = CGPath(roundedRect:rect,cornerWidth:184,cornerHeight:184,transform:nil)
        cg.saveGState()
        cg.setShadow(offset:CGSize(width:0,height:-0.014*Double(size)),blur:0.019*Double(size),color:CGColor(gray:0,alpha:0.38))
        cg.addPath(path)
        cg.fillPath()
        cg.restoreGState()
        cg.addPath(path)
        cg.clip()
        cg.draw(im, in:rect)
        cg.setLineWidth(9)
        cg.setStrokeColor(CGColor(gray:1,alpha:0.15))
        cg.addPath(path)
        cg.strokePath()
        let suffix=scale==1 ? "" : "@2x"
        let url=URL(fileURLWithPath:args[2]).appendingPathComponent("icon_\(base)x\(base)\(suffix).png")
        let out=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(out,cg.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(out))
    }
}
