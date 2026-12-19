import AppKit

extension Wallpaper {
    // Fixed night scenes retain their sky when pinned. The two untimed
    // originals follow local night, using the existing coverage check.
    func showsMeteors(at date: Date, calendar: Calendar = .current) -> Bool {
        switch self {
        case .montereyNight, .montereyMidnight, .mojaveNight, .mojaveMidnight,
             .mojaveAurora, .sonomaDark, .orbit, .blackHole, .tesseract,
             .pulsar, .wormhole, .nebula, .infinity: return true
        case .ember, .vesper: return !(7..<19).contains(calendar.component(.hour,from:date))
        default: return false
        }
    }

    // Safe sky regions in normalized movie coordinates (top left origin).
    // Shorter tracks avoid the ridges, Earth's limb and the central objects.
    var sky: [CGRect] {
        switch self {
        case .montereyNight: return [CGRect(x:0.132,y:0.048,width:0.156,height:0.070)]
        case .montereyMidnight: return [CGRect(x:0.06,y:0.06,width:0.85,height:0.197)]
        case .mojaveNight, .mojaveMidnight, .mojaveAurora:
            return [CGRect(x:0.055,y:0.065,width:0.89,height:0.19)]
        case .orbit: return [CGRect(x:0.04,y:0.06,width:0.52,height:0.206),
                             CGRect(x:0.55,y:0.055,width:0.39,height:0.133)]
        case .blackHole: return [CGRect(x:0.55,y:0.061,width:0.37,height:0.215),
                                  CGRect(x:0.035,y:0.076,width:0.245,height:0.193)]
        case .pulsar: return [CGRect(x:0.055,y:0.06,width:0.259,height:0.189),
                               CGRect(x:0.706,y:0.063,width:0.247,height:0.215)]
        case .tesseract, .infinity, .wormhole:
            return [CGRect(x:0.032,y:0.068,width:0.235,height:0.249),
                    CGRect(x:0.73,y:0.059,width:0.242,height:0.243)]
        case .nebula: return [CGRect(x:0.045,y:0.069,width:0.885,height:0.33)]
        default: return [CGRect(x:0.05,y:0.057,width:0.90,height:0.13)]
        }
    }
}

