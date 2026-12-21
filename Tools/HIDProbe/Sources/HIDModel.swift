import Foundation

enum RC003Button: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case power
    case voice
    case up
    case left
    case ok
    case right
    case down
    case back
    case volUp
    case home
    case volDown
    case menu
    case tv

    var id: String { rawValue }

    var usage: UInt16 {
        switch self {
        case .power: return 0x0066
        case .voice: return 0x003E
        case .up: return 0x0052
        case .left: return 0x0050
        case .ok: return 0x0028
        case .right: return 0x004F
        case .down: return 0x0051
        case .back: return 0x00F1
        case .volUp: return 0x0080
        case .home: return 0x004A
        case .volDown: return 0x0081
        case .menu: return 0x0065
        case .tv: return 0x0035
        }
    }

    var shortLabel: String {
        switch self {
        case .power: return "电源"
        case .voice: return "语音"
        case .up: return "上"
        case .left: return "左"
        case .ok: return "OK"
        case .right: return "右"
        case .down: return "下"
        case .back: return "返回"
        case .volUp: return "音+"
        case .home: return "主页"
        case .volDown: return "音-"
        case .menu: return "菜单"
        case .tv: return "TV"
        }
    }

    var matrixLabel: String {
        switch self {
        case .power: return "PWR"
        case .voice: return "MIC"
        case .up: return "↑"
        case .left: return "←"
        case .ok: return "OK"
        case .right: return "→"
        case .down: return "↓"
        case .back: return "BCK"
        case .volUp: return "V+"
        case .home: return "HOM"
        case .volDown: return "V-"
        case .menu: return "MNU"
        case .tv: return "TV"
        }
    }

    var hexUsage: String {
        String(format: "0x%04X", usage)
    }

    static let byUsage: [UInt16: RC003Button] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0.usage, $0) }
    )
}

struct ButtonPair: Hashable, Codable, Identifiable, Sendable {
    let first: RC003Button
    let second: RC003Button

    init(_ a: RC003Button, _ b: RC003Button) {
        let ai = RC003Button.allCases.firstIndex(of: a) ?? 0
        let bi = RC003Button.allCases.firstIndex(of: b) ?? 0
        if ai <= bi {
            self.first = a
            self.second = b
        } else {
            self.first = b
            self.second = a
        }
    }

    var id: String { "\(first.rawValue)+\(second.rawValue)" }
    var displayName: String { "\(first.shortLabel) + \(second.shortLabel)" }
    var buttonSet: Set<RC003Button> { [first, second] }
}

enum PairResultKind: String, Codable, Sendable {
    case passed
    case blocked
    case replaced
    case reserved
}

struct PairTestRecord: Codable, Equatable, Sendable {
    let kind: PairResultKind
    let note: String
    let sampleHex: String?
}

struct TripletTestStep: Identifiable, Sendable {
    let id: String
    let buttons: [RC003Button]
    let reason: String

    var displayName: String {
        buttons.map(\.shortLabel).joined(separator: " + ")
    }

    var buttonSet: Set<RC003Button> { Set(buttons) }
}

enum TripletResultKind: String, Codable, Sendable {
    case passed
    case blocked
    case ghostDetected
}

struct TripletTestRecord: Codable, Equatable, Sendable {
    let id: String
    let buttons: [String]
    let kind: TripletResultKind
    let observedMaxButtons: Int
    let note: String
    let sampleHex: String?
}

struct SingleKeyStat: Codable, Equatable, Sendable {
    var downCount: Int = 0
    var upCount: Int = 0
    var lastPressMs: Int?
    var passed: Bool { downCount > 0 && upCount > 0 }
}

struct ParsedHIDReport: Identifiable, Sendable {
    let id: UInt64
    let uptimeMs: Int
    let deltaMs: Int
    let reportID: UInt32
    let rawBytes: [UInt8]
    let slots: [UInt16]
    let buttons: [RC003Button]
    let unknownUsages: [UInt16]
    let sourcePath: String

