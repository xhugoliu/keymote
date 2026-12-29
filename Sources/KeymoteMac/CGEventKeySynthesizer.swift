import AppKit
import CoreGraphics
import Foundation
import KeymoteCore

/// Synthesizes macOS keyboard chords (including exact Left/Right modifier-only chords via `flagsChanged`),
/// multi-click-aware mouse clicks, discrete scroll steps, and system media keys.
public final class CGEventKeySynthesizer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "keymote.cgevent.synth", qos: .userInteractive)
    private let eventSource: CGEventSource?

    // Held-state tracking for guaranteed cleanup on disconnect / sleep / quit
    private var activeHeldChord: KeyChord?
    private var isAppSwitcherActive: Bool = false

    // Native multi-click tracking (so rapid OK taps synthesize real macOS double/triple clicks)
    private var lastClickTimeNs: UInt64 = 0
    private var lastClickButton: MouseButton?
    private var lastClickPoint: CGPoint = .zero
    private var clickCount: Int64 = 0

    // macOS device-dependent modifier flags from <IOKit/hidsystem/IOLLEvent.h>
    private static let nonCoalescedMask: UInt64 = 0x0000_0100

    public init() {
        self.eventSource = CGEventSource(stateID: .hidSystemState)
    }

    // MARK: - Key Chords (supports Left/Right modifier-only chords like WeType)

    public func tapChord(_ chord: KeyChord, count: Int = 1, interTapDelayMs: Int = 60) {
        let taps = max(1, count)
        queue.async { [weak self] in
            guard let self else { return }
            for idx in 0..<taps {
                self.performTapChordSync(chord)
                if idx + 1 < taps && interTapDelayMs > 0 {
                    usleep(useconds_t(interTapDelayMs * 1000))
                }
            }
        }
    }

    /// Waits for previously enqueued HID synthesis work on the serial queue to complete
    /// (used by `ActionExecutor`'s macro runner to keep inter-step delays exact).
    public func flush() {
        queue.sync {}
    }

    public func beginHoldChord(_ chord: KeyChord) {
        queue.async { [weak self] in
            guard let self else { return }
            if let existing = self.activeHeldChord {
                self.releaseChordSync(existing)
                self.activeHeldChord = nil
            }
            self.pressChordSync(chord)
            self.activeHeldChord = chord
        }
    }

    public func endHoldChord(_ chord: KeyChord) {
        queue.async { [weak self] in
            guard let self else { return }
            let toRelease = self.activeHeldChord ?? chord
            self.releaseChordSync(toRelease)
            if self.activeHeldChord == chord || self.activeHeldChord == toRelease {
                self.activeHeldChord = nil
            }
        }
    }

    public func releaseAllHeld() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.isAppSwitcherActive {
                self.cancelAppSwitcherSync()
            }
            if let held = self.activeHeldChord {
                self.releaseChordSync(held)
                self.activeHeldChord = nil
            }
        }
    }

    // MARK: - Interactive Native macOS ⌘Tab App Switcher Session

    /// Holds Left ⌘ and taps Tab once to open macOS's native ⌘Tab Application Switcher bar.
    public func beginAppSwitcher() {
        queue.async { [weak self] in
            guard let self else { return }
            if let existing = self.activeHeldChord {
                self.releaseChordSync(existing)
                self.activeHeldChord = nil
            }
            if self.isAppSwitcherActive {
                self.cancelAppSwitcherSync()
            }
            let cmdFlags = Self.cgEventFlags(for: [.leftCommand])
            self.postFlagsChanged(virtualKey: Self.virtualKey(for: .leftCommand), activeModifiers: [.leftCommand])
            usleep(8_000)
            if let tabVK = Self.virtualKey(for: .tab) {
                self.postKeyPressWithFlagsSync(virtualKey: tabVK, flags: cmdFlags, dwellUs: 12_000)
            }
            self.isAppSwitcherActive = true
        }
    }

    /// Steps selection forward (`Tab`) or backward (`←`) inside an active native ⌘Tab session while keeping ⌘ held.
    public func stepAppSwitcher(forward: Bool) {
        queue.async { [weak self] in
            guard let self, self.isAppSwitcherActive else { return }
            let cmdFlags = Self.cgEventFlags(for: [.leftCommand])
            let key: KeyboardKey = forward ? .tab : .leftArrow
            guard let vk = Self.virtualKey(for: key) else { return }
            self.postKeyPressWithFlagsSync(virtualKey: vk, flags: cmdFlags, dwellUs: 10_000)
        }
    }

    /// Sends `⌘H` while the native ⌘Tab switcher is open to hide the currently highlighted app without closing the bar.
    public func hideSelectedAppInSwitcher() {
        queue.async { [weak self] in
            guard let self, self.isAppSwitcherActive else { return }
            let cmdFlags = Self.cgEventFlags(for: [.leftCommand])
            guard let vk = Self.virtualKey(for: .h) else { return }
            self.postKeyPressWithFlagsSync(virtualKey: vk, flags: cmdFlags, dwellUs: 10_000)
        }
    }

    /// Releases Left ⌘ to confirm and switch to the highlighted app.
    public func commitAppSwitcher() {
        queue.async { [weak self] in
            guard let self, self.isAppSwitcherActive else { return }
            self.isAppSwitcherActive = false
            self.postFlagsChanged(virtualKey: Self.virtualKey(for: .leftCommand), activeModifiers: [])
        }
    }

    /// Sends `Esc` and releases Left ⌘ to dismiss the native ⌘Tab bar without switching apps.
    public func cancelAppSwitcher() {
        queue.async { [weak self] in
            guard let self else { return }
            self.cancelAppSwitcherSync()
        }
    }

    // MARK: - Mouse Click (multi-click aware)

    public func clickMouse(_ button: MouseButton) {
        queue.async { [weak self] in
            guard let self else { return }
            let nowNs = MonotonicClock.nowNanoseconds()
            let point = CGEvent(source: nil)?.location ?? .zero
            let doubleClickThresholdNs: UInt64 = 450_000_000

            let dist = hypot(point.x - self.lastClickPoint.x, point.y - self.lastClickPoint.y)
            if self.lastClickButton == button,
               nowNs >= self.lastClickTimeNs,
               (nowNs - self.lastClickTimeNs) <= doubleClickThresholdNs,
               dist <= 6.0 {
                self.clickCount = min(self.clickCount + 1, 3)
            } else {
                self.clickCount = 1
            }

            self.lastClickTimeNs = nowNs
            self.lastClickButton = button
            self.lastClickPoint = point

            let (downType, upType, cgButton): (CGEventType, CGEventType, CGMouseButton) = switch button {
            case .left: (.leftMouseDown, .leftMouseUp, .left)
            case .right: (.rightMouseDown, .rightMouseUp, .right)
            case .middle: (.otherMouseDown, .otherMouseUp, .center)
            }

            if let down = CGEvent(mouseEventSource: self.eventSource, mouseType: downType, mouseCursorPosition: point, mouseButton: cgButton) {
                down.setIntegerValueField(.mouseEventClickState, value: self.clickCount)
                down.post(tap: .cghidEventTap)
            }
            if let up = CGEvent(mouseEventSource: self.eventSource, mouseType: upType, mouseCursorPosition: point, mouseButton: cgButton) {
                up.setIntegerValueField(.mouseEventClickState, value: self.clickCount)
                up.post(tap: .cghidEventTap)
            }
        }
    }

    /// Computes cubic ease-out waypoints from `start` to `end` for smooth Grid Pointer gliding.
    /// Short hops (< 4 pt) land directly; longer jumps scale adaptively between 8 and 18 frames (~60–135 ms).
    public static func smoothGlideWaypoints(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let dist = hypot(dx, dy)
        guard dist >= 4.0 else { return [end] }

        let steps = min(18, max(8, Int((dist / 75.0).rounded()) + 6))
        var points: [CGPoint] = []
        points.reserveCapacity(steps)
        for step in 1...steps {
            if step == steps {
                points.append(end)
            } else {
                let t = Double(step) / Double(steps)
                let eased = 1.0 - pow(1.0 - t, 3.0)
                points.append(CGPoint(x: start.x + dx * eased, y: start.y + dy * eased))
            }
        }
        return points
    }

    /// Executes a Grid Pointer terminal action at exact global Quartz screen coordinates,
    /// gliding the pointer smoothly from its current location to the target before clicking.
    public func performGridAction(at point: CGPoint, action: GridClickAction, dragStart: CGPoint? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            switch action {
            case .moveOnly:
                self.smoothMoveMouseSync(to: point)

            case .left:
                self.smoothMoveMouseSync(to: point)
                usleep(10_000)
                self.postSingleClickSync(button: .left, at: point, clickState: 1)

            case .right:
                self.smoothMoveMouseSync(to: point)
                usleep(10_000)
                self.postSingleClickSync(button: .right, at: point, clickState: 1)

            case .doubleLeft:
                self.smoothMoveMouseSync(to: point)
                usleep(10_000)
                self.postSingleClickSync(button: .left, at: point, clickState: 1)
                usleep(28_000)
                self.postSingleClickSync(button: .left, at: point, clickState: 2)

            case .drag:
                let start = dragStart ?? (CGEvent(source: nil)?.location ?? point)
                self.smoothMoveMouseSync(to: start)
                usleep(12_000)
                if let down = CGEvent(mouseEventSource: self.eventSource, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left) {
                    down.setIntegerValueField(.mouseEventClickState, value: 1)
                    down.post(tap: .cghidEventTap)
                }
                usleep(24_000)

                // Interpolate intermediate `.leftMouseDragged` frames so macOS window bars,
                // text selections, and drag-and-drop targets engage reliably.
                let dragPoints = Self.smoothGlideWaypoints(from: start, to: point)
                var prev = start
                for cur in dragPoints {
                    if let drag = CGEvent(mouseEventSource: self.eventSource, mouseType: .leftMouseDragged, mouseCursorPosition: cur, mouseButton: .left) {
                        drag.setDoubleValueField(.mouseEventDeltaX, value: cur.x - prev.x)
                        drag.setDoubleValueField(.mouseEventDeltaY, value: cur.y - prev.y)
                        drag.post(tap: .cghidEventTap)
                    }
                    prev = cur
                    usleep(8_000)
                }

                usleep(16_000)
                if let up = CGEvent(mouseEventSource: self.eventSource, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
                    up.setIntegerValueField(.mouseEventClickState, value: 1)
                    up.post(tap: .cghidEventTap)
                }
            }
        }
    }

    private func smoothMoveMouseSync(to point: CGPoint) {
        let start = CGEvent(source: nil)?.location ?? point
        let waypoints = Self.smoothGlideWaypoints(from: start, to: point)
        var prev = start
        for (idx, cur) in waypoints.enumerated() {
            if let move = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: cur, mouseButton: .left) {
                move.setDoubleValueField(.mouseEventDeltaX, value: cur.x - prev.x)
                move.setDoubleValueField(.mouseEventDeltaY, value: cur.y - prev.y)
                move.post(tap: .cghidEventTap)
            }
            prev = cur
            if idx + 1 < waypoints.count {
                usleep(7_500)
            }
        }
    }

    private func postSingleClickSync(button: MouseButton, at point: CGPoint, clickState: Int64) {
        let (downType, upType, cgButton): (CGEventType, CGEventType, CGMouseButton) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp, .left)
        case .right: (.rightMouseDown, .rightMouseUp, .right)
        case .middle: (.otherMouseDown, .otherMouseUp, .center)
        }
        if let down = CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: point, mouseButton: cgButton) {
            down.setIntegerValueField(.mouseEventClickState, value: clickState)
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: point, mouseButton: cgButton) {
            up.setIntegerValueField(.mouseEventClickState, value: clickState)
            up.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Discrete Scroll Step

    public func scrollStep(direction: ScrollDirection, pixels: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            let amount = Int32(max(1, abs(pixels)))
            let (dy, dx): (Int32, Int32) = switch direction {
            case .up: (amount, 0)
            case .down: (-amount, 0)
            case .left: (0, amount)
            case .right: (0, -amount)
            }
            guard let event = CGEvent(
                scrollWheelEvent2Source: self.eventSource,
                units: .pixel,
                wheelCount: 2,
                wheel1: dy,
                wheel2: dx,
                wheel3: 0
            ) else { return }
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(dy / 10))
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx / 10))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy) / 10.0)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx) / 10.0)
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.began.rawValue))
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
            event.post(tap: .cgSessionEventTap)

            if let endEvent = CGEvent(
                scrollWheelEvent2Source: self.eventSource,
                units: .pixel,
                wheelCount: 2,
                wheel1: 0,
                wheel2: 0,
                wheel3: 0
            ) {
                endEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                endEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.ended.rawValue))
                endEvent.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
                endEvent.post(tap: .cgSessionEventTap)
            }
        }
    }

    // MARK: - System Media Keys

    public func sendMediaKey(_ mediaKey: MediaKey) {
        // On macOS, Apple keyboards and rcd/MediaRemote route short taps of
        // NX_KEYTYPE_FAST (19) and NX_KEYTYPE_REWIND (20) to Next/Previous Track
        // (legacy NX_KEYTYPE_NEXT 17 / NX_KEYTYPE_PREVIOUS 18 are ignored by many apps).
        let nxKeyType: Int = switch mediaKey {
        case .volumeUp: 0        // NX_KEYTYPE_SOUND_UP
        case .volumeDown: 1      // NX_KEYTYPE_SOUND_DOWN
        case .brightnessUp: 2    // NX_KEYTYPE_BRIGHTNESS_UP
        case .brightnessDown: 3  // NX_KEYTYPE_BRIGHTNESS_DOWN
        case .mute: 7            // NX_KEYTYPE_MUTE
        case .playPause: 16      // NX_KEYTYPE_PLAY
        case .nextTrack: 19      // NX_KEYTYPE_FAST (macOS F9 Next Track)
        case .previousTrack: 20  // NX_KEYTYPE_REWIND (macOS F7 Previous Track)
        }

        queue.async {
            Self.postSystemDefinedKey(keyType: nxKeyType, isDown: true)
            usleep(12_000)
            Self.postSystemDefinedKey(keyType: nxKeyType, isDown: false)
        }
    }

    // MARK: - Low-level Chord Helpers (always on `queue`)

    private func performTapChordSync(_ chord: KeyChord) {
        pressChordSync(chord)
        // Brief dwell so input-method CGEventTaps (e.g., WeType modifier-only hotkeys) see the complete chord.
        usleep(chord.isModifierOnly ? 30_000 : 12_000)
        releaseChordSync(chord)
    }

    private func pressChordSync(_ chord: KeyChord) {
        var activeModifiers: [ModifierKey] = []
        for mod in chord.modifiers {
            activeModifiers.append(mod)
            postFlagsChanged(virtualKey: Self.virtualKey(for: mod), activeModifiers: activeModifiers)
            usleep(3_000)
        }

        if let key = chord.key, let vk = Self.virtualKey(for: key) {
            if let down = CGEvent(keyboardEventSource: eventSource, virtualKey: vk, keyDown: true) {
                down.flags = Self.cgEventFlags(for: activeModifiers)
                down.post(tap: .cghidEventTap)
            }
        }
    }

    private func releaseChordSync(_ chord: KeyChord) {
        var activeModifiers = chord.modifiers

        if let key = chord.key, let vk = Self.virtualKey(for: key) {
            if let up = CGEvent(keyboardEventSource: eventSource, virtualKey: vk, keyDown: false) {
                up.flags = Self.cgEventFlags(for: activeModifiers)
                up.post(tap: .cghidEventTap)
            }
            usleep(3_000)
        }

        for mod in chord.modifiers.reversed() {
            if let idx = activeModifiers.lastIndex(of: mod) {
                activeModifiers.remove(at: idx)
            }
            postFlagsChanged(virtualKey: Self.virtualKey(for: mod), activeModifiers: activeModifiers)
            usleep(3_000)
        }
    }

    private func postFlagsChanged(virtualKey: CGKeyCode, activeModifiers: [ModifierKey]) {
        guard let event = CGEvent(keyboardEventSource: eventSource, virtualKey: virtualKey, keyDown: true) else {
            return
        }
        event.type = .flagsChanged
        event.flags = Self.cgEventFlags(for: activeModifiers)
        event.post(tap: .cghidEventTap)
    }

    private func postKeyPressWithFlagsSync(virtualKey: CGKeyCode, flags: CGEventFlags, dwellUs: useconds_t) {
        if let down = CGEvent(keyboardEventSource: eventSource, virtualKey: virtualKey, keyDown: true) {
            down.flags = flags
            down.post(tap: .cghidEventTap)
        }
        usleep(dwellUs)
        if let up = CGEvent(keyboardEventSource: eventSource, virtualKey: virtualKey, keyDown: false) {
            up.flags = flags
            up.post(tap: .cghidEventTap)
        }
    }

    private func cancelAppSwitcherSync() {
        guard isAppSwitcherActive else { return }
        isAppSwitcherActive = false
        let cmdFlags = Self.cgEventFlags(for: [.leftCommand])
        if let escVK = Self.virtualKey(for: .escape) {
            postKeyPressWithFlagsSync(virtualKey: escVK, flags: cmdFlags, dwellUs: 12_000)
            usleep(8_000)
        }
        postFlagsChanged(virtualKey: Self.virtualKey(for: .leftCommand), activeModifiers: [])
    }

    private static func postSystemDefinedKey(keyType: Int, isDown: Bool) {
        let stateFlags = isDown ? 0xA00 : 0xB00
        let data1 = (keyType << 16) | stateFlags
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(stateFlags))
        guard let nsEvent = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ) else { return }
        nsEvent.cgEvent?.post(tap: .cghidEventTap)
    }

    // MARK: - Keycode & Modifier Mask Tables

    public static func cgEventFlags(for modifiers: [ModifierKey]) -> CGEventFlags {
        var raw: UInt64 = nonCoalescedMask
        for mod in modifiers {
            switch mod {
            case .leftControl:
                raw |= CGEventFlags.maskControl.rawValue | 0x0000_0001 // NX_DEVICELCTLKEYMASK
            case .rightControl:
                raw |= CGEventFlags.maskControl.rawValue | 0x0000_2000 // NX_DEVICERCTLKEYMASK
            case .leftShift:
                raw |= CGEventFlags.maskShift.rawValue | 0x0000_0002   // NX_DEVICELSHIFTKEYMASK
            case .rightShift:
                raw |= CGEventFlags.maskShift.rawValue | 0x0000_0004   // NX_DEVICERSHIFTKEYMASK
            case .leftOption:
                raw |= CGEventFlags.maskAlternate.rawValue | 0x0000_0020 // NX_DEVICELALTKEYMASK
            case .rightOption:
                raw |= CGEventFlags.maskAlternate.rawValue | 0x0000_0040 // NX_DEVICERALTKEYMASK
            case .leftCommand:
                raw |= CGEventFlags.maskCommand.rawValue | 0x0000_0008 // NX_DEVICELCMDKEYMASK
            case .rightCommand:
                raw |= CGEventFlags.maskCommand.rawValue | 0x0000_0010 // NX_DEVICERCMDKEYMASK
            case .fn:
                raw |= CGEventFlags.maskSecondaryFn.rawValue
            }
        }
        return CGEventFlags(rawValue: raw)
    }

    public static func virtualKey(for modifier: ModifierKey) -> CGKeyCode {
        switch modifier {
        case .leftCommand: return 0x37
        case .rightCommand: return 0x36
        case .leftShift: return 0x38
        case .rightShift: return 0x3C
        case .leftOption: return 0x3A
        case .rightOption: return 0x3D
        case .leftControl: return 0x3B
        case .rightControl: return 0x3E
        case .fn: return 0x3F
        }
    }

    public static func virtualKey(for key: KeyboardKey) -> CGKeyCode? {
        switch key {
        case .a: return 0x00
        case .s: return 0x01
        case .d: return 0x02
        case .f: return 0x03
        case .h: return 0x04
        case .g: return 0x05
        case .z: return 0x06
        case .x: return 0x07
        case .c: return 0x08
        case .v: return 0x09
        case .b: return 0x0B
        case .q: return 0x0C
        case .w: return 0x0D
        case .e: return 0x0E
        case .r: return 0x0F
        case .y: return 0x10
        case .t: return 0x11
        case .digit1: return 0x12
        case .digit2: return 0x13
        case .digit3: return 0x14
        case .digit4: return 0x15
        case .digit6: return 0x16
        case .digit5: return 0x17
        case .equal: return 0x18
        case .digit9: return 0x19
        case .digit7: return 0x1A
        case .minus: return 0x1B
        case .digit8: return 0x1C
        case .digit0: return 0x1D
        case .rightBracket: return 0x1E
        case .o: return 0x1F
        case .u: return 0x20
        case .leftBracket: return 0x21
        case .i: return 0x22
        case .p: return 0x23
        case .return: return 0x24
        case .l: return 0x25
        case .j: return 0x26
        case .quote: return 0x27
        case .k: return 0x28
        case .semicolon: return 0x29
        case .backslash: return 0x2A
        case .comma: return 0x2B
        case .slash: return 0x2C
        case .n: return 0x2D
        case .m: return 0x2E
        case .period: return 0x2F
        case .tab: return 0x30
        case .space: return 0x31
        case .grave: return 0x32
        case .delete: return 0x33
        case .escape: return 0x35
        case .f1: return 0x7A
        case .f2: return 0x78
        case .f3: return 0x63
        case .f4: return 0x76
        case .f5: return 0x60
        case .f6: return 0x61
        case .f7: return 0x62
        case .f8: return 0x64
        case .f9: return 0x65
        case .f10: return 0x6D
        case .f11: return 0x67
        case .f12: return 0x6F
        case .f13: return 0x69
        case .f14: return 0x6B
        case .f15: return 0x71
        case .f16: return 0x6A
        case .f17: return 0x40
        case .f18: return 0x4F
        case .f19: return 0x50
        case .f20: return 0x5A
        // macOS HIToolbox kVK_ANSI_Keypad* constants
        case .keypadDecimal: return 0x41
        case .keypadMultiply: return 0x43
        case .keypadPlus: return 0x45
        case .keypadClear: return 0x47
        case .keypadDivide: return 0x4B
        case .keypadEnter: return 0x4C
        case .keypadMinus: return 0x4E
        case .keypadEquals: return 0x51
        case .keypad0: return 0x52
        case .keypad1: return 0x53
        case .keypad2: return 0x54
        case .keypad3: return 0x55
        case .keypad4: return 0x56
        case .keypad5: return 0x57
        case .keypad6: return 0x58
        case .keypad7: return 0x59
        case .keypad8: return 0x5B
        case .keypad9: return 0x5C
        case .home: return 0x73
        case .pageUp: return 0x74
        case .forwardDelete: return 0x75
        case .end: return 0x77
        case .pageDown: return 0x79
        case .leftArrow: return 0x7B
        case .rightArrow: return 0x7C
        case .downArrow: return 0x7D
        case .upArrow: return 0x7E
        }
    }
}
