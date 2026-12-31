import Foundation

/// Generates the companion JSON Schema (`keymote.schema.json`) so editors (VS Code / Cursor / Zed)
/// provide out-of-the-box autocomplete, hover docs, and live validation for `config.jsonc`.
public enum ProfileJSONSchema {
    private typealias JSONObject = [String: Any]

    private static let mouseButtons = ["left", "right", "middle"]
    private static let directions = ["up", "down", "left", "right"]
    private static let mediaKeys = [
        "volumeUp", "volumeDown", "mute", "brightnessUp", "brightnessDown",
        "playPause", "nextTrack", "previousTrack",
    ]
    private static let simpleOSActions = [
        "missionControl", "showDesktop", "appExpose", "launchpad",
        "screenshotToolbar", "switchInputSource", "cycleVoiceMicSource",
    ]
    private static let dockPositions = ["bottom", "top", "left", "right"]
    private static let modifierTokens = [
        "lctrl", "rctrl", "lshift", "rshift", "lopt", "ropt", "lcmd", "rcmd", "fn",
        "ctrl", "shift", "opt", "alt", "cmd", "primary",
    ]

    public static func generateJSON() -> String {
        let schema: JSONObject = [
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "$id": "https://keymote.local/schema/v1/keymote.schema.json",
            "title": "Keymote Configuration (v1)",
            "description": "External declarative JSONC configuration for Keymote (supports comments & trailing commas; extends builtin:default by default).",
            "type": "object",
            "additionalProperties": false,
            "properties": rootProperties(),
            "$defs": definitions(),
        ]

        guard let data = try? JSONSerialization.data(
            withJSONObject: schema,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else {
            return "{}\n"
        }
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    // MARK: - Root Properties

    private static func rootProperties() -> JSONObject {
        let appRuleItemProperties: JSONObject = [
            "bundleIDs": [
                "type": "array",
                "minItems": 1,
                "items": ["type": "string"],
                "description": "List of macOS application Bundle IDs (e.g. com.apple.Safari).",
            ] as JSONObject,
            "layer": [
                "type": "string",
                "description": "Target layer ID activated when a listed app becomes frontmost.",
            ],
        ]

        let appRuleItem: JSONObject = [
            "type": "object",
            "required": ["bundleIDs", "layer"],
            "additionalProperties": false,
            "properties": appRuleItemProperties,
        ]

        let toolsProperties: JSONObject = [
            "gridPointer": ["$ref": "#/$defs/GridPointerToolConfig"],
            "virtualKeyboard": ["$ref": "#/$defs/VirtualKeyboardToolConfig"],
            "toolPalette": ["$ref": "#/$defs/ToolPaletteToolConfig"],
            "appSwitcher": ["$ref": "#/$defs/AppSwitcherToolConfig"],
        ]

        return [
            "$schema": ["type": "string", "description": "Path to JSON Schema for editor autocomplete and validation."],
            "schemaVersion": [
                "type": "integer",
                "const": KeymoteProfile.currentSchemaVersion,
                "default": KeymoteProfile.currentSchemaVersion,
                "description": "Configuration schema version (currently fixed at 1).",
            ] as JSONObject,
            "extends": [
                "type": "string",
                "enum": ["builtin:default", "none"],
                "default": "builtin:default",
                "description": "Use builtin:default to incrementally override built-in presets, or none to define all layers from scratch.",
            ] as JSONObject,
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
            ] as JSONObject,
            "timing": ["$ref": "#/$defs/TimingConfig"],
            "motion": ["$ref": "#/$defs/MotionConfig"],
            "hud": ["$ref": "#/$defs/HUDConfig"],
            "templates": [
                "type": "object",
                "description": "Declarative shared key templates statically expanded by layers via useTemplates.",
                "additionalProperties": ["$ref": "#/$defs/BindingsMap"],
            ] as JSONObject,
            "layers": [
                "type": "object",
                "description": "Layer definitions and incremental patches; set a built-in layer to null to remove it (baseLayer cannot be removed).",
                "additionalProperties": [
                    "oneOf": [
                        ["type": "null"],
                        ["$ref": "#/$defs/LayerPatch"],
                    ],
                ],
            ] as JSONObject,
            "appRulesMode": [
                "type": "string",
                "enum": ["replace", "prepend", "append"],
                "default": "replace",
                "description": "How appRules merges with built-in browser/media rules (replace overrides all; [] disables auto-switching; prepend/append merges before/after).",
            ] as JSONObject,
            "appRules": [
                "type": "array",
                "description": "One-shot frontmost-app auto-switch rules (first match wins; entering a matching app switches once, unmatched apps keep your current layer).",
                "items": appRuleItem,
            ] as JSONObject,
            "toolFallbackKeys": [
                "type": "object",
                "description": "Physical keys that fall back to base-layer bindings while an interactive tool is active.",
                "additionalProperties": [
                    "type": "array",
                    "items": ["$ref": "#/$defs/KeyID"],
                ] as JSONObject,
            ] as JSONObject,
            "voice": ["$ref": "#/$defs/VoiceTimingConfig"],
            "tools": [
                "type": "object",
                "additionalProperties": false,
                "properties": toolsProperties,
            ] as JSONObject,
        ]
    }

    // MARK: - $defs

    private static func definitions() -> JSONObject {
        [
            "KeyID": keyIDDef(),
            "HUDConfig": hudConfigDef(),
            "TimingConfig": timingConfigDef(),
            "PointerSpeedProfile": pointerSpeedProfileDef(),
            "ScrollSpeedProfile": scrollSpeedProfileDef(),
            "MotionConfig": motionConfigDef(),
            "VoiceTimingConfig": voiceTimingConfigDef(),
            "LayerPatch": layerPatchDef(),
            "BindingsMap": bindingsMapDef(),
            "KeyBehavior": keyBehaviorDef(),
            "Action": actionDef(),
            "HoldAction": holdActionDef(),
            "GridStageSpec": gridStageSpecDef(),
            "GridLevelSpec": gridLevelSpecDef(),
            "GridPointerToolConfig": gridPointerToolConfigDef(),
            "VirtualKeyboardCell": virtualKeyboardCellDef(),
            "VirtualKeyboardPagePatch": virtualKeyboardPagePatchDef(),
            "VirtualKeyboardToolConfig": virtualKeyboardToolConfigDef(),
            "ToolPaletteItem": toolPaletteItemDef(),
            "ToolPalettePage": toolPalettePageDef(),
            "ToolPaletteToolConfig": toolPaletteToolConfigDef(),
            "AppSwitcherToolConfig": appSwitcherToolConfigDef(),
        ]
    }

    private static func keyIDDef() -> JSONObject {
        let rc003Keys = RC003HardwareSpec.descriptors.map(\.key.rawValue)
        let anyOf: [JSONObject] = [
            ["enum": rc003Keys],
            ["type": "string"],
        ]
        return [
            "type": "string",
            "anyOf": anyOf,
            "description": "Physical key ID (RC003 13 keys: power/voice/up/down/left/right/ok/back/home/menu/volUp/volDown/tv).",
        ]
    }

    private static func hudConfigDef() -> JSONObject {
        let pillPosition: JSONObject = [
            "type": "string",
            "enum": ["top", "bottom", "left", "right", "center"],
            "default": "bottom",
            "description": "Status pill alignment: top / bottom (default) / left / right / center.",
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "description": "Floating HUD status pill placement settings.",
            "properties": [
                "pillPosition": pillPosition,
            ],
        ]
    }

    private static func timingConfigDef() -> JSONObject {
        let properties: JSONObject = [
            "holdMs": ["type": "integer", "minimum": 1, "default": 240] as JSONObject,
            "doubleTapWindowMs": ["type": "integer", "minimum": 1, "default": 230] as JSONObject,
            "repeatDelayMs": ["type": "integer", "minimum": 1, "default": 220] as JSONObject,
            "repeatIntervalMs": ["type": "integer", "minimum": 1, "default": 65] as JSONObject,
            "transientTimeoutMs": ["type": "integer", "minimum": 1, "default": 1500] as JSONObject,
            "prefixHintDelayMs": ["type": "integer", "minimum": 0, "default": 180] as JSONObject,
            "overlayIdleTimeoutMs": [
                "type": "integer",
                "minimum": 0,
                "default": 30000,
                "description": "Overlay idle auto-dismiss timeout in milliseconds (0 disables auto-dismiss).",
            ] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func pointerSpeedProfileDef() -> JSONObject {
        let properties: JSONObject = [
            "initialNudgePt": ["type": "number", "minimum": 0, "default": 4.0] as JSONObject,
            "startSpeedPtPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 220.0] as JSONObject,
            "maxSpeedPtPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 1200.0] as JSONObject,
            "rampDurationSec": ["type": "number", "exclusiveMinimum": 0, "default": 0.5] as JSONObject,
            "accelerationExponent": ["type": "number", "exclusiveMinimum": 0, "default": 1.5] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func scrollSpeedProfileDef() -> JSONObject {
        let properties: JSONObject = [
            "initialNudgePx": ["type": "number", "minimum": 0, "default": 16.0] as JSONObject,
            "startSpeedPxPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 320.0] as JSONObject,
            "maxSpeedPxPerSec": ["type": "number", "exclusiveMinimum": 0, "default": 1100.0] as JSONObject,
            "rampDurationSec": ["type": "number", "exclusiveMinimum": 0, "default": 0.45] as JSONObject,
            "accelerationExponent": ["type": "number", "exclusiveMinimum": 0, "default": 1.2] as JSONObject,
            "invertDirection": ["type": "boolean", "default": false] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func motionConfigDef() -> JSONObject {
        [
            "type": "object",
            "additionalProperties": false,
            "properties": [
                "pointer": ["$ref": "#/$defs/PointerSpeedProfile"],
                "scroll": ["$ref": "#/$defs/ScrollSpeedProfile"],
            ],
        ]
    }

    private static func voiceTimingConfigDef() -> JSONObject {
        let properties: JSONObject = [
            "fallbackToSystemWhenUnavailable": ["type": "boolean", "default": true] as JSONObject,
            "commitGraceMs": ["type": "integer", "minimum": 0, "default": 250] as JSONObject,
            "drainTimeoutMs": ["type": "integer", "minimum": 50, "default": 350] as JSONObject,
            "preRollMaxMs": ["type": "integer", "minimum": 200, "default": 1500] as JSONObject,
        ]
        return [
            "type": "object",
            "description": "Static voice session timing and fallback policy (runtime mic source, routing mode, and gain are managed in the menu bar).",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func layerPatchDef() -> JSONObject {
        let properties: JSONObject = [
            "name": ["type": "string", "description": "Layer display name."],
            "icon": ["type": ["string", "null"], "description": "Optional SF Symbol name for this layer (null uses built-in default)."] as JSONObject,
            "replace": ["type": "boolean", "default": false, "description": "When true, discards inherited base bindings before merging."] as JSONObject,
            "useTemplates": [
                "type": "array",
                "items": ["type": "string"],
                "description": "Ordered list of shared template names to apply.",
            ] as JSONObject,
            "bindings": ["$ref": "#/$defs/BindingsMap"],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func bindingsMapDef() -> JSONObject {
        [
            "type": "object",
            "description": "Key bindings keyed by KeyID; set any key to null to explicitly clear it.",
            "propertyNames": ["$ref": "#/$defs/KeyID"],
            "additionalProperties": [
                "oneOf": [
                    ["type": "null"],
                    ["$ref": "#/$defs/KeyBehavior"],
                ],
            ],
        ]
    }

    private static func keyBehaviorDef() -> JSONObject {
        let properties: JSONObject = [
            "tap": ["$ref": "#/$defs/Action"],
            "doubleTap": ["$ref": "#/$defs/Action"],
            "hold": ["$ref": "#/$defs/HoldAction"],
            "holdMs": ["type": "integer", "minimum": 1] as JSONObject,
            "doubleTapWindowMs": ["type": "integer", "minimum": 1] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func actionDef() -> JSONObject {
        let actionTypes = [
            "key", "mouse", "scroll", "media", "os",
            "voiceToggle", "setVoiceMic", "activateApp", "runCommand",
            "setLayer", "toggleLayer", "cycleLayer", "resetLayer",
            "pushTransient", "popTransient", "toggleOverview", "openTool", "resetAll",
            "macro",
        ]
        let objectProperties: JSONObject = [
            "type": ["type": "string", "enum": actionTypes] as JSONObject,
            "chord": ["type": "string"],
            "tapCount": [
                "type": "integer",
                "minimum": 1,
                "maximum": 3,
                "default": 1,
                "description": "Consecutive tap count for voiceToggle (e.g. 2 for double-tap fn).",
            ] as JSONObject,
            "button": ["type": "string", "enum": mouseButtons] as JSONObject,
            "direction": ["type": "string", "enum": directions] as JSONObject,
            "pixels": ["type": "integer", "minimum": 1] as JSONObject,
            "key": ["type": "string", "enum": mediaKeys] as JSONObject,
            "name": ["type": "string", "enum": simpleOSActions] as JSONObject,
            "source": ["type": "string", "enum": ["systemDefault", "remoteMic"]] as JSONObject,
            "deviceUID": ["type": "string"],
            "deviceName": ["type": "string"],
            "bundleID": ["type": "string"],
            "executable": ["type": "string"],
            "arguments": ["type": "array", "items": ["type": "string"]] as JSONObject,
            "label": ["type": "string"],
            "layer": ["type": "string"],
            "step": ["type": "integer"],
            "timeoutMs": ["type": "integer", "minimum": 1] as JSONObject,
            "tool": ["type": "string", "enum": ["gridPointer", "virtualKeyboard", "appSwitcher", "toolPalette"]] as JSONObject,
            "defaultDelayMs": ["type": "integer", "minimum": 0] as JSONObject,
            "steps": ["type": "array"],
        ]
        let oneOf: [JSONObject] = [
            [
                "type": "string",
                "description": "Action shorthand: key:<chord> | mouse:<btn> | media:<key> | os:<name> | voiceToggle:<chord>[*2] | setVoiceMic:<src> | app:<bundleID> | layer:<id> | toggleLayer:<id> | cycleLayer:next|prev | resetLayer | transient:<id> | popTransient | overview | tool:<id> | resetAll",
            ],
            [
                "type": "object",
                "required": ["type"],
                "properties": objectProperties,
            ],
        ]
        return ["oneOf": oneOf]
    }

    private static func holdActionDef() -> JSONObject {
        let objectProperties: JSONObject = [
            "mode": ["type": "string", "enum": ["trigger", "repeat", "continuous"]] as JSONObject,
            "action": ["$ref": "#/$defs/Action"],
            "fireOnDown": ["type": "boolean", "default": true] as JSONObject,
            "delayMs": ["type": "integer", "minimum": 1] as JSONObject,
            "intervalMs": ["type": "integer", "minimum": 1] as JSONObject,
            "type": [
                "type": "string",
                "enum": ["movePointer", "smoothScroll", "voicePushToTalk", "holdChord"],
            ] as JSONObject,
            "direction": ["type": "string", "enum": directions] as JSONObject,
            "chord": ["type": "string"],
            "tapCount": [
                "type": "integer",
                "minimum": 1,
                "maximum": 3,
                "default": 1,
                "description": "Consecutive tap count for voiceToggle (e.g. 2 for double-tap fn).",
            ] as JSONObject,
            "profile": [
                "oneOf": [
                    ["$ref": "#/$defs/PointerSpeedProfile"],
                    ["$ref": "#/$defs/ScrollSpeedProfile"],
                ],
            ],
        ]
        let oneOf: [JSONObject] = [
            ["$ref": "#/$defs/Action"],
            [
                "type": "string",
                "description": "Continuous hold shorthand: movePointer:<dir> | smoothScroll:<dir> | voicePTT:<chord> | holdChord:<chord>",
            ],
            [
                "type": "object",
                "properties": objectProperties,
            ],
        ]
        return ["oneOf": oneOf]
    }

    private static func gridStageSpecDef() -> JSONObject {
        let properties: JSONObject = [
            "rows": ["type": "integer", "minimum": 1] as JSONObject,
            "cols": ["type": "integer", "minimum": 1] as JSONObject,
            "keys": ["type": "array", "minItems": 1, "items": ["$ref": "#/$defs/KeyID"]] as JSONObject,
            "labels": ["type": "array", "items": ["type": "string"]] as JSONObject,
        ]
        return [
            "type": "object",
            "required": ["rows", "cols", "keys"],
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func gridLevelSpecDef() -> JSONObject {
        let singleProperties: JSONObject = [
            "mode": ["type": "string", "const": "single"],
            "rows": ["type": "integer", "minimum": 1] as JSONObject,
            "cols": ["type": "integer", "minimum": 1] as JSONObject,
            "keys": ["type": "array", "minItems": 1, "items": ["$ref": "#/$defs/KeyID"]] as JSONObject,
            "labels": ["type": "array", "items": ["type": "string"]] as JSONObject,
        ]
        let comboProperties: JSONObject = [
            "mode": ["type": "string", "const": "combo"],
            "stage0": ["$ref": "#/$defs/GridStageSpec"],
            "stage1": ["$ref": "#/$defs/GridStageSpec"],
        ]
        let oneOf: [JSONObject] = [
            [
                "type": "object",
                "required": ["rows", "cols", "keys"],
                "additionalProperties": false,
                "properties": singleProperties,
            ],
            [
                "type": "object",
                "required": ["stage0", "stage1"],
                "additionalProperties": false,
                "properties": comboProperties,
            ],
        ]
        return ["oneOf": oneOf]
    }

    private static func gridPointerToolConfigDef() -> JSONObject {
        let gridActions = GridClickAction.allCases.map(\.rawValue)
        let nullableKeyID: JSONObject = [
            "oneOf": [
                ["type": "null"],
                ["$ref": "#/$defs/KeyID"],
            ],
        ]
        let properties: JSONObject = [
            "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."] as JSONObject,
            "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."] as JSONObject,
            "levels": [
                "type": "array",
                "minItems": 1,
                "items": ["$ref": "#/$defs/GridLevelSpec"],
                "description": "Grid subdivision levels (supports single quadtree and two-step combo stages).",
            ] as JSONObject,
            "previewGroups": ["type": "array", "items": ["type": "integer", "minimum": 1] as JSONObject] as JSONObject,
            "actionCycle": ["type": "array", "minItems": 1, "items": ["type": "string", "enum": gridActions] as JSONObject] as JSONObject,
            "showGrid": ["type": "boolean"],
            "showDiagonals": ["type": "boolean"],
            "directClickKey": ["$ref": "#/$defs/KeyID"],
            "directClickHoldCancelMs": ["type": "integer", "minimum": 1] as JSONObject,
            "undoKey": ["$ref": "#/$defs/KeyID"],
            "cancelKey": nullableKeyID,
            "switchActionKey": ["$ref": "#/$defs/KeyID"],
            "nextActionAltKey": nullableKeyID,
            "prevActionAltKey": nullableKeyID,
            "nextMonitorKey": ["$ref": "#/$defs/KeyID"],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func virtualKeyboardCellDef() -> JSONObject {
        let objectProperties: JSONObject = [
            "label": ["type": "string", "description": "Default keycap label."],
            "shiftedLabel": ["type": "string", "description": "Keycap label when Shift is active."],
            "chineseLabel": ["type": "string", "description": "Conditional keycap label under Chinese IME."],
            "chineseShiftedLabel": ["type": "string", "description": "Conditional keycap label under Chinese IME + Shift."],
            "action": ["$ref": "#/$defs/Action"],
            "absorbsModifiers": [
                "type": "boolean",
                "description": "Whether sticky/locked modifiers merge into this action (defaults true for key chords, false otherwise).",
            ],
            "control": [
                "type": "string",
                "description": "Tool-private control: empty | clearModifiers | cycleDockPosition | switchMonitor | dismiss | modifier:<mod> | modifier",
            ],
            "modifier": ["type": "string", "enum": modifierTokens] as JSONObject,
        ]
        let oneOf: [JSONObject] = [
            ["type": "null", "description": "Empty spacer cell (automatically skipped by D-pad navigation)."],
            [
                "type": "object",
                "additionalProperties": false,
                "properties": objectProperties,
            ],
        ]
        return ["oneOf": oneOf]
    }

    private static func virtualKeyboardPagePatchDef() -> JSONObject {
        let cellsVariants: [JSONObject] = [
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
        ]
        let properties: JSONObject = [
            "id": ["type": "string"],
            "name": ["type": "string", "description": "Page tab label."],
            "rows": ["type": "integer", "minimum": 1] as JSONObject,
            "cols": ["type": "integer", "minimum": 1] as JSONObject,
            "replace": ["type": "boolean", "default": false] as JSONObject,
            "includeModifierRow": [
                "type": "boolean",
                "default": false,
                "description": "Automatically appends the shared left/right modifier row on 10-column layouts.",
            ] as JSONObject,
            "grid": [
                "type": "array",
                "minItems": 1,
                "description": "2D row-major cell matrix [[Cell | null]].",
                "items": [
                    "type": "array",
                    "minItems": 1,
                    "items": ["$ref": "#/$defs/VirtualKeyboardCell"],
                ] as JSONObject,
            ] as JSONObject,
            "cells": ["oneOf": cellsVariants],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func virtualKeyboardToolConfigDef() -> JSONObject {
        let pagesVariants: [JSONObject] = [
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
        ]
        let properties: JSONObject = [
            "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."] as JSONObject,
            "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."] as JSONObject,
            "pageOrder": [
                "type": "array",
                "minItems": 1,
                "items": ["type": "string"],
                "description": "Virtual keyboard page order (built-in IDs: input / nav / symbols / keypad / system).",
            ] as JSONObject,
            "pages": ["oneOf": pagesVariants],
            "initialDockPosition": ["type": "string", "enum": dockPositions] as JSONObject,
            "initialRow": ["type": "integer", "minimum": 0] as JSONObject,
            "initialCol": ["type": "integer", "minimum": 0] as JSONObject,
            "directionHoldJumpMs": ["type": "integer", "minimum": 1] as JSONObject,
            "okRepeatDelayMs": ["type": "integer", "minimum": 1] as JSONObject,
            "okRepeatIntervalMs": ["type": "integer", "minimum": 1] as JSONObject,
            "physicalHoldMs": ["type": "integer", "minimum": 1] as JSONObject,
            "closeHoldDockMs": ["type": "integer", "minimum": 1] as JSONObject,
            "closeKey": ["$ref": "#/$defs/KeyID"],
            "confirmKey": ["$ref": "#/$defs/KeyID"],
            "backspaceKey": ["$ref": "#/$defs/KeyID"],
            "spaceKey": ["$ref": "#/$defs/KeyID"],
            "returnKey": ["$ref": "#/$defs/KeyID"],
            "prevPageKey": ["$ref": "#/$defs/KeyID"],
            "nextPageKey": ["$ref": "#/$defs/KeyID"],
            "backHoldModifier": ["type": "string", "enum": modifierTokens] as JSONObject,
            "homeHoldModifier": ["type": "string", "enum": modifierTokens] as JSONObject,
            "prevPageHoldModifier": ["type": "string", "enum": modifierTokens] as JSONObject,
            "nextPageHoldModifier": ["type": "string", "enum": modifierTokens] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func toolPaletteItemDef() -> JSONObject {
        let properties: JSONObject = [
            "id": ["type": "string", "minLength": 1] as JSONObject,
            "title": ["type": "string", "minLength": 1] as JSONObject,
            "subtitle": ["type": ["string", "null"]],
            "icon": ["type": ["string", "null"], "description": "Optional SF Symbol name (null auto-derives from action)."] as JSONObject,
            "action": ["$ref": "#/$defs/Action"],
            "dismissAfterTrigger": ["type": "boolean", "default": true] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["action"],
            "properties": properties,
        ]
    }

    private static func toolPalettePageDef() -> JSONObject {
        let properties: JSONObject = [
            "id": ["type": "string", "minLength": 1] as JSONObject,
            "name": ["type": "string", "minLength": 1] as JSONObject,
            "columns": ["type": "integer", "minimum": 1, "maximum": 5, "default": 3] as JSONObject,
            "items": [
                "type": "array",
                "minItems": 1,
                "items": ["$ref": "#/$defs/ToolPaletteItem"],
            ] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func toolPaletteToolConfigDef() -> JSONObject {
        let nullableKeyID: JSONObject = [
            "oneOf": [
                ["type": "null"],
                ["$ref": "#/$defs/KeyID"],
            ],
        ]
        let pagesVariants: [JSONObject] = [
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
        ]
        let properties: JSONObject = [
            "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."] as JSONObject,
            "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."] as JSONObject,
            "pageOrder": [
                "type": "array",
                "items": ["type": "string", "minLength": 1] as JSONObject,
                "description": "Ordered list of Tool Palette page IDs.",
            ] as JSONObject,
            "pages": ["oneOf": pagesVariants],
            "rememberLastSelection": ["type": "boolean", "default": true] as JSONObject,
            "confirmKey": ["$ref": "#/$defs/KeyID"],
            "keepOpenTriggerKey": nullableKeyID,
            "closeKey": ["$ref": "#/$defs/KeyID"],
            "altCloseKey": nullableKeyID,
            "prevPageKey": ["$ref": "#/$defs/KeyID"],
            "nextPageKey": ["$ref": "#/$defs/KeyID"],
            "nextMonitorKey": ["$ref": "#/$defs/KeyID"],
            "repeatDelayMs": ["type": "integer", "minimum": 1] as JSONObject,
            "repeatIntervalMs": ["type": "integer", "minimum": 1] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }

    private static func appSwitcherToolConfigDef() -> JSONObject {
        let properties: JSONObject = [
            "name": ["type": ["string", "null"], "description": "Optional custom display name (null uses localized built-in name)."] as JSONObject,
            "icon": ["type": ["string", "null"], "description": "Optional custom SF Symbol name (null uses built-in default)."] as JSONObject,
            "repeatDelayMs": ["type": "integer", "minimum": 1, "default": 240] as JSONObject,
            "repeatIntervalMs": ["type": "integer", "minimum": 1, "default": 110] as JSONObject,
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "properties": properties,
        ]
    }
}