    var hexString: String {
        rawBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    var buttonSet: Set<RC003Button> { Set(buttons) }
}

enum RC003ReportParser {
    /// Parses a raw HID input report from RC003/RC001 (`VID 0x2717 / PID 0x32B8`).
    /// Report ID 1 carries 3 little-endian 16-bit Keyboard/Keypad usage slots (6 payload bytes,
    /// optionally prefixed with the 1-byte reportID on macOS).
    static func parse(
        sequence: UInt64,
        uptimeMs: Int,
        deltaMs: Int,
        reportID: UInt32,
        bytes: [UInt8],
        sourcePath: String
    ) -> ParsedHIDReport {
        guard reportID == 1 else {
            return ParsedHIDReport(
                id: sequence,
                uptimeMs: uptimeMs,
                deltaMs: deltaMs,
                reportID: reportID,
                rawBytes: bytes,
                slots: [],
                buttons: [],
                unknownUsages: [],
                sourcePath: sourcePath
            )
        }

        var payload = bytes
        if payload.count == 7, payload.first == UInt8(reportID) {
            payload.removeFirst()
        }

        var slots: [UInt16] = []
        var buttons: [RC003Button] = []
        var unknown: [UInt16] = []

        var idx = 0
        while idx + 1 < payload.count {
            let usage = UInt16(payload[idx]) | (UInt16(payload[idx + 1]) << 8)
            slots.append(usage)
            if usage != 0 {
                if let btn = RC003Button.byUsage[usage] {
                    if !buttons.contains(btn) { buttons.append(btn) }
                } else if !unknown.contains(usage) {
                    unknown.append(usage)
                }
            }
            idx += 2
        }

        return ParsedHIDReport(
            id: sequence,
            uptimeMs: uptimeMs,
            deltaMs: deltaMs,
            reportID: reportID,
            rawBytes: bytes,
            slots: slots,
            buttons: buttons,
            unknownUsages: unknown,
            sourcePath: sourcePath
        )
    }
}

enum ProbeCurriculum {
    /// High-value representative pairs across all zones of RC003.
    /// Deliberately excludes Home + Menu (reserved by stock firmware for BLE pairing).
    static let guidedPairs: [(pair: ButtonPair, group: String, hint: String)] = [
        // D-pad internal (adjacent, opposite, center)
        (ButtonPair(.up, .right), "十字盘内部", "验证相邻方向键并击"),
        (ButtonPair(.up, .left), "十字盘内部", "验证相邻方向键并击"),
        (ButtonPair(.down, .right), "十字盘内部", "验证相邻方向键并击"),
        (ButtonPair(.down, .left), "十字盘内部", "验证相邻方向键并击"),
        (ButtonPair(.up, .ok), "十字盘内部", "验证方向键 + OK 并击"),
        (ButtonPair(.left, .ok), "十字盘内部", "验证方向键 + OK 并击"),
        (ButtonPair(.up, .down), "十字盘内部", "验证对向方向键（物理翘板是否允许）"),
        (ButtonPair(.left, .right), "十字盘内部", "验证对向方向键（物理翘板是否允许）"),

        // Lower 3x2 block (same column, same row, diagonal)
        (ButtonPair(.back, .home), "下排 3×2 区", "左列高频双键 Combo"),
        (ButtonPair(.volUp, .volDown), "下排 3×2 区", "音量一体翘板双端是否能同按"),
        (ButtonPair(.volDown, .tv), "下排 3×2 区", "右列下两键并击"),
        (ButtonPair(.back, .volUp), "下排 3×2 区", "下排第一行左右并击"),
        (ButtonPair(.home, .volDown), "下排 3×2 区", "下排第二行左右并击"),
        (ButtonPair(.menu, .tv), "下排 3×2 区", "下排第三行左右并击"),
        (ButtonPair(.back, .tv), "下排 3×2 区", "下排对角双键并击"),

        // Cross-zone layer-hold combinations
        (ButtonPair(.back, .ok), "跨区按住切层", "常用：按住返回切层 + 点 OK"),
        (ButtonPair(.back, .up), "跨区按住切层", "常用：按住返回切层 + 方向键"),
        (ButtonPair(.home, .ok), "跨区按住切层", "常用：按住主页切层 + 点 OK"),
        (ButtonPair(.menu, .up), "跨区按住切层", "常用：按住菜单切层 + 方向键"),
        (ButtonPair(.tv, .ok), "跨区按住切层", "常用：按住 TV 切层 + 点 OK"),
        (ButtonPair(.power, .ok), "顶部键组合", "顶部电源键 + OK"),
        (ButtonPair(.voice, .ok), "顶部键组合", "顶部语音键 + OK（同时观察语音流期间按键）"),
    ]

    static let reservedPairs: [ButtonPair: String] = [
        ButtonPair(.home, .menu): "原厂蓝牙配对保留组合（长按会触发重新配对，请勿长按）",
    ]

    static let guidedTriplets: [TripletTestStep] = [
        TripletTestStep(
            id: "back-up-right",
            buttons: [.back, .up, .right],
            reason: "跨区切层 + 双方向斜向（测 3KRO 与矩阵矩形鬼影）"
        ),
        TripletTestStep(
            id: "back-home-volup",
            buttons: [.back, .home, .volUp],
            reason: "下排 3×2 经典 L 形三顶点（最容易触发无二极管矩阵鬼影，观察是否冒出 Vol-！）"
        ),
        TripletTestStep(
            id: "home-voldown-tv",
            buttons: [.home, .volDown, .tv],
            reason: "下排 3×2 另一组 L 形三顶点（观察是否冒出 Menu 鬼键，避开 Home+Menu 配对！）"
        ),
        TripletTestStep(
            id: "up-right-ok",
            buttons: [.up, .right, .ok],
            reason: "十字盘内部三键并发"
        ),
        TripletTestStep(
            id: "back-ok-tv",
            buttons: [.back, .ok, .tv],
            reason: "三区分散三键并发"
        ),
    ]
}

struct SanitizedExportPayload: Codable {
    let generatedAtISO8601: String
    let model: String
    let firmwareRevision: String
    let hardwareRevision: String
    let reportIntervalMicros: Int?
    let maxObservedRollover: Int
    let totalReportsObserved: Int
    let nonKeyboardReportIDCounts: [String: Int]
    let unknownUsagesObserved: [String]
    let ghostSuspectEvents: [String]
    let singleKeyStats: [String: SingleKeyStat]
    let pairResults: [String: PairTestRecord]
    let tripletResults: [TripletTestRecord]
}
