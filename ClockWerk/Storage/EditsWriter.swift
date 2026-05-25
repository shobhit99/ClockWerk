import Foundation
import os

enum EditsWriter {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editsWriter")

    /// Write `project` to `<bundle>/edits.json`. Atomic — uses `.atomic` write option.
    static func save(_ project: Project, to bundleURL: URL) throws {
        let editsURL = bundleURL.appendingPathComponent("edits.json")
        let data = try Project.encoder.encode(project)
        try data.write(to: editsURL, options: .atomic)
    }
}
