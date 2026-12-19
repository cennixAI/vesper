import Foundation
import AVFoundation
import VideoToolbox
import Metal
import CoreVideo
import CoreMedia
import CoreGraphics
import ImageIO
import Darwin
func fail(_ s:String)->Never {
    FileHandle.standardError.write(Data((s+"\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
let originals = ["BlackHole", "Tesseract", "Ember", "MontereyMist", "MontereyNight",
             "MontereySunrise", "MontereyDay", "MontereySunset", "MontereyMidnight"]
let cosmosNames = ["Pulsar","Wormhole","Nebula","Infinity"]
let names = originals + ["MojaveSunrise","MojaveSilver","MojaveDay","MojaveSunset","MojaveNight","MojaveMidnight","MojaveAurora","Orbit"] + cosmosNames
let auroral = args.count > 2 && ["MojaveAurora","MontereyMidnight"].contains(args[2])
guard (4...5).contains(args.count), let variant = names.firstIndex(of:args[2]), (["proof","master"].contains(args[3]) || ((auroral || args[2].hasPrefix("Mojave") || (["Orbit","BlackHole","Tesseract"] + cosmosNames).contains(args[2])) && ["study","preview","sample"].contains(args[3]))) else { fail("Usage: render-scenes output-directory <scene name> proof|master [source directory] (Mojave, MontereyMidnight, Cosmos, Orbit, BlackHole and Tesseract also support study, preview and sample)") }
let orbit = args[2]=="Orbit"
let tesseract = args[2]=="Tesseract", hole = args[2]=="BlackHole"
let dimensions = tesseract || hole
let cosmic = cosmosNames.contains(args[2])
let dunes = !cosmic && !orbit && variant >= originals.count
let study = args[3]=="study", preview = args[3]=="preview", sample = args[3]=="sample"
let dir = URL(fileURLWithPath:args[1],isDirectory:true)
let proof = args[3] == "proof"
let outURL = dir.appendingPathComponent(names[variant] + (args[3]=="master" ? ".mov" : "-"+args[3]+".mov"))
if FileManager.default.fileExists(atPath:outURL.path) { fail("Destination already exists") }
let dev = MTLCreateSystemDefaultDevice()
guard let gpu=dev, let queue=gpu.makeCommandQueue() else { fail("Metal unavailable") }
let shaders = URL(fileURLWithPath:args[0]).deletingLastPathComponent()
let sourceName = cosmic ? "Cosmos" : dimensions ? "Dimensions" : orbit ? "Orbit" : "Scenes"
var shader = try String(contentsOf:shaders.appendingPathComponent(sourceName + ".metal"),encoding:.utf8)
if cosmic {
    let sceneSource = try String(contentsOf:shaders.appendingPathComponent(args[2]+".metal"),encoding:.utf8)
    shader = shader.replacingOccurrences(of: "// SCENE",with:sceneSource)
}
if tesseract { shader = "#define TESSERACT 1\n" + shader }
if dunes { shader += "\n" + (try String(contentsOf:shaders.appendingPathComponent("Dunes.metal"),encoding:.utf8)) }
if auroral {
    let polar = try String(contentsOf:shaders.appendingPathComponent("Aurora.metal"),encoding:.utf8)
    shader = "#define POLAR_SKY 1\n" + shader.replacingOccurrences(of:"// AURORA SKY",with:polar)
}
let lib=try gpu.makeLibrary(source:shader,options:nil)
let pipe=try gpu.makeComputePipelineState(function:lib.makeFunction(name:cosmic ? "renderCosmos" : dimensions ? "renderDimension" : orbit ? "renderOrbit" : dunes ? "duneLandscape" : "landscape")!)

// The two exposures share a camera position. Detect the skyline once, so moving
// atmosphere and starlight cannot spill onto the sand or distant mountains.
func duneTextures(_ folder: URL) -> [MTLTexture] {
    var layers = [MTLTexture]()
    let w=6016, h=3384
    for source in ["Day","Night"] {
        let url=folder.appendingPathComponent("Mojave-"+source+".jpg")
        guard let file=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(file,0,nil), image.width==w, image.height==h,
              let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                space:CGColorSpace(name:CGColorSpace.displayP3)!,
                                bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
              let texture=gpu.makeTexture(descriptor:.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)) else {fail("Missing 6016x3384 dune source \(source)")}
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let pixels=ctx.data!.assumingMemoryBound(to:UInt8.self)
        texture.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:pixels,bytesPerRow:w*4)
        layers.append(texture)
        if source=="Day" {
            let guide:[Float]=[0.441,0.432,0.455,0.474,0.453,0.421,0.385,0.350,0.309,0.300,0.313,0.318,0.323,0.368,0.405,0.440,0.474,0.472,0.456,0.444,0.418]
            var ridge=[Float](repeating:0,count:w)
            for x in 0..<w {
                let f=Float(x)*20/Float(w), i=Int(f)
                let center=Int((guide[i]+(guide[i+1]-guide[i])*(f-Float(i)))*Float(h))
                var score=Int.min, edge=center
                for y in (center-107)...(center+107) {
                    let a=((y-3)*w+x)*4, b=((y+3)*w+x)*4
                    let contrast=4*(Int(pixels[a+2])-Int(pixels[b+2]))+(Int(pixels[a+1])-Int(pixels[b+1]))
                    let strength=contrast-abs(y-center)/2
                    if strength>score { score=strength; edge=y }
                }
                // Locate the center of the transition with fractional precision.
                // The old six-row maximum snapped to either end of its plateau.
                var total:Float = 0, centroid:Float = 0
                for y in (edge-6)...(edge+6) {
                    let a=((y-1)*w+x)*4, b=((y+1)*w+x)*4
                    let delta = 4*(Int(pixels[a+2])-Int(pixels[b+2])) + Int(pixels[a+1])-Int(pixels[b+1])
                    let weight = Float(max(0,delta-12))
                    total += weight
                    centroid += weight*(Float(y)+0.5)
                }
                ridge[x] = total>0 ? centroid/total : Float(edge)+0.5
            }
            // The dune is continuous, the distant rocky ridges have sharper
            // corners. Suppress noisy source pixels without flattening the peaks.
            var median=ridge
            for x in 4..<(w-4) { median[x]=ridge[(x-4)...(x+4)].sorted()[4] }
            var filtered = [Float](repeating:0,count:w)
            for x in 0..<w {
                let u = Float(x)/Float(w)
                let radius = (0.151...0.818).contains(u) ? 24 : 5
                var sum:Float=0, total:Float=0
                for i in max(0,x-radius)...min(w-1,x+radius) {
                    let dx = Float(i-x)/Float(radius)
                    let weight = exp(-4.5*dx*dx)
                    sum += median[i]*weight
                    total += weight
                }
                filtered[x] = sum/total/Float(h)
            }
            let mask=gpu.makeTexture(descriptor:.texture2DDescriptor(pixelFormat:.r32Float,width:w,height:1,mipmapped:false))!
            filtered.withUnsafeBytes { mask.replace(region:MTLRegionMake2D(0,0,w,1),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:w*4) }
            layers.append(mask)
        }
    }
    return layers
}
// NASA equirectangular maps. Atlas mipmaps reduce shimmer in foreshortened
// coastlines and city clusters at the limb. Only the offline renderer uses Metal.
func earthTextures(_ folder:URL) -> [MTLTexture] {
    let sources = ["Terrain.jpg","Clouds.tif"]
    var maps: [MTLTexture] = sources.map { name in
        autoreleasepool {
            let url = folder.appendingPathComponent(name)
            guard let input = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let image = CGImageSourceCreateImageAtIndex(input,0,nil),
                  image.width == 2*image.height else { fail("Missing equirectangular source "+name) }
            let width = min(image.width,16384), height = width/2
            guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                else { fail("Could not allocate a map buffer") }
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:width,height:height,mipmapped:true)
            desc.storageMode = .shared
            desc.usage = .shaderRead
            guard let texture = gpu.makeTexture(descriptor:desc) else { fail("Texture allocation failed") }
            texture.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:width*4)
            let cmd = queue.makeCommandBuffer()!
            let blit = cmd.makeBlitCommandEncoder()!
            blit.generateMipmaps(for:texture)
            blit.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
            guard cmd.status == .completed else { fail("Could not generate mipmaps") }
            print("Mapped",name,width,height)
            fflush(stdout)
            return texture
        }
    }
    // The pitched camera sees 6.9°–58.1° N. Use all four northern 500 m
    // tiles at half scale, which gives 43,200 samples around the equator.
    // Copy neighboring edge pixels into 32-pixel gutters before filtering
    // so longitude boundaries and the antimeridian remain continuous.
    let side = 10800, pad = 32
    let pitch = side+2*pad
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:pitch,height:side,mipmapped:true)
    desc.textureType = .type2DArray
    desc.arrayLength = 4
    desc.usage = .shaderRead
    desc.storageMode = .shared
    guard let lights = gpu.makeTexture(descriptor:desc) else { fail("Night atlas") }
    for (i,key) in ["A","B","C","D"].enumerated() {
        autoreleasepool {
            let name = "City-"+key+".jpg"
            let file = folder.appendingPathComponent(name)
            let opts = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:side] as CFDictionary
            guard let src = CGImageSourceCreateWithURL(file as CFURL,nil),
                  let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,opts),
                  thumb.width == side, thumb.height == side,
                  let ctx = CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:side,
                        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
                  else { fail("Failed to read "+name) }
            ctx.draw(thumb,in:CGRect(x:0,y:0,width:side,height:side))
            func copy(_ source:Int,_ at:Int,_ width:Int,_ slice:Int) {
                lights.replace(region:MTLRegionMake2D(at,0,width,side),mipmapLevel:0,slice:slice,
                            withBytes:ctx.data!.advanced(by:source),bytesPerRow:side,bytesPerImage:side*side)
            }
            copy(0,pad,side,i)
            copy(0,side+pad,pad,(i+3)%4)
            copy(side-pad,0,pad,(i+1)%4)
        }
    }
    let cmd = queue.makeCommandBuffer()!
    let blit = cmd.makeBlitCommandEncoder()!
    blit.generateMipmaps(for:lights)
    blit.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    guard cmd.status == .completed else { fail("Night light mipmaps") }
    maps.insert(lights,at:1)
    return maps
}
// Bit 0..3 of each index encodes the sign of X,Y,Z,W. Flip one bit to
// traverse an edge. Project only after all rotations in 4-space are done.
func tesseractVertices(_ phase:Float) -> [SIMD4<Float>] {
    let a = 2 * Float.pi * phase
    func turn(_ p: inout SIMD4<Float>, _ axis: Int, _ angle: Float) {
        let v = p[axis], w = p.w
        p[axis] = cos(angle)*v - sin(angle)*w
        p.w = sin(angle)*v + cos(angle)*w
    }
    var points = [SIMD4<Float>]()
    var projected = [SIMD4<Float>]()
    for i in 0..<16 {
        var p = SIMD4<Float>(i&1==0 ? -1:1, i&2==0 ? -1:1, i&4==0 ? -1:1, i&8==0 ? -1:1)
        turn(&p, 0, a)
        turn(&p, 1, 0.41*sin(a))
        turn(&p, 2, 0.26*sin(2*a))
        for axis in 0..<4 where i & (1<<axis) != 0 {
            let edge = p-points[i ^ (1<<axis)]
            precondition(abs((edge*edge).sum()-4) < 0.0001)
        }
        points.append(p)
        // Fixed view of the projected solid. No rotation of the 3D camera.
        let x = p.x*cos(0.52) + p.z*sin(0.52)
        let z = p.z*cos(0.52) - p.x*sin(0.52)
        let y = p.y*cos(0.355) + z*sin(0.355)
        let depth = z*cos(0.355) - p.y*sin(0.355)
        let scale = 1.8 / (2.8 - p.w - 0.085*depth)
        let light = 0.5 + 0.19*p.w + 0.145*depth
        let hue = 0.5 + 0.26*x + 0.1*y - 0.19*p.w + 0.06*sin(a)
        projected.append(SIMD4(x*scale, y*scale, light, hue))
    }
    // Smooth support bounds keep the silhouette centered as the leading
    // vertex changes. A hard min/max introduces a kick at each crossing.
    func support(_ axis:Int, _ sign:Float) -> Float {
        let values = projected.map { sign*$0[axis] }
        let peak = values.max()!
        return peak + log(values.reduce(Float(0)) { $0 + exp(38*($1-peak)) })/38
    }
    let left = support(0,-1), right = support(0,1)
    let top = support(1,-1), bottom = support(1,1)
    let scale = 0.62 / (0.75*(top+bottom) + 0.25*(left+right))
    return projected.map { SIMD4(($0.x-(right-left)/2)*scale, ($0.y-(bottom-top)/2)*scale, $0.z, $0.w) }
}

