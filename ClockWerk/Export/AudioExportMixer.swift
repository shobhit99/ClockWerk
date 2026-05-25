import Foundation
import AVFoundation
import CoreMedia
import os

/// Wraps AVAssetReader + AVAssetReaderAudioMixOutput as @unchecked Sendable so the pair
/// can be returned from the static actor method and consumed by the caller across actor
/// boundaries.  AVAssetReader and its output objects are not thread-safe once reading has
/// started, but the contract here is that the caller owns the reader exclusively after
/// buildReader returns, so the @unchecked annotation is safe.
struct AudioReaderBundle: @unchecked Sendable {
    let reader: AVAssetReader
    let output: AVAssetReaderAudioMixOutput
}

/// Produces mixed PCM audio samples from a recording's mic.m4a + system.m4a according
/// to a Project.audio volume mix. The caller drives consumption via the returned reader.
actor AudioExportMixer {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "audioMixer")

    /// Builds the mixed audio reader for the trimmed range.
    /// Returns nil if there is no audio to mix (no source files OR both muted).
    static func buildReader(
        recording: Recording,
        audio: AudioMix,
        trim: TrimRange
    ) async throws -> AudioReaderBundle? {

        let micURL: URL? = (audio.effectiveMicVolume > 0) ? recording.micAudioURL : nil
        let sysURL: URL? = (audio.effectiveSystemVolume > 0) ? recording.systemAudioURL : nil

        guard micURL != nil || sysURL != nil else { return nil }

        let composition = AVMutableComposition()
        var addedTracks: [(AVMutableCompositionTrack, Float)] = []
        let trimRange = CMTimeRange(start: trim.inTime, end: trim.outTime)

        if let url = micURL {
            let asset = AVURLAsset(url: url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcTrack = audioTracks.first,
               let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let assetDuration = try await asset.load(.duration)
                let effectiveRange = trimRange.intersection(CMTimeRange(start: .zero, end: assetDuration))
                if effectiveRange.duration > .zero {
                    try compTrack.insertTimeRange(effectiveRange, of: srcTrack, at: effectiveRange.start)
                    addedTracks.append((compTrack, Float(audio.effectiveMicVolume)))
                }
            }
        }

        if let url = sysURL {
            let asset = AVURLAsset(url: url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcTrack = audioTracks.first,
               let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let assetDuration = try await asset.load(.duration)
                let effectiveRange = trimRange.intersection(CMTimeRange(start: .zero, end: assetDuration))
                if effectiveRange.duration > .zero {
                    try compTrack.insertTimeRange(effectiveRange, of: srcTrack, at: effectiveRange.start)
                    addedTracks.append((compTrack, Float(audio.effectiveSystemVolume)))
                }
            }
        }

        guard !addedTracks.isEmpty else { return nil }

        let mix = AVMutableAudioMix()
        mix.inputParameters = addedTracks.map { track, volume in
            let p = AVMutableAudioMixInputParameters(track: track)
            p.setVolume(volume, at: .zero)
            return p
        }

        let reader = try AVAssetReader(asset: composition)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderAudioMixOutput(
            audioTracks: composition.tracks(withMediaType: .audio),
            audioSettings: outputSettings
        )
        output.audioMix = mix
        output.alwaysCopiesSampleData = false

        reader.timeRange = CMTimeRange(start: trim.inTime, end: trim.outTime)
        guard reader.canAdd(output) else {
            logger.error("audio reader cannot add output")
            return nil
        }
        reader.add(output)

        guard reader.startReading() else {
            logger.error("audio reader failed to start: \(String(describing: reader.error), privacy: .public)")
            return nil
        }
        return AudioReaderBundle(reader: reader, output: output)
    }
}
