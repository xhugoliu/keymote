import Foundation

/// Logical key identifier decoupled from hardware HID usage codes.
/// Open `RawRepresentable` string design keeps v1 ergonomic (dot-syntax static constants)
/// while allowing future remotes/controllers to introduce new keys without engine rewrites.
public struct KeyID: RawRepresentable, Codable, CodingKeyRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public var codingKey: any CodingKey { rawValue.codingKey }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    public var description: String { rawValue }

    // MARK: - Xiaomi RC003 13-key standard constants
    public static let power = KeyID("power")
    public static let voice = KeyID("voice")
    public static let up = KeyID("up")
    public static let left = KeyID("left")
    public static let ok = KeyID("ok")
    public static let right = KeyID("right")
    public static let down = KeyID("down")
    public static let back = KeyID("back")
    public static let volUp = KeyID("volUp")
    public static let home = KeyID("home")
    public static let volDown = KeyID("volDown")
    public static let menu = KeyID("menu")
    public static let tv = KeyID("tv")
}

/// Logical layer identifier.
public struct LayerID: RawRepresentable, Codable, CodingKeyRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public var codingKey: any CodingKey { rawValue.codingKey }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    public var description: String { rawValue }

    public static let base = LayerID("base")
    public static let window = LayerID("window")
    public static let tab = LayerID("tab")
    public static let media = LayerID("media")
}

/// Interactive tool identifier for built-in full-screen / floating tools that temporarily
/// take over physical remote keys while active (e.g. Grid Pointer, future OSK / Palette).
public struct ToolID: RawRepresentable, Codable, CodingKeyRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public var codingKey: any CodingKey { rawValue.codingKey }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    public var description: String { rawValue }

    public static let gridPointer = ToolID("gridPointer")
    public static let virtualKeyboard = ToolID("virtualKeyboard")
    public static let appSwitcher = ToolID("appSwitcher")

    public var displayName: String {
        switch self {
        case .gridPointer: return "网格指针"
        case .virtualKeyboard: return "虚拟键盘"
        case .appSwitcher: return "应用切换"
        default: return rawValue
        }
    }
}

/// Static hardware metadata for Xiaomi Bluetooth Remote 2 Pro (`RC003`, VID 0x2717 / PID 0x32B8).
public struct RC003KeyDescriptor: Equatable, Hashable, Sendable {
    public let key: KeyID
    public let hidUsage: UInt16
    public let shortLabel: String
    public let symbolName: String

    public init(key: KeyID, hidUsage: UInt16, shortLabel: String, symbolName: String) {
        self.key = key
        self.hidUsage = hidUsage
        self.shortLabel = shortLabel
        self.symbolName = symbolName
    }
}

public enum RC003HardwareSpec {
    public static let vendorID: Int = 0x2717
    public static let productID: Int = 0x32B8
    public static let keyboardReportID: UInt32 = 1

    public static let descriptors: [RC003KeyDescriptor] = [
        RC003KeyDescriptor(key: .power, hidUsage: 0x0066, shortLabel: "电源", symbolName: "power"),
        RC003KeyDescriptor(key: .voice, hidUsage: 0x003E, shortLabel: "语音", symbolName: "mic"),
        RC003KeyDescriptor(key: .up, hidUsage: 0x0052, shortLabel: "上", symbolName: "arrowtriangle.up.fill"),
        RC003KeyDescriptor(key: .left, hidUsage: 0x0050, shortLabel: "左", symbolName: "arrowtriangle.left.fill"),
        RC003KeyDescriptor(key: .ok, hidUsage: 0x0028, shortLabel: "OK", symbolName: "circle.fill"),
        RC003KeyDescriptor(key: .right, hidUsage: 0x004F, shortLabel: "右", symbolName: "arrowtriangle.right.fill"),
        RC003KeyDescriptor(key: .down, hidUsage: 0x0051, shortLabel: "下", symbolName: "arrowtriangle.down.fill"),
        RC003KeyDescriptor(key: .back, hidUsage: 0x00F1, shortLabel: "返回", symbolName: "chevron.left"),
        RC003KeyDescriptor(key: .volUp, hidUsage: 0x0080, shortLabel: "音+", symbolName: "plus"),
        RC003KeyDescriptor(key: .home, hidUsage: 0x004A, shortLabel: "主页", symbolName: "house"),
        RC003KeyDescriptor(key: .volDown, hidUsage: 0x0081, shortLabel: "音-", symbolName: "minus"),
        RC003KeyDescriptor(key: .menu, hidUsage: 0x0065, shortLabel: "菜单", symbolName: "line.3.horizontal"),
        RC003KeyDescriptor(key: .tv, hidUsage: 0x0035, shortLabel: "TV", symbolName: "tv"),
    ]

    public static let keyByUsage: [UInt16: KeyID] = Dictionary(
        uniqueKeysWithValues: descriptors.map { ($0.hidUsage, $0.key) }
    )

    public static let descriptorByKey: [KeyID: RC003KeyDescriptor] = Dictionary(
        uniqueKeysWithValues: descriptors.map { ($0.key, $0) }
    )

    public static let allUsages: [UInt64] = descriptors.map { UInt64($0.hidUsage) }
}
