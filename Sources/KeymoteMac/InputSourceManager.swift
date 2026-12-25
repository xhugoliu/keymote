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
        public let isChinese: Bool

        public init(sourceID: String, localizedName: String, shortLabel: String, isChinese: Bool = false) {
            self.sourceID = sourceID
            self.localizedName = localizedName
            self.shortLabel = shortLabel
            self.isChinese = isChinese
        }
    }

    /// Distributed notification fired by macOS whenever the active keyboard input source changes.
    public static var selectionChangedNotificationName: Notification.Name {
        Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    }

    /// Last badge requested via `switchToNextInputSource()` (covers brief async commit delay in Carbon TIS).
    public private(set) static var lastSwitchedBadge: InputSourceBadge?

    public static func currentBadge() -> InputSourceBadge {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return InputSourceBadge(sourceID: "", localizedName: "ABC", shortLabel: "ABC", isChinese: false)
        }
        return badge(for: source)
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
            let current = currentBadge()
            lastSwitchedBadge = current
            return current
        }

        // Filter to concrete selectable keyboard layouts / input modes (skip parent IME containers when sub-modes exist).
        let sources: [TISInputSource] = rawList.filter { src in
            guard let type = stringProperty(src, key: kTISPropertyInputSourceType) else { return true }
            return type == (kTISTypeKeyboardLayout as String) || type == (kTISTypeKeyboardInputMode as String)
        }
        let candidates = sources.isEmpty ? rawList : sources
        guard candidates.count > 1 else {
            let current = currentBadge()
            lastSwitchedBadge = current
            return current
        }

        let currentID = currentBadge().sourceID
        let currentIdx = candidates.firstIndex { stringProperty($0, key: kTISPropertyInputSourceID) == currentID } ?? -1
        let nextSource = candidates[(currentIdx + 1) % candidates.count]
        let targetBadge = badge(for: nextSource)
        TISSelectInputSource(nextSource)
        let liveBadge = currentBadge()
        let resolved = liveBadge.sourceID == targetBadge.sourceID ? liveBadge : targetBadge
        lastSwitchedBadge = resolved
        return resolved
    }

    private static func badge(for source: TISInputSource) -> InputSourceBadge {
        let id = stringProperty(source, key: kTISPropertyInputSourceID) ?? ""
        let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? "ABC"
        return InputSourceBadge(
            sourceID: id,
            localizedName: name,
            shortLabel: makeShortLabel(id: id, name: name),
            isChinese: detectChineseInputSource(id: id, name: name)
        )
    }

    private static func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private static func detectChineseInputSource(id: String, name: String) -> Bool {
        let lowerID = id.lowercased()
        let lowerName = name.lowercased()
        if lowerID.contains("keylayout.abc") || lowerID.contains("keylayout.us") || lowerName == "abc" || lowerName.contains("english") {
            return false
        }
        let chineseIDTokens = [
            "wetype", "pinyin", "shuangpin", "scim", "tcim", "rime", "sogou", "baidu", "wubi", "cangjie", "zhuyin", "chinese", "zh-",
        ]
        if chineseIDTokens.contains(where: { lowerID.contains($0) }) {
            return true
        }
        let chineseNameTokens = ["微信", "拼音", "双拼", "五笔", "中文", "简体", "繁体", "鼠须管", "搜狗", "百度", "仓颉", "注音"]
        return chineseNameTokens.contains(where: { name.contains($0) })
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
