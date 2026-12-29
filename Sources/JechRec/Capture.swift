import AVFoundation
import ScreenCaptureKit

/// Graba un tramo continuo. Cada pausa cierra un tramo y al final se unen.
final class SegmentRecorder: NSObject, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate {
    let url: URL
    private let fileType: AVFileType
    private let codec: AVVideoCodecType
    private var stream: SCStream?
    private var output: SCRecordingOutput?

    @MainActor var onUnexpectedStop: ((Error) -> Void)?
    @MainActor private var result: Bool?
    @MainActor private var waiter: CheckedContinuation<Bool, Never>?

    init(url: URL, fileType: AVFileType, codec: AVVideoCodecType) {
        self.url = url
        self.fileType = fileType
        self.codec = codec
    }

    @MainActor
    func start(filter: SCContentFilter, config: SCStreamConfiguration) async throws {
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = url
        recording.outputFileType = fileType
        recording.videoCodecType = codec

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        let output = SCRecordingOutput(configuration: recording, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInitiated))
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        self.stream = stream
        self.output = output
    }

    /// Cambia la fuente sin cortar la grabación. El tamaño de salida no cambia.
    @MainActor
    func update(filter: SCContentFilter, config: SCStreamConfiguration) async throws {
        try await stream?.updateContentFilter(filter)
        try await stream?.updateConfiguration(config)
    }

    /// Devuelve true si el archivo quedó cerrado y utilizable.
    @MainActor
    func stop() async -> Bool {
        try? await stream?.stopCapture()
        let finished: Bool
        if let result {
            finished = result
        } else {
            finished = await withCheckedContinuation { continuation in
                waiter = continuation
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(8))
                    self.resolve(false)
                }
            }
        }
        stream = nil
        output = nil
        return finished && FileManager.default.fileExists(atPath: url.path)
    }

    @MainActor
    private func resolve(_ ok: Bool) {
        if result == nil { result = ok }
        waiter?.resume(returning: result ?? ok)
        waiter = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {}

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in self.onUnexpectedStop?(error) }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.resolve(true) }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        Task { @MainActor in
            self.resolve(false)
            self.onUnexpectedStop?(error)
        }
    }
}

enum Merger {
    static func merge(_ parts: [URL], into destination: URL, fileType: AVFileType) async throws {
        guard let first = parts.first else { throw RecorderError("No se grabó ningún cuadro.") }
        if parts.count == 1 {
            try FileManager.default.moveItem(at: first, to: destination)
            return
        }

        let composition = AVMutableComposition()
        var video: AVMutableCompositionTrack?
        var audio: [AVMutableCompositionTrack] = []
        var cursor = CMTime.zero

        for url in parts {
            let asset = AVURLAsset(url: url)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let source = videoTracks.first else { continue }
            let range = try await source.load(.timeRange)

            if video == nil {
                video = composition.addMutableTrack(withMediaType: .video,
                                                    preferredTrackID: kCMPersistentTrackID_Invalid)
            }
            try video?.insertTimeRange(range, of: source, at: cursor)

            // Audio del sistema y micrófono pueden venir en pistas separadas
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            for (index, track) in audioTracks.enumerated() {
                if index >= audio.count,
                   let new = composition.addMutableTrack(withMediaType: .audio,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) {
                    audio.append(new)
                }
                let trackRange = try await track.load(.timeRange)
                let duration = CMTimeMinimum(trackRange.duration, range.duration)
                try audio[index].insertTimeRange(CMTimeRange(start: trackRange.start, duration: duration),
                                                 of: track, at: cursor)
            }
            cursor = cursor + range.duration
        }

        guard let export = AVAssetExportSession(asset: composition,
                                                presetName: AVAssetExportPresetPassthrough) else {
            throw RecorderError("No se pudo preparar la exportación.")
        }
        try await export.export(to: destination, as: fileType)
    }
}