func diskTexture(_ folder:URL) -> MTLTexture {
    let url = folder.appendingPathComponent("BlackHole.jpg")
    let w = 2880, h = 1620
    guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
          let img = CGImageSourceCreateImageAtIndex(src,0,nil), img.width == w, img.height == h,
          let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                              space:CGColorSpace(name:CGColorSpace.displayP3)!,
                              bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
          let tex = gpu.makeTexture(descriptor:.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false))
          else { fail("Expected the 2880 × 1620 BlackHole.jpg reference") }
    ctx.draw(img,in:CGRect(x:0,y:0,width:w,height:h))
    tex.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:w*4)
    return tex
}

let folder = args.count == 5 ? URL(fileURLWithPath:args[4]) : dir
let inputs = hole ? [diskTexture(folder)] : orbit ? earthTextures(folder) : dunes ? duneTextures(folder) : []
var cache: CVMetalTextureCache?
guard CVMetalTextureCacheCreate(nil,nil,gpu,nil,&cache) == kCVReturnSuccess else {fail("Cache")}
func plane(_ buffer: CVPixelBuffer,_ index:Int)->CVMetalTexture {
    var cv:CVMetalTexture?
    let status = CVMetalTextureCacheCreateTextureFromImage(nil,cache!,buffer,nil,index==0 ? .r16Unorm : .rg16Unorm,CVPixelBufferGetWidthOfPlane(buffer,index),CVPixelBufferGetHeightOfPlane(buffer,index),index,&cv)
    if status != 0 || cv == nil { fail("CVMetalTexture creation \(status) plane \(index)") }
    return cv!
}
let pixel=kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
let bufOpts:[String:Any]=[kCVPixelBufferPixelFormatTypeKey as String: pixel,kCVPixelBufferIOSurfacePropertiesKey as String: [String:Any](),kCVPixelBufferMetalCompatibilityKey as String:true]
let writer=try AVAssetWriter(outputURL:outURL,fileType:.mov)
let w = proof || preview ? 1512 : (dunes || auroral) ? 3840 : 3024
let h = proof || preview ? 982 : (dunes || auroral) ? 2160 : 1964
let color:[String:Any]=[AVVideoColorPrimariesKey:AVVideoColorPrimaries_P3_D65,AVVideoTransferFunctionKey:kCVImageBufferTransferFunction_sRGB,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
let compression:[String:Any]=[AVVideoAverageBitRateKey: study ? 100_000_000 : orbit ? 9_000_000 : auroral && !preview && !proof ? 56_000_000 : dunes && !preview && !proof ? 42_000_000 : cosmic && !preview && !proof ? 34_000_000 : 12_000_000,AVVideoExpectedSourceFrameRateKey:30,AVVideoMaxKeyFrameIntervalKey:120,AVVideoAllowFrameReorderingKey:true,AVVideoProfileLevelKey:kVTProfileLevel_HEVC_Main10_AutoLevel]
let settings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:w,AVVideoHeightKey:h,AVVideoColorPropertiesKey:color,AVVideoCompressionPropertiesKey:compression]
guard writer.canApply(outputSettings:settings,forMediaType:.video) else { fail("Unable to use requested settings") }
let input=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
input.expectsMediaDataInRealTime=false
var opts=bufOpts
opts[kCVPixelBufferWidthKey as String]=w
opts[kCVPixelBufferHeightKey as String]=h
let pool=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:opts)
writer.add(input)
guard writer.startWriting() else {fail("Could not start video writer")}
writer.startSession(atSourceTime:.zero)
guard let buffers=pool.pixelBufferPool else { fail("Output pool unavailable") }
// Infinity uses depth-tested geometry. Resolve the 3D pass before conversion
// to the movie's 10-bit luma and chroma planes, only in the offline renderer.
final class RibbonPass {
    let target, behind: MTLTexture
    let backPipeline: MTLRenderPipelineState
    let pipeline: MTLRenderPipelineState
    let depth: MTLDepthStencilState
    let pass=MTLRenderPassDescriptor()
    init(device: MTLDevice, library: MTLLibrary, width: Int, height: Int) throws {
        let samples=device.supportsTextureSampleCount(4) ? 4 : 1
        let spec=MTLRenderPipelineDescriptor()
        spec.vertexFunction=library.makeFunction(name:"ribbonVertex")
        spec.fragmentFunction=library.makeFunction(name:"ribbonFragment")
        spec.rasterSampleCount=samples
        spec.colorAttachments[0].pixelFormat = .rgba16Float
        spec.depthAttachmentPixelFormat = .depth32Float
        pipeline=try device.makeRenderPipelineState(descriptor:spec)
        spec.fragmentFunction=library.makeFunction(name:"ribbonBackground")
        backPipeline=try device.makeRenderPipelineState(descriptor:spec)
        let state=MTLDepthStencilDescriptor()
        state.depthCompareFunction = .less
        state.isDepthWriteEnabled=true
        depth=device.makeDepthStencilState(descriptor:state)!
        func texture(_ fmt:MTLPixelFormat, _ count:Int, _ transient:Bool) -> MTLTexture {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:fmt,width:width,height:height,mipmapped:false)
            desc.usage=transient ? [.renderTarget] : [.renderTarget,.shaderRead]
            desc.storageMode=transient ? .memoryless : .private
            desc.sampleCount=count
            if count>1 { desc.textureType = .type2DMultisample }
            return device.makeTexture(descriptor:desc)!
        }
        target=texture(.rgba16Float,1,false)
        behind=texture(.rgba16Float,1,false)
        let col=pass.colorAttachments[0]!
        col.loadAction = .clear
        col.clearColor=MTLClearColorMake(0,0,0,0)
        col.texture=samples>1 ? texture(.rgba16Float,samples,true) : target
        if samples>1 { col.resolveTexture=target }
        col.storeAction=samples>1 ? .multisampleResolve : .store
        pass.depthAttachment.texture=texture(.depth32Float,samples,true)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth=1
        pass.depthAttachment.storeAction = .dontCare
    }
    func draw(_ cb: MTLCommandBuffer, phase:Float) {
        var params=SIMD2<Float>(phase,Float(target.width)/Float(target.height))
        // Capture the rear half first. The front fold can now refract the
        // actual strand underneath, including its changing highlights.
        for rear in [true,false] {
            let output=rear ? behind : target
            if pass.colorAttachments[0].texture!.sampleCount > 1 {
                pass.colorAttachments[0].resolveTexture=output
            } else {
                pass.colorAttachments[0].texture=output
            }
            let enc=cb.makeRenderCommandEncoder(descriptor:pass)!
            enc.setRenderPipelineState(rear ? backPipeline : pipeline)
            enc.setDepthStencilState(depth)
            enc.setVertexBytes(&params,length:MemoryLayout.size(ofValue:params),index:0)
            enc.setFragmentBytes(&params,length:MemoryLayout.size(ofValue:params),index:0)
            if !rear { enc.setFragmentTexture(behind,index:0) }
            let count=6*768*64
            enc.drawPrimitives(type:.triangle,vertexStart:rear ? count/2:0,vertexCount:rear ? count/2:count)
            enc.endEncoding()
        }
    }
}
let ribbon = args[2]=="Infinity" ? try RibbonPass(device:gpu,library:lib,width:w,height:h) : nil

