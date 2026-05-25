import Foundation
import UniformTypeIdentifiers

enum BundleLayout {
    static let utiIdentifier = "com.shobhit.clockwerk.screenstudio"
    static let fileExtension = "screenstudio"
    static let movieFilename = "recording.mov"
    static let micAudioFilename = "mic.m4a"
    static let systemAudioFilename = "system.m4a"
    static let cursorFilename = "cursor.jsonl"
    static let metadataFilename = "metadata.json"
    static let schemaVersion = 1

    static var contentType: UTType {
        UTType(exportedAs: utiIdentifier)
    }

    static func movie(in bundle: URL) -> URL { bundle.appendingPathComponent(movieFilename) }
    static func micAudio(in bundle: URL) -> URL { bundle.appendingPathComponent(micAudioFilename) }
    static func systemAudio(in bundle: URL) -> URL { bundle.appendingPathComponent(systemAudioFilename) }
    static func cursor(in bundle: URL) -> URL { bundle.appendingPathComponent(cursorFilename) }
    static func metadata(in bundle: URL) -> URL { bundle.appendingPathComponent(metadataFilename) }

    static func newBundleURL(in directory: URL, suggestedName: String = "Recording") -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = formatter.string(from: Date())
        let filename = "\(suggestedName) \(stamp).\(fileExtension)"
        return directory.appendingPathComponent(filename)
    }
}
