import Foundation

/// Generates the companion JSON Schema (`keymote.schema.json`) so editors (VS Code / Cursor / Zed)
/// provide out-of-the-box autocomplete, hover docs, and live validation for `config.jsonc`.
public enum ProfileJSONSchema {
    public static func generateJSON() -> String {
        let rc003Keys = RC003HardwareSpec.descriptors.map(\.key.rawValue)
        let mouseButtons = ["left", "right", "middle"]
        let directions = ["up", "down", "left", "right"]
        let mediaKeys = [
            "volumeUp", "volumeDown", "mute", "brightnessUp", "brightnessDown",
            "playPause", "nextTrack", "previousTrack",
        ]
        let simpleOSActions = [
            "missionControl", "showDesktop", "appExpose", "launchpad",
            "screenshotToolbar", "switchInputSource", "cycleVoiceMicSource",
        ]
        let gridActions = GridClickAction.allCases.map(\.rawValue)
        let dockPositions = ["bottom", "top", "left", "right"]
        let modifierTokens = [
            "lctrl", "rctrl", "lshift", "rshift", "lopt", "ropt", "lcmd", "rcmd", "fn",
            "ctrl", "shift", "opt", "alt", "cmd", "primary",
        ]

        let schema: [String: Any] = [
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "$id": "https://keymote.local/schema/v1/keymote.schema.json",
            "title": "Keymote Configuration (v1)",
            "description": "External declarative JSONC configuration for Keymote (supports comments & trailing commas; extends builtin:default by default).",
            "type": "object",
            "additionalProperties": false,
            "properties": [
                "$schema": ["type": "string", "description": "Path to JSON Schema for editor autocomplete and validation."],
                "schemaVersion": [
                    "type": "integer",
                    "const": KeymoteProfile.currentSchemaVersion,
                    "default": KeymoteProfile.currentSchemaVersion,
                    "description": "Configuration schema version (currently fixed at 1).",
                ],
                "extends": [
                    "type": "string",
                    "enum": ["builtin:default", "none"],
                    "default": "builtin:default",
                    "description": "Use builtin:default to incrementally override built-in presets, or none to define all layers from scratch.",
                ],
                "baseLayer": [
                    "type": "string",
                    "default": "window",
                    "description": "Default base layer ID (window for builtin:default; base for extends: none).",
                ],
                "layerOrder": [
                    "type": "array",
                    "items": ["type": "string"],
                    "default": ["window", "tab", "media"],
                    "description": "Ordered cycle layers rotated by Power single tap; omitted layers act as on-demand (app/transient) layers.",
                ],
                "timing": ["$ref": "#/$defs/TimingConfig"],
                "motion": ["$ref": "#/$defs/MotionConfig"],
                "hud": ["$ref": "#/$defs/HUDConfig"],
                "templates": [
                    "type": "object",
                    "description": "Declarative shared key templates statically expanded by layers via useTemplates.",
                    "additionalProperties": ["$ref": "#/$defs/BindingsMap"],
                ],
                "layers": [
                    "type": "object",
                    "description": "Layer definitions and incremental patches; set a built-in layer to null to remove it (baseLayer cannot be removed).",
                    "additionalProperties": [
                        "oneOf": [
                            ["type": "null"],
                            ["$ref": "#/$defs/LayerPatch"],
                        ],
                    ],
                ],
                "appRulesMode": [
                    "type": "string",
                    "enum": ["replace", "prepend", "append"],
                    "default": "replace",
                    "description": "How appRules merges with built-in browser/media rules (replace overrides all; [] disables auto-switching; prepend/append merges before/after).",
                ],
                "appRules": [
                    "type": "array",
                    "description": "One-shot frontmost-app auto-switch rules (first match wins; entering a matching app switches once, unmatched apps keep your current layer).",
                    "items": [
                        "type": "object",
                        "required": ["bundleIDs", "layer"],
                        "additionalProperties": false,
                        "properties": [
                            "bundleIDs": [
                                "type": "array",
                                "minItems": 1,
                                "items": ["type": "string"],
                                "description": "List of macOS application Bundle IDs (e.g. com.apple.Safari).",
                            ],
                            "layer": [
                                "type": "string",
                                "description": "Target layer ID activated when a listed app becomes frontmost.",
                            ],
                        ],
                    ],
                ],
                "toolFallbackKeys": [
                    "type": "object",
                    "description": "Physical keys that fall back to base-layer bindings while an interactive tool is active.",
                    "additionalProperties": [
                        "type": "array",
                        "items": ["$ref": "#/$defs/KeyID"],
                    ],
                ],
                "voice": ["$ref": "#/$defs/VoiceTimingConfig"],
                "tools": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "gridPointer": ["$ref": "#/$defs/GridPointerToolConfig"],
                        "virtualKeyboard": ["$ref": "#/$defs/VirtualKeyboardToolConfig"],
                        "toolPalette": ["$ref": "#/$defs/ToolPaletteToolConfig"],
                        "appSwitcher": ["$ref": "#/$defs/AppSwitcherToolConfig"],
                    ],
                ],
            ],
            "$defs": [
                "KeyID": [
                    "type": "string",
                    "anyOf": [
                        ["enum": rc003Keys],
                        ["type": "string"],
                    ],
                    "description": "Physical key ID (RC003 13 keys: power/voice/up/down/left/right/ok/back/home/menu/volUp/volDown/tv).",
                ],
                "HUDConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "description": "Floating HUD status pill placement settings.",
                    "properties": [
                        "pillPosition": [
                            "type": "string",
                            "enum": ["top", "bottom", "left", "right", "center"],
                            "default": "bottom",
                            "description": "Status pill alignment: top / bottom (default) / left / right / center.",
                        ],
                    ],
                ],
                "TimingConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "holdMs": ["type": "integer", "minimum": 1, "default": 240],
                        "doubleTapWindowMs": ["type": "integer", "minimum": 1, "default": 230],
                        "repeatDelayMs": ["type": "integer", "minimum": 1, "default": 220],
                        "repeatIntervalMs": ["type": "integer", "minimum": 1, "default": 65],
                        "transientTimeoutMs": ["type": "integer", "minimum": 1, "default": 1500],
                        "prefixHintDelayMs": ["type": "integer", "minimum": 0, "default": 180],
                        "overlayIdleTimeoutMs": ["type": "integer", "minimum": 0, "default": 30000, "description": "Overlay idle auto-dismiss timeout in milliseconds (0 disables auto-dismiss)."],
                    ],
                ],
                "PointerSpeedProfile": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "initialNudgePt": ["type": "number", "minimum": 0, "default": 4.0],
                        "startSpeedPtPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 220.0],
                        "maxSpeedPtPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 1200.0],
                        "rampDurationSec": ["type": "number", "exclusiveMinimum": 0, "default": 0.5],
                        "accelerationExponent": ["type": "number", "exclusiveMinimum": 0, "default": 1.5],
                    ],
                ],
                "ScrollSpeedProfile": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "initialNudgePx": ["type": "number", "minimum": 0, "default": 16.0],
                        "startSpeedPxPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 320.0],
                        "maxSpeedPxPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 1100.0],
                        "rampDurationSec": ["type": "number", "exclusiveMinimum": 0, "default": 0.45],
                        "accelerationExponent": ["type": "number", "exclusiveMinimum": 0, "default": 1.2],
                        "invertDirection": ["type": "boolean", "default": false],
                    ],
                ],
                "MotionConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "pointer": ["$ref": "#/$defs/PointerSpeedProfile"],
                        "scroll": ["$ref": "#/$defs/ScrollSpeedProfile"],
                    ],
                ],
                "VoiceTimingConfig": [
                    "type": "object",
                    "description": "Static voice session timing and fallback policy (runtime mic source, routing mode, and gain are managed in the menu bar).",
                    "additionalProperties": false,
                    "properties": [
                        "fallbackToSystemWhenUnavailable": ["type": "boolean", "default": true],
                        "commitGraceMs": ["type": "integer", "minimum": 0, "default": 250],
                        "drainTimeoutMs": ["type": "integer", "minimum": 50, "default": 350],
                        "preRollMaxMs": ["type": "integer", "minimum": 200, "default": 1500],
                    ],
                ],
                "LayerPatch": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "name": ["type": "string", "description": "Layer display name."],
                        "icon": ["type": ["string", "null"], "description": "Optional SF Symbol name for this layer (null uses built-in default)."],
                        "accentHex": ["type": ["string", "null"], "description": "Optional hex accent color."],
                        "replace": ["type": "boolean", "default": false, "description": "When true, discards inherited base bindings before merging."],
                        "useTemplates": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Ordered list of shared template names to apply.",
                        ],
                        "bindings": ["$ref": "#/$defs/BindingsMap"],
                    ],
                ],
                "BindingsMap": [
                    "type": "object",
                    "description": "Key bindings keyed by KeyID; set any key to null to explicitly clear it.",
                    "propertyNames": ["$ref": "#/$defs/KeyID"],
                    "additionalProperties": [
                        "oneOf": [
                            ["type": "null"],
                            ["$ref": "#/$defs/KeyBehavior"],
                        ],
                    ],
                ],
                "KeyBehavior": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "tap": ["$ref": "#/$defs/Action"],
                        "doubleTap": ["$ref": "#/$defs/Action"],
                        "hold": ["$ref": "#/$defs/HoldAction"],
                        "holdMs": ["type": "integer", "minimum": 1],
                        "doubleTapWindowMs": ["type": "integer", "minimum": 1],
                        "label": ["type": "string", "description": "Optional short label for HUD and Overview."],
                    ],
                ],
                "Action": [
                    "oneOf": [
                        [
                            "type": "string",
                            "description": "Action shorthand: key:<chord> | mouse:<btn> | media:<key> | os:<name> | voiceToggle:<chord>[*2] | setVoiceMic:<src> | app:<bundleID> | layer:<id> | toggleLayer:<id> | cycleLayer:next|prev | resetLayer | transient:<id> | popTransient | overview | tool:<id> | resetAll",
                        ],
                        [
                            "type": "object",
                            "required": ["type"],
                            "properties": [
                                "type": [
                                    "type": "string",
                                    "enum": [
                                        "key", "mouse", "scroll", "media", "os",
                                        "voiceToggle", "setVoiceMic", "activateApp", "runCommand",
                                        "setLayer", "toggleLayer", "cycleLayer", "resetLayer",
                                        "pushTransient", "popTransient", "toggleOverview", "openTool", "resetAll",
                                        "macro",
                                    ],
                                ],
                                "chord": ["type": "string"],
                                "tapCount": ["type": "integer", "minimum": 1, "maximum": 3, "default": 1, "description": "Consecutive tap count for voiceToggle (e.g. 2 for double-tap fn)."],
                                "button": ["type": "string", "enum": mouseButtons],
                                "direction": ["type": "string", "enum": directions],
                                "pixels": ["type": "integer", "minimum": 1],
                                "key": ["type": "string", "enum": mediaKeys],
                                "name": ["type": "string", "enum": simpleOSActions],
                                "source": ["type": "string", "enum": ["systemDefault", "remoteMic"]],
                                "deviceUID": ["type": "string"],
                                "deviceName": ["type": "string"],
                                "bundleID": ["type": "string"],
                                "executable": ["type": "string"],
                                "arguments": ["type": "array", "items": ["type": "string"]],
                                "label": ["type": "string"],
                                "layer": ["type": "string"],
                                "step": ["type": "integer"],
                                "timeoutMs": ["type": "integer", "minimum": 1],
                                "tool": ["type": "string", "enum": ["gridPointer", "virtualKeyboard", "appSwitcher", "toolPalette"]],
                                "defaultDelayMs": ["type": "integer", "minimum": 0],
                                "steps": ["type": "array"],
                            ],
                        ],
                    ],
                ],
                "HoldAction": [
                    "oneOf": [
                        ["$ref": "#/$defs/Action"],
                        [
                            "type": "string",
                            "description": "Continuous hold shorthand: movePointer:<dir> | smoothScroll:<dir> | voicePTT:<chord> | holdChord:<chord> | peekOverview",
                        ],
                        [
                            "type": "object",
                            "properties": [
                                "mode": ["type": "string", "enum": ["trigger", "repeat", "continuous"]],
                                "action": ["$ref": "#/$defs/Action"],
                                "fireOnDown": ["type": "boolean", "default": true],
                                "delayMs": ["type": "integer", "minimum": 1],
                                "intervalMs": ["type": "integer", "minimum": 1],
                                "type": [
                                    "type": "string",
                                    "enum": ["movePointer", "smoothScroll", "voicePushToTalk", "holdChord", "peekOverview"],
                                ],
                                "direction": ["type": "string", "enum": directions],
                                "chord": ["type": "string"],
                                "tapCount": ["type": "integer", "minimum": 1, "maximum": 3, "default": 1, "description": "Consecutive tap count for voiceToggle (e.g. 2 for double-tap fn)."],
                                "profile": [
                                    "oneOf": [
                                        ["$ref": "#/$defs/PointerSpeedProfile"],
                                        ["$ref": "#/$defs/ScrollSpeedProfile"],
                                    ],
                                ],
                            ],
                        ],
                    ],
                ],
                "GridStageSpec": [
                    "type": "object",
                    "required": ["rows", "cols", "keys"],
                    "additionalProperties": false,
                    "properties": [
                        "rows": ["type": "integer", "minimum": 1],
                        "cols": ["type": "integer", "minimum": 1],
                        "keys": ["type": "array", "minItems": 1, "items": ["$ref": "#/$defs/KeyID"]],
                        "labels": ["type": "array", "items": ["type": "string"]],
                    ],
                ],
                "GridLevelSpec": [
                    "oneOf": [
                        [
                            "type": "object",
                            "required": ["rows", "cols", "keys"],
                            "additionalProperties": false,
                            "properties": [
                                "mode": ["type": "string", "const": "single"],
                                "rows": ["type": "integer", "minimum": 1],
                                "cols": ["type": "integer", "minimum": 1],
                                "keys": ["type": "array", "minItems": 1, "items": ["$ref": "#/$defs/KeyID"]],
                                "labels": ["type": "array", "items": ["type": "string"]],
                            ],
                        ],
                        [
                            "type": "object",
                            "required": ["stage0", "stage1"],
                            "additionalProperties": false,
                            "properties": [
                                "mode": ["type": "string", "const": "combo"],
                                "stage0": ["$ref": "#/$defs/GridStageSpec"],
                                "stage1": ["$ref": "#/$defs/GridStageSpec"],
                            ],
                        ],
                    ],
                ],
                "GridPointerToolConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."],
                        "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."],
                        "levels": [
                            "type": "array",
                            "minItems": 1,
                            "items": ["$ref": "#/$defs/GridLevelSpec"],
                            "description": "Grid subdivision levels (supports single quadtree and two-step combo stages).",
                        ],
                        "previewGroups": ["type": "array", "items": ["type": "integer", "minimum": 1]],
                        "actionCycle": ["type": "array", "minItems": 1, "items": ["type": "string", "enum": gridActions]],
                        "showGrid": ["type": "boolean"],
                        "showDiagonals": ["type": "boolean"],
                        "directClickKey": ["$ref": "#/$defs/KeyID"],
                        "directClickHoldCancelMs": ["type": "integer", "minimum": 1],
                        "undoKey": ["$ref": "#/$defs/KeyID"],
                        "cancelKey": ["oneOf": [["type": "null"], ["$ref": "#/$defs/KeyID"]]],
                        "switchActionKey": ["$ref": "#/$defs/KeyID"],
                        "nextActionAltKey": ["oneOf": [["type": "null"], ["$ref": "#/$defs/KeyID"]]],
                        "prevActionAltKey": ["oneOf": [["type": "null"], ["$ref": "#/$defs/KeyID"]]],
                        "nextMonitorKey": ["$ref": "#/$defs/KeyID"],
                    ],
                ],
                "VirtualKeyboardCell": [
                    "oneOf": [
                        ["type": "null", "description": "Empty spacer cell (automatically skipped by D-pad navigation)."],
                        [
                            "type": "object",
                            "additionalProperties": false,
                            "properties": [
                                "label": ["type": "string", "description": "Default keycap label."],
                                "shiftedLabel": ["type": "string", "description": "Keycap label when Shift is active."],
                                "chineseLabel": ["type": "string", "description": "Conditional keycap label under Chinese IME."],
                                "chineseShiftedLabel": ["type": "string", "description": "Conditional keycap label under Chinese IME + Shift."],
                                "action": ["$ref": "#/$defs/Action"],
                                "absorbsModifiers": ["type": "boolean", "description": "Whether sticky/locked modifiers merge into this action (defaults true for key chords, false otherwise)."],
                                "control": [
                                    "type": "string",
                                    "description": "Tool-private control: empty | clearModifiers | cycleDockPosition | switchMonitor | dismiss | modifier:<mod> | modifier",
                                ],
                                "modifier": ["type": "string", "enum": modifierTokens],
                            ],
                        ],
                    ],
                ],
                "VirtualKeyboardPagePatch": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "id": ["type": "string"],
                        "name": ["type": "string", "description": "Page tab label."],
                        "rows": ["type": "integer", "minimum": 1],
                        "cols": ["type": "integer", "minimum": 1],
                        "replace": ["type": "boolean", "default": false],
                        "includeModifierRow": ["type": "boolean", "default": false, "description": "Automatically appends the shared left/right modifier row on 10-column layouts."],
                        "grid": [
                            "type": "array",
                            "minItems": 1,
                            "description": "2D row-major cell matrix [[Cell | null]].",
                            "items": [
                                "type": "array",
                                "minItems": 1,
                                "items": ["$ref": "#/$defs/VirtualKeyboardCell"],
                            ],
                        ],
                        "cells": [
                            "oneOf": [
                                [
                                    "type": "object",
                                    "description": "Coordinate patch map (e.g. \"r1c8\" or \"1,8\" -> Cell | null).",
                                    "additionalProperties": ["$ref": "#/$defs/VirtualKeyboardCell"],
                                ],
                                [
                                    "type": "array",
                                    "description": "Flat row-major cell array (requires rows and cols).",
                                    "items": ["$ref": "#/$defs/VirtualKeyboardCell"],
                                ],
                            ],
                        ],
                    ],
                ],
                "VirtualKeyboardToolConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."],
                        "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."],
                        "pageOrder": [
                            "type": "array",
                            "minItems": 1,
                            "items": ["type": "string"],
                            "description": "Virtual keyboard page order (built-in IDs: input / nav / symbols / keypad / system).",
                        ],
                        "pages": [
                            "oneOf": [
                                [
                                    "type": "object",
                                    "description": "Page map for incremental overrides, additions, or setting a built-in page to null to hide it.",
                                    "additionalProperties": [
                                        "oneOf": [
                                            ["type": "null"],
                                            ["$ref": "#/$defs/VirtualKeyboardPagePatch"],
                                        ],
                                    ],
                                ],
                                [
                                    "type": "array",
                                    "description": "Full ordered page array (used for full exports).",
                                    "minItems": 1,
                                    "items": ["$ref": "#/$defs/VirtualKeyboardPagePatch"],
                                ],
                            ],
                        ],
                        "initialDockPosition": ["type": "string", "enum": dockPositions],
                        "initialRow": ["type": "integer", "minimum": 0],
                        "initialCol": ["type": "integer", "minimum": 0],
                        "directionHoldJumpMs": ["type": "integer", "minimum": 1],
                        "okRepeatDelayMs": ["type": "integer", "minimum": 1],
                        "okRepeatIntervalMs": ["type": "integer", "minimum": 1],
                        "physicalHoldMs": ["type": "integer", "minimum": 1],
                        "closeHoldDockMs": ["type": "integer", "minimum": 1],
                        "closeKey": ["$ref": "#/$defs/KeyID"],
                        "confirmKey": ["$ref": "#/$defs/KeyID"],
                        "backspaceKey": ["$ref": "#/$defs/KeyID"],
                        "spaceKey": ["$ref": "#/$defs/KeyID"],
                        "returnKey": ["$ref": "#/$defs/KeyID"],
                        "prevPageKey": ["$ref": "#/$defs/KeyID"],
                        "nextPageKey": ["$ref": "#/$defs/KeyID"],
                        "backHoldModifier": ["type": "string", "enum": modifierTokens],
                        "homeHoldModifier": ["type": "string", "enum": modifierTokens],
                        "prevPageHoldModifier": ["type": "string", "enum": modifierTokens],
                        "nextPageHoldModifier": ["type": "string", "enum": modifierTokens],
                    ],
                ],
                "ToolPaletteItem": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["action"],
                    "properties": [
                        "id": ["type": "string", "minLength": 1],
                        "title": ["type": "string", "minLength": 1],
                        "subtitle": ["type": ["string", "null"]],
                        "symbolName": ["type": ["string", "null"]],
                        "action": ["$ref": "#/$defs/Action"],
                        "dismissAfterTrigger": ["type": "boolean", "default": true],
                    ],
                ],
                "ToolPalettePage": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "id": ["type": "string", "minLength": 1],
                        "name": ["type": "string", "minLength": 1],
                        "columns": ["type": "integer", "minimum": 1, "maximum": 5, "default": 3],
                        "items": [
                            "type": "array",
                            "minItems": 1,
                            "items": ["$ref": "#/$defs/ToolPaletteItem"],
                        ],
                    ],
                ],
                "ToolPaletteToolConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."],
                        "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."],
                        "pageOrder": [
                            "type": "array",
                            "items": ["type": "string", "minLength": 1],
                            "description": "Ordered list of Tool Palette page IDs.",
                        ],
                        "pages": [
                            "oneOf": [
                                [
                                    "type": "object",
                                    "description": "Map of page ID to ToolPalettePage override (or null to hide a built-in page).",
                                    "additionalProperties": [
                                        "oneOf": [
                                            ["type": "null"],
                                            ["$ref": "#/$defs/ToolPalettePage"],
                                        ],
                                    ],
                                ],
                                [
                                    "type": "array",
                                    "minItems": 1,
                                    "items": ["$ref": "#/$defs/ToolPalettePage"],
                                ],
                            ],
                        ],
                        "rememberLastSelection": ["type": "boolean", "default": true],
                        "confirmKey": ["$ref": "#/$defs/KeyID"],
                        "keepOpenTriggerKey": ["oneOf": [["type": "null"], ["$ref": "#/$defs/KeyID"]]],
                        "closeKey": ["$ref": "#/$defs/KeyID"],
                        "altCloseKey": ["oneOf": [["type": "null"], ["$ref": "#/$defs/KeyID"]]],
                        "prevPageKey": ["$ref": "#/$defs/KeyID"],
                        "nextPageKey": ["$ref": "#/$defs/KeyID"],
                        "nextMonitorKey": ["$ref": "#/$defs/KeyID"],
                        "repeatDelayMs": ["type": "integer", "minimum": 1],
                        "repeatIntervalMs": ["type": "integer", "minimum": 1],
                    ],
                ],
                "AppSwitcherToolConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."],
                        "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."],
                        "repeatDelayMs": ["type": "integer", "minimum": 1, "default": 240],
                        "repeatIntervalMs": ["type": "integer", "minimum": 1, "default": 110],
                    ],
                ],
            ],
        ]

        guard let data = try? JSONSerialization.data(
            withJSONObject: schema,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else {
            return "{}\n"
        }
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
