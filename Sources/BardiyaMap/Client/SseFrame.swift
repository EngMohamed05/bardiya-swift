import Foundation

/// One server-sent event from a tracking session stream.
public struct SseFrame: Sendable, Equatable {
    /// `snapshot`, `location`, `heartbeat`, `limit` or `closed`.
    public let type: String?
    /// Event id; a `location` frame carries `<session_id>:<state_version>`.
    public let id: String?
    /// Raw `data:` payload, with multi-line data joined by `\n`.
    public let data: String

    public init(type: String?, id: String?, data: String) {
        self.type = type
        self.id = id
        self.data = data
    }

    /// The payload decoded as a JSON object, or `nil` when it is not one.
    public func jsonObject() -> [String: Any]? {
        guard let bytes = data.data(using: .utf8) else {
            return nil
        }
        return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
    }
}

/// Incremental `text/event-stream` parser.
///
/// The wire format is line based: `event:`, `id:` and `data:` fields accumulate
/// until a blank line dispatches the event. Comments (`: keep-alive`) are
/// ignored. Multi-line `data:` fields are joined with `\n`, as the specification
/// requires.
public struct SseParser {
    private var eventType: String?
    private var id: String?
    private var data: [String] = []

    public init() {}

    /// Consumes one line. Returns a frame when the line terminates an event.
    public mutating func consume(_ line: String) -> SseFrame? {
        if line.isEmpty {
            return dispatch()
        }
        if line.hasPrefix(":") {
            return nil
        }

        let field: String
        var value: String
        if let colon = line.firstIndex(of: ":") {
            field = String(line[line.startIndex..<colon])
            value = String(line[line.index(after: colon)...])
            if value.hasPrefix(" ") {
                value.removeFirst()
            }
        } else {
            field = line
            value = ""
        }

        switch field {
        case "event":
            eventType = value
        case "id":
            id = value
        case "data":
            data.append(value)
        default:
            break
        }
        return nil
    }

    /// Dispatches a trailing event that was not followed by a blank line.
    public mutating func finish() -> SseFrame? {
        dispatch()
    }

    private mutating func dispatch() -> SseFrame? {
        defer {
            eventType = nil
            id = nil
            data = []
        }
        guard !data.isEmpty else {
            return nil
        }
        return SseFrame(type: eventType, id: id, data: data.joined(separator: "\n"))
    }
}