// Generate the HDR star field and tileable 3D turbulence once per render.
// These private Metal textures never ship with the desktop player.
func cosmicTextures() throws -> [MTLTexture] {
    let atlas = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:4608,height:3072,mipmapped:true)
    let field = MTLTextureDescriptor()
    field.textureType = .type3D
    field.pixelFormat = .rgba8Unorm
    field.width=256
    field.height=256
    field.depth=256
    let cb=queue.makeCommandBuffer()!
    var textures=[MTLTexture]()
    for (desc,name) in [(atlas,"bakeSky"),(field,"bakeVolume")] {
        desc.storageMode = .private
        desc.usage = [.shaderWrite,.shaderRead]
        guard let image=gpu.makeTexture(descriptor:desc),let fn=lib.makeFunction(name:name)
          else { fail("Could not create "+name) }
        let compute=try gpu.makeComputePipelineState(function:fn)
        let enc=cb.makeComputeCommandEncoder()!
        enc.setComputePipelineState(compute)
        enc.setTexture(image,index:0)
        enc.dispatchThreads(MTLSize(width:desc.width,height:desc.height,depth:desc.depth),
                            threadsPerThreadgroup:MTLSize(width:8,height:8,depth:desc.depth==1 ? 1:4))
        enc.endEncoding()
        if desc.mipmapLevelCount>1 {
            let b=cb.makeBlitCommandEncoder()!
            b.generateMipmaps(for:image)
            b.endEncoding()
        }
        textures.append(image)
    }
    cb.commit()
    cb.waitUntilCompleted()
    guard cb.status == .completed else {fail("Atmosphere bake failure")}
    return textures
}
let atmospheres = cosmic && args[2] != "Infinity" ? try cosmicTextures() : []

