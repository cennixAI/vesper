import Foundation
import AVFoundation
import VideoToolbox
import Metal
import CoreVideo
import CoreMedia
import Darwin
func fail(_ s:String)->Never {
    FileHandle.standardError.write(Data((s+"\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
guard args.count == 3 || args.count == 5, ["proof", "master"].contains(args[2]) else {
    fail("Usage: render directory proof|master [SonomaLight|SonomaDark input.mov]")
}
let dir = URL(fileURLWithPath:args[1],isDirectory:true)
let proof = args[2] == "proof"
let sonoma = args.count == 5
let name = sonoma ? args[3] : "Vesper"
if sonoma && !["SonomaLight", "SonomaDark"].contains(name) { fail("Unknown variant") }
let destination = proof ? (sonoma ? name+"-proof" : "Proof") : name
let outURL = dir.appendingPathComponent(destination+".mov")
if FileManager.default.fileExists(atPath:outURL.path) { fail("Destination already exists") }
let dev = MTLCreateSystemDefaultDevice()
guard let gpu=dev, let queue=gpu.makeCommandQueue() else { fail("Metal unavailable") }
let metal = sonoma ? URL(fileURLWithPath:args[0]).deletingLastPathComponent().appendingPathComponent("Sonoma.metal") : dir.appendingPathComponent("Light.metal")
let shader = try String(contentsOf:metal,encoding:.utf8)
let lib=try gpu.makeLibrary(source:shader,options:nil)
let pipe=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"tint")!)
var cache: CVMetalTextureCache?
guard CVMetalTextureCacheCreate(nil,nil,gpu,nil,&cache) == kCVReturnSuccess else {fail("Cache")}
func plane(_ buffer: CVPixelBuffer,_ index:Int)->CVMetalTexture {
    var cv:CVMetalTexture?
    let status = CVMetalTextureCacheCreateTextureFromImage(nil,cache!,buffer,nil,index==0 ? .r16Unorm : .rg16Unorm,CVPixelBufferGetWidthOfPlane(buffer,index),CVPixelBufferGetHeightOfPlane(buffer,index),index,&cv)
    if status != 0 || cv == nil { fail("CVMetalTexture creation \(status) plane \(index)") }
    return cv!
}
let src=AVURLAsset(url:sonoma ? URL(fileURLWithPath:args[4]) : dir.appendingPathComponent("base.mov"))
let reader=try AVAssetReader(asset:src)
let pixel=kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
let bufOpts:[String:Any]=[kCVPixelBufferPixelFormatTypeKey as String: pixel,kCVPixelBufferIOSurfacePropertiesKey as String: [String:Any](),kCVPixelBufferMetalCompatibilityKey as String:true]
let source=AVAssetReaderTrackOutput(track:src.tracks(withMediaType:.video)[0],outputSettings:bufOpts)
source.alwaysCopiesSampleData=false
reader.add(source)
let writer=try AVAssetWriter(outputURL:outURL,fileType:.mov)
let w=sonoma ? 3840 : 3024, h=sonoma ? 2160 : 1964
let color:[String:Any]=[AVVideoColorPrimariesKey:AVVideoColorPrimaries_P3_D65,AVVideoTransferFunctionKey:kCVImageBufferTransferFunction_sRGB,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
let compression:[String:Any]=[AVVideoAverageBitRateKey: 16_000_000,AVVideoExpectedSourceFrameRateKey:30,AVVideoMaxKeyFrameIntervalKey:120,AVVideoAllowFrameReorderingKey:true,AVVideoProfileLevelKey:kVTProfileLevel_HEVC_Main10_AutoLevel]
let settings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:w,AVVideoHeightKey:h,AVVideoColorPropertiesKey:color,AVVideoCompressionPropertiesKey:compression]
guard writer.canApply(outputSettings:settings,forMediaType:.video) else { fail("Unable to use requested settings") }
let input=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
input.expectsMediaDataInRealTime=false
var opts=bufOpts
opts[kCVPixelBufferWidthKey as String]=w
opts[kCVPixelBufferHeightKey as String]=h
let pool=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:opts)
writer.add(input)
guard reader.startReading(), writer.startWriting() else {fail("Start \(String(describing:reader.error)) \(String(describing:writer.error))")}
writer.startSession(atSourceTime:.zero)
guard let buffers=pool.pixelBufferPool else { fail("Output pool unavailable") }
let count=proof ? (sonoma ? 12 : 90) : (sonoma ? 2700 : 3600)
let start=Date()
for frame in 0..<count {
    autoreleasepool {
        guard let sample=source.copyNextSampleBuffer(),let original=CMSampleBufferGetImageBuffer(sample) else {fail("Source ended at frame \(frame), reader \(reader.status.rawValue) \(String(describing:reader.error))")}
        let pts=CMSampleBufferGetPresentationTimeStamp(sample).seconds
        if abs(pts-Double(frame)/30)>0.001 {fail("Unexpected timing at \(frame) = \(pts)")}
        while !input.isReadyForMoreMediaData {
            if writer.status != .writing {fail("Write failure \(String(describing:writer.error))")}
            usleep(1000)
        }
        var out: CVPixelBuffer?
        let result=CVPixelBufferPoolCreatePixelBuffer(nil,buffers,&out)
        guard result == 0, let dst=out else {fail("No output buffer \(result)")}
        var textures=[plane(original,0),plane(dst,0),plane(dst,1)]
        if sonoma { textures.append(plane(original,1)) }
        let cb=queue.makeCommandBuffer()!
        let e=cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(pipe)
        for (i,v) in textures.enumerated() {e.setTexture(CVMetalTextureGetTexture(v),index:i)}
        var phase=Float(frame)/Float(count)
        e.setBytes(&phase,length:4,index:0)
        if sonoma {
            var dark: UInt32 = name == "SonomaDark" ? 1 : 0
            e.setBytes(&dark,length:4,index:1)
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
reader.cancelReading()
writer.endSession(atSourceTime:CMTime(value:Int64(count),timescale:30))
input.markAsFinished()
let done=DispatchSemaphore(value:0)
writer.finishWriting{done.signal()}
done.wait()
if writer.status != .completed {fail("Finalization \(String(describing:writer.error))")}
print("Completed",outURL.path,count,"frames in",Date().timeIntervalSince(start))

