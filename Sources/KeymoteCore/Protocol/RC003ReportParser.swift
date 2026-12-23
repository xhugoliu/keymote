import Foundation

public struct ParsedRC003Frame: Equatable, Sendable {
    public let reportID: UInt32
    public let keys: [KeyID]
    public let unknownUsages: [UInt16]

    public init(reportID: UInt32, keys: [KeyID], unknownUsages: [UInt16]) {
        self.reportID = reportID
        self.keys = keys
        self.unknownUsages = unknownUsages
    }
}

/// Pure HID parser for Xiaomi RC003 (`VID 0x2717 / PID 0x32B8`) Report ID 1.
/// Report ID 1 carries 3 little-endian 16-bit Keyboard/Keypad usage slots (6 bytes,
/// optionally prefixed with the 1-byte report ID on macOS).
public enum RC003ReportParser {
    public static func parse(reportID: UInt32, bytes: [UInt8]) -> ParsedRC003Frame {
        guard reportID == RC003HardwareSpec.keyboardReportID else {
            return ParsedRC003Frame(reportID: reportID, keys: [], unknownUsages: [])
        }

        var payload = bytes
        if payload.count == 7, payload.first == UInt8(reportID) {
            payload.removeFirst()
        }

        var keys: [KeyID] = []
        var unknown: [UInt16] = []

        var idx = 0
        while idx + 1 < payload.count {
            let usage = UInt16(payload[idx]) | (UInt16(payload[idx + 1]) << 8)
            if usage != 0 {
                if let key = RC003HardwareSpec.keyByUsage[usage] {
                    if !keys.contains(key) {
                        keys.append(key)
                    }
                } else if !unknown.contains(usage) {
                    unknown.append(usage)
                }
            }
            idx += 2
        }

        return ParsedRC003Frame(reportID: reportID, keys: keys, unknownUsages: unknown)
    }
}

/// Converts stateful HID key-set snapshots into discrete `.up` / `.down` physical edges.
/// Always emits `.up` edges before `.down` edges when keys swap between frames.
public struct HIDEdgeTracker: Sendable {
    private var pressed: [KeyID] = []

    public init() {}

    public var currentlyPressed: [KeyID] { pressed }

    public mutating func update(keys currentKeys: [KeyID], timestampNs: UInt64) -> [PhysicalKeyEdge] {
        var edges: [PhysicalKeyEdge] = []

        for oldKey in pressed where !currentKeys.contains(oldKey) {
            edges.append(PhysicalKeyEdge(key: oldKey, kind: .up, timestampNs: timestampNs))
        }
        for newKey in currentKeys where !pressed.contains(newKey) {
            edges.append(PhysicalKeyEdge(key: newKey, kind: .down, timestampNs: timestampNs))
        }

        pressed = currentKeys
        return edges
    }

    public mutating func reset(timestampNs: UInt64) -> [PhysicalKeyEdge] {
        let releases = pressed.map { PhysicalKeyEdge(key: $0, kind: .up, timestampNs: timestampNs) }
        pressed.removeAll()
        return releases
    }
}
