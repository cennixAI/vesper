import AVFoundation

// A direct excerpt from each 4K master. Keep the desktop pace and color profile.
@main
struct AuroraPreview {
    static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory:true)
        let timeline = AVMutableComposition()
        let track = timeline.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid)!
        let duration = CMTime(value:450,timescale:30)
        for name in ["MojaveAurora", "MontereyMidnight"] {
            let movie = AVURLAsset(url:dir.appendingPathComponent(name + ".mov"))
            let tracks = try await movie.loadTracks(withMediaType:.video)
            guard let source=tracks.first, try await source.load(.naturalSize)==CGSize(width:3840,height:2160)
                else { throw CocoaError(.fileReadCorruptFile) }
            try track.insertTimeRange(CMTimeRange(start:.zero,duration:duration),of:source,at:timeline.duration)
        }
        let dest = dir.appendingPathComponent("Northern Lights Preview.mov")
        guard !FileManager.default.fileExists(atPath:dest.path) else { throw CocoaError(.fileWriteFileExists) }
        let exporter = AVAssetExportSession(asset:timeline,presetName:AVAssetExportPresetPassthrough)!
        if #available(macOS 15, *) {
            try await exporter.export(to:dest,as:.mov)
        } else {
            exporter.outputURL=dest
            exporter.outputFileType = .mov
            await exporter.export()
            if let error = exporter.error { throw error }
        }
        print(dest.path)
    }
}
