import Carbon
import Foundation

/// Reads and switches the active macOS keyboard input source (e.g. ABC <-> WeType/Pinyin)
/// via Carbon Text Input Sources API (must be called on `@MainActor`).
@MainActor
public enum InputSourceManager {
    public struct InputSourceBadge: Equatable, Sendable {
        public let sourceID: String
        public let localizedName: String
        public let shortLabel: String

        public init(sourceID: String, localizedName: String, shortLabel: String) {
            self.sourceID = sourceID
            self.localizedName = localizedName
            self.shortLabel = shortLabel
        }
    }

    /// Distributed notification fired by macOS whenever the active keyboard input source changes.
    public static var selectionChangedNotificationName: Notification.Name {
        Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    }

    public static func currentBadge() -> InputSourceBadge {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return InputSourceBadge(sourceID: "", localizedName: "ABC", shortLabel: "ABC")
        }
        let id = stringProperty(source, key: kTISPropertyInputSourceID) ?? ""
        let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? "ABC"
        return InputSourceBadge(sourceID: id, localizedName: name, shortLabel: makeShortLabel(id: id, name: name))
    }

    /// Cycles to the next enabled, selectable keyboard input source and returns the new badge.
    @discardableResult
    public static func switchToNextInputSource() -> InputSourceBadge {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as CFString,
            kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue as Any,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue as Any,
        ]
        guard let listRef = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue(),
              let rawList = listRef as? [TISInputSource],
              !rawList.isEmpty else {
            return currentBadge()
        }

        // Filter to concrete selectable keyboard layouts / input modes (skip parent IME containers when sub-modes exist).
        let sources: [TISInputSource] = rawList.filter { src in
            guard let type = stringProperty(src, key: kTISPropertyInputSourceType) else { return true }
            return type == (kTISTypeKeyboardLayout as String) || type == (kTISTypeKeyboardInputMode as String)
        }
        let candidates = sources.isEmpty ? rawList : sources
        guard candidates.count > 1 else {
            return currentBadge()
        }

        let currentID = currentBadge().sourceID
        let currentIdx = candidates.firstIndex { stringProperty($0, key: kTISPropertyInputSourceID) == currentID } ?? -1
        let nextSource = candidates[(currentIdx + 1) % candidates.count]
        TISSelectInputSource(nextSource)
        return currentBadge()
    }

    private static func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private static func makeShortLabel(id: String, name: String) -> String {
        let lowerID = id.lowercased()
        let lowerName = name.lowercased()
        if lowerID.contains("keylayout.abc") || lowerName == "abc" {
            return "ABC"
        }
        if lowerID.contains("keylayout.us") || lowerName.contains("u.s.") || lowerName.contains("english") {
            return "EN"
        }
        if lowerID.contains("wetype") || name.contains("微信") {
            return "微信"
        }
        if lowerID.contains("pinyin") || name.contains("拼音") || name.contains("双拼") {
            return "拼"
        }
        if lowerID.contains("rime") || name.contains("鼠须管") {
            return "拼"
        }
        if name.count <= 3 {
            return name
        }
        return String(name.prefix(2))
    }
}
