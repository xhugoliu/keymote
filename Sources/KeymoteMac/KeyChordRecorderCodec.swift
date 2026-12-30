import AppKit
import CoreGraphics
import Foundation
import KeymoteCore

/// Bidirectional macOS `CGKeyCode` / device-dependent `NSEvent.ModifierFlags` decoder
/// for recording exact Left/Right shortcuts and pure modifier-only chords in GUI Settings.
public enum KeyChordRecorderCodec {
    // Device-dependent left/right modifier bits from <IOKit/hidsystem/IOLLEvent.h>
    private static let leftControlMask: UInt64 = 0x0000_0001
    private static let rightControlMask: UInt64 = 0x0000_2000
    private static let leftShiftMask: UInt64 = 0x0000_0002
    private static let rightShiftMask: UInt64 = 0x0000_0004
    private static let leftOptionMask: UInt64 = 0x0000_0020
    private static let rightOptionMask: UInt64 = 0x0000_0040
    private static let leftCommandMask: UInt64 = 0x0000_0008
    private static let rightCommandMask: UInt64 = 0x0000_0010

    /// Canonical display/serialization order for modifier chips and chords.
    public static let canonicalModifierOrder: [ModifierKey] = [
        .leftControl, .rightControl,
        .leftShift, .rightShift,
        .leftOption, .rightOption,
        .leftCommand, .rightCommand,
        .fn,
    ]

    private static let keyByVirtualCode: [CGKeyCode: KeyboardKey] = {
        var map: [CGKeyCode: KeyboardKey] = [:]
        for key in KeyboardKey.allCases {
            if let vk = CGEventKeySynthesizer.virtualKey(for: key) {
                map[vk] = key
            }
        }
        return map
    }()

    private static let modifierByVirtualCode: [CGKeyCode: ModifierKey] = {
        var map: [CGKeyCode: ModifierKey] = [:]
        for mod in ModifierKey.allCases {
            map[CGEventKeySynthesizer.virtualKey(for: mod)] = mod
        }
        return map
    }()

    public static func keyboardKey(for virtualKey: CGKeyCode) -> KeyboardKey? {
        keyByVirtualCode[virtualKey]
    }

    public static func modifierKey(for virtualKey: CGKeyCode) -> ModifierKey? {
        modifierByVirtualCode[virtualKey]
    }

    /// Extracts exact Left/Right `ModifierKey` values from raw `CGEventFlags` / `NSEvent.modifierFlags.rawValue`.
    /// When a synthetic event sets only a device-independent modifier mask without side bits, falls back to `.left*`.
    public static func modifiers(from rawFlags: UInt64) -> [ModifierKey] {
        var result: [ModifierKey] = []

        let hasCtrl = (rawFlags & CGEventFlags.maskControl.rawValue) != 0
        if (rawFlags & leftControlMask) != 0 { result.append(.leftControl) }
        if (rawFlags & rightControlMask) != 0 { result.append(.rightControl) }
        if hasCtrl && (rawFlags & (leftControlMask | rightControlMask)) == 0 {
            result.append(.leftControl)
        }

        let hasShift = (rawFlags & CGEventFlags.maskShift.rawValue) != 0
        if (rawFlags & leftShiftMask) != 0 { result.append(.leftShift) }
        if (rawFlags & rightShiftMask) != 0 { result.append(.rightShift) }
        if hasShift && (rawFlags & (leftShiftMask | rightShiftMask)) == 0 {
            result.append(.leftShift)
        }

        let hasOpt = (rawFlags & CGEventFlags.maskAlternate.rawValue) != 0
        if (rawFlags & leftOptionMask) != 0 { result.append(.leftOption) }
        if (rawFlags & rightOptionMask) != 0 { result.append(.rightOption) }
        if hasOpt && (rawFlags & (leftOptionMask | rightOptionMask)) == 0 {
            result.append(.leftOption)
        }

        let hasCmd = (rawFlags & CGEventFlags.maskCommand.rawValue) != 0
        if (rawFlags & leftCommandMask) != 0 { result.append(.leftCommand) }
        if (rawFlags & rightCommandMask) != 0 { result.append(.rightCommand) }
        if hasCmd && (rawFlags & (leftCommandMask | rightCommandMask)) == 0 {
            result.append(.leftCommand)
        }

        if (rawFlags & CGEventFlags.maskSecondaryFn.rawValue) != 0 {
            result.append(.fn)
        }

        return result
    }

