import Foundation
import CoreMedia
import Combine

@MainActor
final class PlaybackController: ObservableObject {

    @Published private(set) var currentTime: CMTime
    @Published private(set) var isPlaying: Bool = false

    private(set) var trim: TrimRange
    let duration: CMTime
    private let clock: any PlaybackClock

    init(clock: any PlaybackClock, trim: TrimRange, duration: CMTime) {
        self.clock = clock
        self.trim = trim
        self.duration = duration
        self.currentTime = trim.inTime
    }

    func play() {
        guard !isPlaying else { return }
        // If we're at the end, rewind to start
        if currentTime >= trim.outTime {
            currentTime = trim.inTime
        }
        isPlaying = true
        clock.start { [weak self] delta in
            self?.tick(delta: delta)
        }
    }

    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        clock.stop()
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: CMTime) {
        let clampedSeconds = max(
            CMTimeGetSeconds(trim.inTime),
            min(CMTimeGetSeconds(time), CMTimeGetSeconds(trim.outTime))
        )
        currentTime = CMTime(seconds: clampedSeconds, preferredTimescale: trim.inTime.timescale)
    }

    func updateTrim(_ newTrim: TrimRange) {
        trim = newTrim
        if currentTime < trim.inTime {
            currentTime = trim.inTime
        } else if currentTime > trim.outTime {
            currentTime = trim.outTime
        }
    }

    private func tick(delta: Double) {
        guard isPlaying else { return }
        let timescale = trim.inTime.timescale
        let deltaTime = CMTime(seconds: delta, preferredTimescale: timescale)
        let next = CMTimeAdd(currentTime, deltaTime)
        if next >= trim.outTime {
            currentTime = trim.outTime
            pause()
        } else {
            currentTime = next
        }
    }
}
