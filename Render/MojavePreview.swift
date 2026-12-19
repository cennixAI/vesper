import AVFoundation

// Two alternating tracks preserve native resolution across the six dissolves.
@main
struct MojavePreview {
    static func main() async throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let dest = URL(fileURLWithPath:CommandLine.arguments[2])
        guard !FileManager.default.fileExists(atPath:dest.path) else { throw CocoaError(.fileWriteFileExists) }
        let samples = [("Sunrise",8),("Silver",12),("Day",31),("Sunset",3),("Night",18),("Aurora",10),("Midnight",4)]
        let timeline = AVMutableComposition()
        let tracks = (0..<2).map { _ in timeline.addMutableTrack(withMediaType:.video,
                                             preferredTrackID:kCMPersistentTrackID_Invalid)! }
        let size = CGSize(width:3840,height:2160)
        func at(_ s:Int) -> CMTime { CMTime(value:Int64(s)*30,timescale:30) }
        func span(_ start:Int, _ duration:Int) -> CMTimeRange { CMTimeRange(start:at(start),duration:at(duration)) }
        var instructions = [AVMutableVideoCompositionInstruction]()
        for (i,clip) in samples.enumerated() {
            let movie = AVURLAsset(url:dir.appendingPathComponent("Mojave\(clip.0).mov"))
            let sources = try await movie.loadTracks(withMediaType:.video)
            guard let source = sources.first, try await source.load(.naturalSize) == size else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let track = tracks[i%2]
            let start = i*4
            try track.insertTimeRange(span(clip.1,6),of:source,at:at(start))
            if i > 0 {
                let transition = AVMutableVideoCompositionInstruction()
                transition.timeRange = span(start,2)
                let outgoing = AVMutableVideoCompositionLayerInstruction(assetTrack:tracks[1-i%2])
                outgoing.setOpacityRamp(fromStartOpacity:1,toEndOpacity:0,timeRange:transition.timeRange)
                transition.layerInstructions = [outgoing, AVMutableVideoCompositionLayerInstruction(assetTrack:track)]
                instructions.append(transition)
            }
            let hold = AVMutableVideoCompositionInstruction()
            hold.timeRange = span(i == 0 ? 0 : start+2, i == 0 || i == samples.count-1 ? 4 : 2)
            hold.layerInstructions = [AVMutableVideoCompositionLayerInstruction(assetTrack:track)]
            instructions.append(hold)
        }
        let spec = AVMutableVideoComposition()
        spec.frameDuration = CMTime(value:1,timescale:30)
        spec.renderSize = size
        spec.instructions = instructions
        spec.colorPrimaries = AVVideoColorPrimaries_P3_D65
        spec.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        spec.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        guard let exporter = AVAssetExportSession(asset:timeline,presetName:AVAssetExportPresetHEVCHighestQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        exporter.outputFileType = .mov
        exporter.outputURL = dest
        exporter.videoComposition = spec
        await exporter.export()
        if let error = exporter.error { throw error }
        guard exporter.status == .completed else { throw CocoaError(.fileWriteUnknown) }
        print(dest.path)
    }
}