struct MeteorFlight {
    let start: CGPoint
    let end: CGPoint
    let duration: TimeInterval
    let brightness: Float
    let length: CGFloat
    static func make(_ scene:Wallpaper, in size:CGSize, flipped:Bool) -> MeteorFlight? {
        let aspect:CGFloat = scene == .sonomaDark || scene == .montereyMidnight || scene.cycle == .mojave ? 16/9 : 3024/1964
        let h=max(size.height,size.width/aspect), w=h*aspect
        guard w>0 && h>0 else {return nil}
        let visible=CGRect(x:0.5-size.width/(2*w),y:0.5-size.height/(2*h),
                           width:size.width/w,height:size.height/h)
        let safe=visible.insetBy(dx:0.012*visible.width,dy:0.041*visible.height)
        let lanes=scene.sky.map{$0.intersection(safe)}.filter{!$0.isNull && $0.width>0.09 && $0.height>0.038}
        guard let lane=lanes.randomElement() else {return nil}
        let dx=min(lane.width*CGFloat.random(in:0.74...0.965),CGFloat.random(in:0.173...0.304))
        let dy=min(lane.height*CGFloat.random(in:0.56...0.91),dx*CGFloat.random(in:0.49...0.93))
        let x=lane.minX+CGFloat.random(in:0...max(0,lane.width-dx))
        let y=lane.minY+CGFloat.random(in:0...max(0,lane.height-dy))
        let left=Bool.random()
        func point(_ a:CGFloat,_ b:CGFloat) -> CGPoint {
            let top=(b-0.5)*h
            return CGPoint(x:(a-0.5)*w+size.width/2, y:size.height/2+(flipped ? top : -top))
        }
        let distance=hypot(dx*w,dy*h)
        return MeteorFlight(start:point(left ? x+dx : x,y), end:point(left ? x : x+dx,y+dy),
                duration:Double.random(in:0.92...1.48),brightness:Float.random(in:0.81...1),
                length:min(h*0.159,distance*0.41))
    }
    // One shared, premultiplied 384 x 48 sprite. Core Animation only moves
    // it for the duration of a streak. The idle layer is transparent.
    static let sprite:CGImage = {
        let w=384,h=48
        var rgba=[UInt8](repeating:0,count:w*h*4)
        for j in 0..<h {
            for i in 0..<w {
                let x=Double(i)-359.5,y=Double(j)-23.5
                let d=x*x+y*y
                let f=pow(max(0,min(1,1+x/360)),2.45)
                let tail=x<0 ? f*(0.89*exp(-y*y/(0.6+2.2*f))+0.27*exp(-y*y/33)) : 0
                let haze=0.40*exp(-d/92)+0.16*exp(-d/270)
                let hot=exp(-d/9)*1.35+0.32*exp(-x*x/1.6-y*y/79)
                let a=min(1,hot+tail+haze)
                let offset=(j*w+i)*4
                rgba[offset]   = UInt8(255*min(a,hot+0.64*tail+0.45*haze))
                rgba[offset+1] = UInt8(255*min(a,hot+0.78*tail+0.56*haze))
                rgba[offset+2] = UInt8(255*a)
                rgba[offset+3] = UInt8(255*a)
            }
        }
        let provider=CGDataProvider(data:Data(rgba) as CFData)!
        return CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                       space:CGColorSpace(name:CGColorSpace.sRGB)!,
                       bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
    }()
    func install(on layer:CALayer, at time:CFTimeInterval=0) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents=Self.sprite
        layer.bounds=CGRect(x:0,y:0,width:length,height:length/8)
        layer.anchorPoint=CGPoint(x:0.9375,y:0.5)
        layer.position=start
        layer.opacity=0
        let angle=atan2(end.y-start.y,end.x-start.x)
        layer.setAffineTransform(CGAffineTransform(rotationAngle:angle))
        let move=CABasicAnimation(keyPath:"position")
        move.fromValue=start
        move.toValue=end
        move.duration=duration
        let fade=CAKeyframeAnimation(keyPath:"opacity")
        fade.values=[Float(0),brightness*0.69,brightness,brightness*0.81,Float(0)]
        fade.keyTimes=[0,0.18,0.42,0.68,1]
        fade.duration=duration
        let stretch=CAKeyframeAnimation(keyPath:"transform.scale.x")
        stretch.values=[0.06,0.92,1.0,0.14]
        stretch.keyTimes=[0,0.37,0.60,1]
        stretch.duration=duration
        let flight=CAAnimationGroup()
        flight.animations=[move,fade,stretch]
        flight.beginTime=time
        flight.duration=duration
        if time>0 {flight.isRemovedOnCompletion=false}
        layer.add(flight,forKey:"streak")
        CATransaction.commit()
    }
}

@MainActor
final class ShootingStars: NSObject {
    static let key="ShootingStars"
    private let streak=CALayer()
    private weak var root:CALayer?
    private var flipped=false
    private var timer:Timer?
    private(set) var active:Wallpaper?
    var scheduled:Bool { timer?.isValid == true }
    var animating:Bool { streak.animation(forKey:"streak") != nil }
    func attach(to layer:CALayer, flipped:Bool) {
        self.flipped=flipped
        root=layer
        streak.opacity=0
        streak.zPosition=0.5 // player below, weather and widgets above
        layer.addSublayer(streak)
    }
    func set(_ scene:Wallpaper?) {
        guard active != scene else {return}
        timer?.invalidate()
        timer=nil
        streak.removeAllAnimations()
        active=scene
        if scene != nil {schedule(after:.random(in:4...8))}
    }
    private func schedule(after delay:Double) {
        timer?.invalidate()
        let next=Timer(timeInterval:delay,target:self,selector:#selector(emit),userInfo:nil,repeats:false)
        next.tolerance=0.25
        RunLoop.main.add(next,forMode:.common)
        timer=next
    }
    @objc func emit() {
        guard let scene=active,let root else {return}
        if let flight=MeteorFlight.make(scene,in:root.bounds.size,flipped:flipped) {
            flight.install(on:streak)
        }
        schedule(after:.random(in:21...52))
    }
}