    public static func modifiers(from event: NSEvent) -> [ModifierKey] {
        let rawFlags = event.cgEvent?.flags.rawValue ?? UInt64(event.modifierFlags.rawValue)
        var mods = modifiers(from: rawFlags)
        // Arrow/navigation/F-keys automatically carry `.maskSecondaryFn` on Apple keyboards;
        // strip implicit `.fn` when paired with non-modifier navigation/function keys unless user explicitly toggled `fn`.
        if event.type == .keyDown, let key = keyboardKey(for: CGKeyCode(event.keyCode)), Self.implicitlySetsFnFlag(key) {
            mods.removeAll { $0 == .fn }
        }
        return mods
    }

    public static func keyChord(fromKeyDown event: NSEvent) -> KeyChord? {
        guard event.type == .keyDown else { return nil }
        guard let key = keyboardKey(for: CGKeyCode(event.keyCode)) else { return nil }
        let mods = modifiers(from: event)
        return KeyChord(modifiers: mods, key: key)
    }

    public static func sortedModifiers(_ mods: [ModifierKey]) -> [ModifierKey] {
        let set = Set(mods)
        return canonicalModifierOrder.filter { set.contains($0) }
    }

    private static func implicitlySetsFnFlag(_ key: KeyboardKey) -> Bool {
        switch key {
        case .upArrow, .downArrow, .leftArrow, .rightArrow,
             .home, .end, .pageUp, .pageDown, .forwardDelete,
             .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10,
             .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20:
            return true
        default:
            return false
        }
    }
}

/// Pure testable state machine for recording both standard chords (`⌘W`) and pure modifier-only chords
/// (e.g. `左⌃+左⇧+左⌘`, `右⌃+右⇧+右⌘`, `fn`) using Peak Latch aggregation.
public struct ModifierPeakTracker: Equatable, Sendable {
    public private(set) var activeModifiers: [ModifierKey] = []
    public private(set) var peakModifiers: [ModifierKey] = []
    private var sawRegularKey: Bool = false

    public init() {}

    /// Processes a `flagsChanged` update. Returns a committed pure-modifier `KeyChord`
    /// once all held modifiers are released without any regular key having been pressed.
    public mutating func handleFlagsChanged(activeModifiers next: [ModifierKey]) -> KeyChord? {
        let ordered = KeyChordRecorderCodec.sortedModifiers(next)
        activeModifiers = ordered

        if !ordered.isEmpty {
            if !sawRegularKey {
                let merged = Set(peakModifiers).union(ordered)
                peakModifiers = KeyChordRecorderCodec.canonicalModifierOrder.filter { merged.contains($0) }
            }
            return nil
        }

        // All modifiers released
        defer {
            peakModifiers = []
            sawRegularKey = false
        }
        if !sawRegularKey, !peakModifiers.isEmpty {
            return KeyChord(modifiers: peakModifiers, key: nil)
        }
        return nil
    }

    /// Processes a regular `keyDown` event and immediately returns the completed `KeyChord`.
    public mutating func handleKeyDown(key: KeyboardKey, activeModifiers mods: [ModifierKey]) -> KeyChord {
        let ordered = KeyChordRecorderCodec.sortedModifiers(mods)
        sawRegularKey = true
        peakModifiers = []
        activeModifiers = ordered
        return KeyChord(modifiers: ordered, key: key)
    }

    public mutating func reset() {
        activeModifiers = []
        peakModifiers = []
        sawRegularKey = false
    }
}
