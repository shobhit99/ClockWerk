import Foundation
import CoreMedia
import os

enum BundleReader {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "bundleReader")

    enum LoadError: Error, Equatable {
        case missingMetadata
        case malformedMetadata(reason: String)
        case unsupportedSchemaVersion(Int)
        case unreadableVideo
        case missingClaimedAudio(filename: String)
    }

    /// Load a `.clockwerk` bundle from disk.
    /// Returns the loaded `Recording` and the editable `Project` (default if no edits.json).
    static func load(_ bundleURL: URL) throws -> (Recording, Project) {
        let fm = FileManager.default

        // 1. metadata.json
        let metaURL = BundleLayout.metadata(in: bundleURL)
        guard fm.fileExists(atPath: metaURL.path) else { throw LoadError.missingMetadata }
        let metaData = try Data(contentsOf: metaURL)
        let metadata: Metadata
        do { metadata = try Metadata.decoder.decode(Metadata.self, from: metaData) }
        catch { throw LoadError.malformedMetadata(reason: String(describing: error)) }

        // 2. schema_version
        guard metadata.schemaVersion <= BundleLayout.schemaVersion else {
            throw LoadError.unsupportedSchemaVersion(metadata.schemaVersion)
        }

        // 3. recording.mov non-empty
        let videoURL = BundleLayout.movie(in: bundleURL)
        let videoSize = (try? fm.attributesOfItem(atPath: videoURL.path)[.size] as? Int) ?? 0
        guard videoSize > 0 else { throw LoadError.unreadableVideo }

        // 4. optional audio files
        let micURL: URL? = {
            guard metadata.audio.micFilePresent else { return nil }
            let url = BundleLayout.micAudio(in: bundleURL)
            return fm.fileExists(atPath: url.path) ? url : nil
        }()
        let sysURL: URL? = {
            guard metadata.audio.systemAudioFilePresent else { return nil }
            let url = BundleLayout.systemAudio(in: bundleURL)
            return fm.fileExists(atPath: url.path) ? url : nil
        }()

        // 5. cursor.jsonl — skip malformed lines silently
        let cursorURL = BundleLayout.cursor(in: bundleURL)
        let cursorEvents = parseCursorLines(at: cursorURL)

        // 6. edits.json — present? load it; otherwise default Project
        let editsURL = bundleURL.appendingPathComponent("edits.json")
        let project: Project
        if fm.fileExists(atPath: editsURL.path) {
            do {
                let editsData = try Data(contentsOf: editsURL)
                project = try Project.decoder.decode(Project.self, from: editsData)
            } catch {
                logger.warning("edits.json malformed; using defaults. Reason: \(String(describing: error), privacy: .public)")
                let badURL = bundleURL.appendingPathComponent("edits.json.bad")
                try? fm.moveItem(at: editsURL, to: badURL)
                project = defaultProject(forDurationMs: metadata.durationMs)
            }
        } else {
            project = defaultProject(forDurationMs: metadata.durationMs)
        }

        let recording = Recording(
            bundleURL: bundleURL,
            metadata: metadata,
            videoURL: videoURL,
            micAudioURL: micURL,
            systemAudioURL: sysURL,
            cursorURL: cursorURL,
            cursorEvents: cursorEvents
        )
        return (recording, project)
    }

    private static func defaultProject(forDurationMs durationMs: Int) -> Project {
        // Use timescale 600 (standard movie timescale) so derived times retain
        // sub-second resolution. CMTime.zero (timescale=1) would collapse half-second
        // arithmetic to integer seconds.
        Project(trim: TrimRange(
            inTime: CMTime(value: 0, timescale: 600),
            outTime: CMTime(seconds: Double(durationMs) / 1000.0, preferredTimescale: 600)
        ))
    }

    private static func parseCursorLines(at url: URL) -> [CursorEvent] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return content
            .split(separator: "\n", omittingEmptySubsequences: true)
            .compactMap { try? CursorEvent.decode(jsonLine: String($0)) }
    }
}
