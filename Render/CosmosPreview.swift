import AppKit
import AVFoundation

// A shortened reel only. Keep the four master movies free of repeating
// meteor events. Reuse the desktop's actual layer, flight and timing curves.
@main
struct CosmosPreview {
    @MainActor static func main() async throws {
        let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let order:[Wallpaper]=[.pulsar,.wormhole,.nebula,.infinity]
        let timeline=AVMutableComposition()
        let track=timeline.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid)!
        let size=CGSize(width:1512,height:982)
        let root=CALayer(), video=CALayer()
        root.frame=CGRect(origin:.zero,size:size)
        video.frame=root.bounds
        root.addSublayer(video)
        var time=CMTime.zero
        for scene in order {
            let asset=AVURLAsset(url:folder.appendingPathComponent(scene.rawValue+"-preview.mov"))
            let clips=try await asset.loadTracks(withMediaType:.video)
            let duration=try await asset.load(.duration)
            precondition(abs(duration.seconds-12)<0.0001)
            try track.insertTimeRange(CMTimeRange(start:.zero,duration:duration),of:clips[0],at:time)
            let streak=CALayer()
            root.addSublayer(streak)
            let flight=MeteorFlight.make(scene,in:size,flipped:false)!
            flight.install(on:streak,at:time.seconds+4)
            print(scene.rawValue,flight.start,flight.end,flight.duration)
            time=CMTimeAdd(time,duration)
        }
        let instruction=AVMutableVideoCompositionInstruction()
        instruction.timeRange=CMTimeRange(start:.zero,duration:time)
        instruction.layerInstructions=[AVMutableVideoCompositionLayerInstruction(assetTrack:track)]
        let videoSpec=AVMutableVideoComposition()
        videoSpec.renderSize=size
        videoSpec.frameDuration=CMTime(value:1,timescale:30)
        videoSpec.instructions=[instruction]
        videoSpec.animationTool=AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer:video,in:root)
        videoSpec.colorPrimaries=AVVideoColorPrimaries_P3_D65
        videoSpec.colorTransferFunction=AVVideoTransferFunction_ITU_R_709_2
        videoSpec.colorYCbCrMatrix=AVVideoYCbCrMatrix_ITU_R_709_2
        let dest=folder.appendingPathComponent("Cosmos Preview.mov")
        precondition(!FileManager.default.fileExists(atPath:dest.path))
        let exporter=AVAssetExportSession(asset:timeline,presetName:AVAssetExportPresetHEVCHighestQuality)!
        exporter.outputURL=dest
        exporter.outputFileType = .mov
        exporter.videoComposition=videoSpec
        await exporter.export()
        guard exporter.status == .completed else {
            print(exporter.error as Any)
            exit(1)
        }
        print(dest.path)
    }
}
