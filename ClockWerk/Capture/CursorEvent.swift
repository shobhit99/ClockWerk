import Foundation

enum CursorEvent: Equatable, Codable, Sendable {
    case move(x: Double, y: Double, t: Double)
    case click(button: Button, x: Double, y: Double, t: Double, phase: Phase)

    enum Button: String, Codable, Sendable { case left, right, other }
    enum Phase: String, Codable, Sendable { case down, up }

    private enum CodingKeys: String, CodingKey { case kind, button, x, y, t, phase }
    private enum Kind: String, Codable { case move, click }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .move(let x, let y, let t):
            try c.encode(Kind.move, forKey: .kind)
            try c.encode(x, forKey: .x)
            try c.encode(y, forKey: .y)
            try c.encode(t, forKey: .t)
        case .click(let button, let x, let y, let t, let phase):
            try c.encode(Kind.click, forKey: .kind)
            try c.encode(button, forKey: .button)
            try c.encode(x, forKey: .x)
            try c.encode(y, forKey: .y)
            try c.encode(t, forKey: .t)
            try c.encode(phase, forKey: .phase)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        let x = try c.decode(Double.self, forKey: .x)
        let y = try c.decode(Double.self, forKey: .y)
        let t = try c.decode(Double.self, forKey: .t)
        switch kind {
        case .move:
            self = .move(x: x, y: y, t: t)
        case .click:
            let button = try c.decode(Button.self, forKey: .button)
            let phase = try c.decode(Phase.self, forKey: .phase)
            self = .click(button: button, x: x, y: y, t: t, phase: phase)
        }
    }
}

extension CursorEvent {
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
    private static let decoder = JSONDecoder()

    func encodeAsJSONLine() throws -> String {
        let data = try Self.encoder.encode(self)
        guard let s = String(data: data, encoding: .utf8) else {
            throw EncodingError.invalidValue(self, .init(codingPath: [], debugDescription: "not utf8"))
        }
        return s + "\n"
    }

    static func decode(jsonLine line: String) throws -> CursorEvent {
        let trimmed = line.trimmingCharacters(in: .newlines)
        guard let data = trimmed.data(using: .utf8), !data.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "empty line"))
        }
        return try Self.decoder.decode(CursorEvent.self, from: data)
    }
}
