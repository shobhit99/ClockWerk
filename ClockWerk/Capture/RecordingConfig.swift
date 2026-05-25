import Foundation
import AVFoundation
import CoreGraphics

struct RecordingConfig: Equatable {
    enum Source: Equatable {
        case display(id: CGDirectDisplayID, name: String)
        case window(id: CGWindowID, ownerName: String, title: String)
    }

    let source: Source
    let micDeviceUID: String?
    let captureSystemAudio: Bool
    let captureCursor: Bool
    let countdownSeconds: Int
    let outputDirectory: URL

    static func defaultOutputDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = movies.appendingPathComponent("ClockWerk", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
