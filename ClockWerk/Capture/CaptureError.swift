import Foundation

enum CaptureError: Error, Equatable {
    case permissionDenied(String)
    case busy
    case streamFailed(String)
    case deviceUnavailable(String)
    case noAudioDevice
    case windowDisappeared
    case writerFailed(String)
    case alreadyStopped
}
