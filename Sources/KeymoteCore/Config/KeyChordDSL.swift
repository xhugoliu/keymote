import Foundation

public struct KeyChordParseError: Error, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

/// Bidirectional human-friendly string DSL for `KeyChord`, `ModifierKey`, and `KeyboardKey`.
/// Examples:
/// - `"lcmd+w"`, `"primary+["`, `"lctrl+lshift+lcmd"` (modifier-only), `"space"`, `"f12"`, `"kp7"`
public enum KeyChordDSL {
    public static func parseChord(_ raw: String) -> Result<KeyChord, KeyChordParseError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.init(L10n.tr("diag.chord.empty")))
        }

        let parts = trimmed.split(separator: "+", omittingEmptySubsequences: false)
        var modifiers: [ModifierKey] = []
        var key: KeyboardKey?

        for part in parts {
            let token = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                return .failure(.init(L10n.tr("diag.chord.emptySegment", raw)))
            }

            if let mod = parseModifier(token) {
                if !modifiers.contains(mod) {
                    modifiers.append(mod)
                }
                continue
            }

            if let parsedKey = parseKeyboardKey(token) {
                if let existing = key {
                    return .failure(.init(L10n.tr("diag.chord.multipleKeys", raw, formatKey(existing), formatKey(parsedKey))))
                }
                key = parsedKey
                continue
            }

            return .failure(.init(L10n.tr("diag.chord.unknownToken", token, raw)))
        }

        if modifiers.isEmpty && key == nil {
            return .failure(.init(L10n.tr("diag.chord.noValidKeys", raw)))
        }
        return .success(KeyChord(modifiers: modifiers, key: key))
    }

    public static func formatChord(_ chord: KeyChord) -> String {
        var tokens = chord.modifiers.map(formatModifier)
        if let key = chord.key {
            tokens.append(formatKey(key))
        }
        return tokens.joined(separator: "+")
    }

    public static func parseModifier(_ raw: String) -> ModifierKey? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "lctrl", "leftcontrol", "leftctrl", "ctrl", "control":
            return .leftControl
        case "rctrl", "rightcontrol", "rightctrl":
            return .rightControl
        case "lshift", "leftshift", "shift":
            return .leftShift
        case "rshift", "rightshift":
            return .rightShift
        case "lopt", "lalt", "leftoption", "leftopt", "leftalt", "opt", "option", "alt":
            return .leftOption
        case "ropt", "ralt", "rightoption", "rightopt", "rightalt":
            return .rightOption
        case "lcmd", "lmeta", "lsuper", "leftcommand", "leftcmd", "cmd", "command", "meta", "super", "primary":
            return .leftCommand
        case "rcmd", "rmeta", "rsuper", "rightcommand", "rightcmd":
            return .rightCommand
        case "fn":
            return .fn
        default:
            return nil
        }
    }

    public static func formatModifier(_ mod: ModifierKey) -> String {
        switch mod {
        case .leftControl: return "lctrl"
        case .rightControl: return "rctrl"
        case .leftShift: return "lshift"
        case .rightShift: return "rshift"
        case .leftOption: return "lopt"
        case .rightOption: return "ropt"
        case .leftCommand: return "lcmd"
        case .rightCommand: return "rcmd"
        case .fn: return "fn"
        }
    }

    public static func parseKeyboardKey(_ raw: String) -> KeyboardKey? {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = KeyboardKey(rawValue: token) {
            return exact
        }
        let lower = token.lowercased()
        switch lower {
        // Letters
        case "a": return .a
        case "b": return .b
        case "c": return .c
        case "d": return .d
        case "e": return .e
        case "f": return .f
        case "g": return .g
        case "h": return .h
        case "i": return .i
        case "j": return .j
        case "k": return .k
        case "l": return .l
        case "m": return .m
        case "n": return .n
        case "o": return .o
        case "p": return .p
        case "q": return .q
        case "r": return .r
        case "s": return .s
        case "t": return .t
        case "u": return .u
        case "v": return .v
        case "w": return .w
        case "x": return .x
        case "y": return .y
        case "z": return .z

        // Top-row digits
        case "0", "digit0": return .digit0
        case "1", "digit1": return .digit1
        case "2", "digit2": return .digit2
        case "3", "digit3": return .digit3
        case "4", "digit4": return .digit4
        case "5", "digit5": return .digit5
        case "6", "digit6": return .digit6
        case "7", "digit7": return .digit7
        case "8", "digit8": return .digit8
        case "9", "digit9": return .digit9

        // Navigation & editing
        case "return", "enter": return .return
        case "escape", "esc": return .escape
        case "tab": return .tab
        case "space": return .space
        case "delete", "backspace": return .delete
        case "forwarddelete", "del": return .forwardDelete
        case "up", "uparrow": return .upArrow
        case "down", "downarrow": return .downArrow
        case "left", "leftarrow": return .leftArrow
        case "right", "rightarrow": return .rightArrow
        case "home": return .home
        case "end": return .end
        case "pageup", "pgup": return .pageUp
        case "pagedown", "pgdn": return .pageDown

        // Punctuation (excluding '+' which is reserved as chord separator)
        case "leftbracket", "[": return .leftBracket
        case "rightbracket", "]": return .rightBracket
        case "minus", "-": return .minus
        case "equal", "equals", "=": return .equal
        case "comma", ",": return .comma
        case "period", "dot", ".": return .period
        case "slash", "/": return .slash
        case "backslash", "\\": return .backslash
        case "semicolon", ";": return .semicolon
        case "quote", "'": return .quote
        case "grave", "backtick", "`": return .grave

        // Function keys
        case "f1": return .f1
        case "f2": return .f2
        case "f3": return .f3
        case "f4": return .f4
        case "f5": return .f5
        case "f6": return .f6
        case "f7": return .f7
        case "f8": return .f8
        case "f9": return .f9
        case "f10": return .f10
        case "f11": return .f11
        case "f12": return .f12
        case "f13": return .f13
        case "f14": return .f14
        case "f15": return .f15
        case "f16": return .f16
        case "f17": return .f17
        case "f18": return .f18
        case "f19": return .f19
        case "f20": return .f20

        // Hardware Keypad
        case "kp0", "keypad0": return .keypad0
        case "kp1", "keypad1": return .keypad1
        case "kp2", "keypad2": return .keypad2
        case "kp3", "keypad3": return .keypad3
        case "kp4", "keypad4": return .keypad4
        case "kp5", "keypad5": return .keypad5
        case "kp6", "keypad6": return .keypad6
        case "kp7", "keypad7": return .keypad7
        case "kp8", "keypad8": return .keypad8
        case "kp9", "keypad9": return .keypad9
        case "kpdecimal", "keypaddecimal", "kp.": return .keypadDecimal
        case "kpplus", "keypadplus": return .keypadPlus
        case "kpminus", "keypadminus": return .keypadMinus
        case "kpmultiply", "keypadmultiply": return .keypadMultiply
        case "kpdivide", "keypaddivide": return .keypadDivide
        case "kpequals", "keypadequals": return .keypadEquals
        case "kpclear", "keypadclear": return .keypadClear
        case "kpenter", "keypadenter": return .keypadEnter

        default:
            return nil
        }
    }

    public static func formatKey(_ key: KeyboardKey) -> String {
        switch key {
        case .digit0: return "0"
        case .digit1: return "1"
        case .digit2: return "2"
        case .digit3: return "3"
        case .digit4: return "4"
        case .digit5: return "5"
        case .digit6: return "6"
        case .digit7: return "7"
        case .digit8: return "8"
        case .digit9: return "9"
        case .upArrow: return "up"
        case .downArrow: return "down"
        case .leftArrow: return "left"
        case .rightArrow: return "right"
        case .keypad0: return "kp0"
        case .keypad1: return "kp1"
        case .keypad2: return "kp2"
        case .keypad3: return "kp3"
        case .keypad4: return "kp4"
        case .keypad5: return "kp5"
        case .keypad6: return "kp6"
        case .keypad7: return "kp7"
        case .keypad8: return "kp8"
        case .keypad9: return "kp9"
        case .keypadDecimal: return "kpDecimal"
        case .keypadPlus: return "kpPlus"
        case .keypadMinus: return "kpMinus"
        case .keypadMultiply: return "kpMultiply"
        case .keypadDivide: return "kpDivide"
        case .keypadEquals: return "kpEquals"
        case .keypadClear: return "kpClear"
        case .keypadEnter: return "kpEnter"
        default:
            return key.rawValue
        }
    }
}