// Only the diffuse emission is low frequency. Reconstruct it between rays,
// then shade the foreground edges, hot stars and dust at full resolution.
let volumePipe:MTLComputePipelineState? = try lib.makeFunction(name:"integrateCloud").map {
    try gpu.makeComputePipelineState(function:$0)
}
let rayGrid:MTLTexture? = volumePipe.map { _ in
    let divisor = w>2000 ? 3:2
    let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,
                  width:w/divisor,height:h/divisor,mipmapped:false)
    spec.usage = [.shaderRead,.shaderWrite]
    spec.storageMode = .private
    return gpu.makeTexture(descriptor:spec)!
}
// A single high-quality resample for the entire loop. Keep static detail
// identical across frames, even when the sky and illumination are moving.
let sand: MTLTexture? = try {
    guard dunes else { return nil }
    let f = try gpu.makeComputePipelineState(function:lib.makeFunction(name:"filterSand")!)
    let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:w,height:h,mipmapped:false)
    spec.storageMode = .private
    spec.usage = [.shaderRead,.shaderWrite]
    let result = gpu.makeTexture(descriptor:spec)!
    let cb = queue.makeCommandBuffer()!
    let e = cb.makeComputeCommandEncoder()!
    e.setComputePipelineState(f)
    e.setTexture(result,index:0)
    for (i,v) in inputs.enumerated() {e.setTexture(v,index:i+1)}
    e.dispatchThreads(MTLSize(width:w,height:h,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
    e.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    guard cb.status == .completed else { fail("Dune resampling failed") }
    return result
}()
// Only the offline renderer allocates this sky. Draw three thin, folded
// sheets into one HDR buffer, preserving the sum where the folds overlap.
final class AuroraPass {
    let sheets: MTLTexture
    let sky: MTLTexture
    private let pipeline: MTLRenderPipelineState
    private let pass = MTLRenderPassDescriptor()
    private let desert: Float
    init(_ gpu: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue,
         _ w: Int, _ h: Int, _ dunes: Bool) throws {
        desert = dunes ? 1 : 0
        func texture(_ w:Int, _ h:Int, _ usage:MTLTextureUsage, _ samples:Int = 1) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,
                width:w,height:h,mipmapped:samples == 1)
            d.usage = usage
            d.storageMode = samples == 1 ? .private : .memoryless
            if samples>1 { d.textureType = .type2DMultisample; d.sampleCount=samples }
            return gpu.makeTexture(descriptor:d)!
        }
        sky = texture(4608,2304,[.shaderRead,.shaderWrite])
        let bake = try gpu.makeComputePipelineState(function:library.makeFunction(name:"polarAtlas")!)
        let cb = queue.makeCommandBuffer()!
        let e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(bake)
        e.setTexture(sky,index:0)
        var variant=desert
        e.setBytes(&variant,length:4,index:0)
        e.dispatchThreads(MTLSize(width:sky.width,height:sky.height,depth:1),
                          threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
        e.endEncoding()
        let b = cb.makeBlitCommandEncoder()!
        b.generateMipmaps(for:sky)
        b.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else { fail("Polar star field failed") }

        let spec=MTLRenderPipelineDescriptor()
        spec.vertexFunction=library.makeFunction(name:"polarVertex")
        spec.fragmentFunction=library.makeFunction(name:"polarFragment")
        let n=gpu.supportsTextureSampleCount(4) ? 4 : 1
        spec.rasterSampleCount=n
        let color=spec.colorAttachments[0]!
        color.pixelFormat = .rgba16Float
        color.isBlendingEnabled=true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        pipeline=try gpu.makeRenderPipelineState(descriptor:spec)
        let height=(h*3+3)/4
        sheets=texture(w,height,[.renderTarget,.shaderRead])
        let target=pass.colorAttachments[0]!
        target.texture=n>1 ? texture(w,height,[.renderTarget],n) : sheets
        target.loadAction = .clear
        target.clearColor = MTLClearColorMake(0,0,0,0)
        if n>1 { target.resolveTexture=sheets }
        target.storeAction=n>1 ? .multisampleResolve : .store
    }

    func draw(_ cb:MTLCommandBuffer, _ phase:Float) {
        let e=cb.makeRenderCommandEncoder(descriptor:pass)!
        e.setRenderPipelineState(pipeline)
        var params=SIMD2<Float>(phase,desert)
        e.setVertexBytes(&params,length:8,index:0)
        e.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:2*(8192+1),instanceCount:3)
        e.endEncoding()
        let b=cb.makeBlitCommandEncoder()!
        b.generateMipmaps(for:sheets)
        b.endEncoding()
    }
}
let auroraPass = auroral ? try AuroraPass(gpu,lib,queue,w,h,dunes) : nil

