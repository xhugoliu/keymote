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
    public var localizedShortLabel: String {
        switch self {
        case .power: return L10n.tr("key.short.power")
        case .voice: return L10n.tr("key.short.voice")
        case .up: return L10n.tr("key.short.up")
        case .left: return L10n.tr("key.short.left")
        case .ok: return L10n.tr("key.short.ok")
        case .right: return L10n.tr("key.short.right")
        case .down: return L10n.tr("key.short.down")
        case .back: return L10n.tr("key.short.back")
        case .volUp: return L10n.tr("key.short.volUp")
        case .home: return L10n.tr("key.short.home")
        case .volDown: return L10n.tr("key.short.volDown")
        case .menu: return L10n.tr("key.short.menu")
        case .tv: return L10n.tr("key.short.tv")
        default: return rawValue
        }
    }

    public var localizedFullName: String {
        switch self {
        case .power: return L10n.tr("key.full.power")
        case .voice: return L10n.tr("key.full.voice")
        case .up: return L10n.tr("key.full.up")
        case .down: return L10n.tr("key.full.down")
        case .left: return L10n.tr("key.full.left")
        case .right: return L10n.tr("key.full.right")
        case .ok: return L10n.tr("key.full.ok")
        case .back: return L10n.tr("key.full.back")
        case .home: return L10n.tr("key.full.home")
        case .menu: return L10n.tr("key.full.menu")
        case .volUp: return L10n.tr("key.full.volUp")
        case .volDown: return L10n.tr("key.full.volDown")
        case .tv: return L10n.tr("key.full.tv")
        default: return localizedShortLabel
        }
    }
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
    public static let toolPalette = ToolID("toolPalette")

    public var displayName: String {
        switch self {
        case .gridPointer: return L10n.tr("tool.gridPointer")
        case .virtualKeyboard: return L10n.tr("tool.virtualKeyboard")
        case .appSwitcher: return L10n.tr("tool.appSwitcher")
        case .toolPalette: return L10n.tr("tool.toolPalette")
        default: return rawValue
        }
    }
}

/// Static hardware metadata for Xiaomi Bluetooth Remote 2 Pro (`RC003`, VID 0x2717 / PID 0x32B8).
public struct RC003KeyDescriptor: Equatable, Hashable, Sendable {
    public let key: KeyID
    public let hidUsage: UInt16
    public let fallbackShortLabel: String
    public let symbolName: String

    /// Dynamically localized short label matching the active UI language.
    public var shortLabel: String {
        let resolved = key.localizedShortLabel
        return resolved == key.rawValue ? fallbackShortLabel : resolved
    }

    public init(key: KeyID, hidUsage: UInt16, shortLabel: String, symbolName: String) {
        self.key = key
        self.hidUsage = hidUsage
        self.fallbackShortLabel = shortLabel
        self.symbolName = symbolName
    }
}

public enum RC003HardwareSpec {
    public static let vendorID: Int = 0x2717
    public static let productID: Int = 0x32B8
    public static let keyboardReportID: UInt32 = 1

    public static let descriptors: [RC003KeyDescriptor] = [
        RC003KeyDescriptor(key: .power, hidUsage: 0x0066, shortLabel: "Power", symbolName: "power"),
        RC003KeyDescriptor(key: .voice, hidUsage: 0x003E, shortLabel: "Voice", symbolName: "mic"),
        RC003KeyDescriptor(key: .up, hidUsage: 0x0052, shortLabel: "Up", symbolName: "arrowtriangle.up.fill"),
        RC003KeyDescriptor(key: .left, hidUsage: 0x0050, shortLabel: "Left", symbolName: "arrowtriangle.left.fill"),
        RC003KeyDescriptor(key: .ok, hidUsage: 0x0028, shortLabel: "OK", symbolName: "circle.fill"),
        RC003KeyDescriptor(key: .right, hidUsage: 0x004F, shortLabel: "Right", symbolName: "arrowtriangle.right.fill"),
        RC003KeyDescriptor(key: .down, hidUsage: 0x0051, shortLabel: "Down", symbolName: "arrowtriangle.down.fill"),
        RC003KeyDescriptor(key: .back, hidUsage: 0x00F1, shortLabel: "Back", symbolName: "chevron.left"),
        RC003KeyDescriptor(key: .volUp, hidUsage: 0x0080, shortLabel: "Vol+", symbolName: "plus"),
        RC003KeyDescriptor(key: .home, hidUsage: 0x004A, shortLabel: "Home", symbolName: "house"),
        RC003KeyDescriptor(key: .volDown, hidUsage: 0x0081, shortLabel: "Vol-", symbolName: "minus"),
        RC003KeyDescriptor(key: .menu, hidUsage: 0x0065, shortLabel: "Menu", symbolName: "line.3.horizontal"),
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