let fullCount = orbit ? 1200*30 : 2700
let count = study ? 24 : sample ? 360 : preview ? (cosmic ? 12 : dimensions ? 15 : 30)*30 : proof ? 60 : fullCount
let start=Date()
for frame in 0..<count {
    autoreleasepool {
        while !input.isReadyForMoreMediaData {
            if writer.status != .writing {fail("Write failure \(String(describing:writer.error))")}
            usleep(1000)
        }
        var out: CVPixelBuffer?
        let result=CVPixelBufferPoolCreatePixelBuffer(nil,buffers,&out)
        guard result == 0, let dst=out else {fail("No output buffer \(result)")}
        let textures=[plane(dst,0),plane(dst,1)]
        let cb=queue.makeCommandBuffer()!
        var phase=Float(frame)/Float(sample ? fullCount : count)
        if let volumePipe, let rayGrid {
            let integrator=cb.makeComputeCommandEncoder()!
            integrator.setComputePipelineState(volumePipe)
            integrator.setBytes(&phase,length:4,index:0)
            integrator.setTexture(atmospheres[1],index:0)
            integrator.setTexture(rayGrid,index:1)
            integrator.dispatchThreads(MTLSize(width:rayGrid.width,height:rayGrid.height,depth:1),
                            threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
            integrator.endEncoding()
        }
        ribbon?.draw(cb,phase:phase)
        auroraPass?.draw(cb,phase)
        let e=cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(pipe)
        for (i,v) in textures.enumerated() {e.setTexture(CVMetalTextureGetTexture(v),index:i)}
        for (i,v) in inputs.enumerated() {e.setTexture(v,index:i+2)}
        for (i,v) in atmospheres.enumerated() {e.setTexture(v,index:i+2)}
        if let sand { e.setTexture(sand,index:4) }
        if let auroraPass {
            e.setTexture(auroraPass.sky,index:5)
            e.setTexture(auroraPass.sheets,index:6)
        }
        if let rayGrid { e.setTexture(rayGrid,index:4) }
        if let ribbon { e.setTexture(ribbon.target,index:2) }
        e.setBytes(&phase,length:4,index:0)
        var kind = UInt32(dunes ? variant-originals.count : variant)
        e.setBytes(&kind,length:4,index:1)
        if tesseract {
            tesseractVertices(phase).withUnsafeBytes {
                e.setBytes($0.baseAddress!,length:$0.count,index:2)
            }
        }
        e.dispatchThreads(MTLSize(width:w/2,height:h/2,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
        e.endEncoding()
        cb.commit()
        withExtendedLifetime(textures){cb.waitUntilCompleted()}
        if cb.status != .completed {fail("GPU job error \(String(describing:cb.error))")}
        for (key,v) in [(kCVImageBufferColorPrimariesKey,kCVImageBufferColorPrimaries_P3_D65),(kCVImageBufferTransferFunctionKey,kCVImageBufferTransferFunction_sRGB),(kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_709_2)] {
            CVBufferSetAttachment(dst,key,v,.shouldPropagate)
        }
        guard pool.append(dst,withPresentationTime:CMTime(value:Int64(frame),timescale:30)) else {fail("Frame \(frame) rejected \(String(describing:writer.error))")}
        if frame%300==0 {print("frame",frame,"seconds",Date().timeIntervalSince(start));fflush(stdout)}
    }
}

writer.endSession(atSourceTime:CMTime(value:Int64(count),timescale:30))
input.markAsFinished()
let done=DispatchSemaphore(value:0)
writer.finishWriting{done.signal()}
done.wait()
if writer.status != .completed {fail("Finalization \(String(describing:writer.error))")}
print("Completed",outURL.path,count,"frames in",Date().timeIntervalSince(start))


