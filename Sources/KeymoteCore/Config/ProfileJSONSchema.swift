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
            "description": "Keymote 外部声明式配置文件（支持 JSONC 注释与尾逗号，默认继承 builtin:default 增量覆盖）。",
            "type": "object",
            "additionalProperties": false,
            "properties": [
                "$schema": ["type": "string", "description": "JSON Schema 路径（供编辑器自动补全）"],
                "schemaVersion": [
                    "type": "integer",
                    "const": KeymoteProfile.currentSchemaVersion,
                    "default": KeymoteProfile.currentSchemaVersion,
                    "description": "配置架构版本（当前固定为 1）",
                ],
                "extends": [
                    "type": "string",
                    "enum": ["builtin:default", "none"],
                    "default": "builtin:default",
                    "description": "builtin:default 表示在内置预设上增量覆盖；none 表示从零定义全部层。",
                ],
                "baseLayer": [
                    "type": "string",
                    "default": "window",
                    "description": "默认底座层 ID（builtin:default 默认为 window，extends: none 默认为 base）",
                ],
                "layerOrder": [
                    "type": "array",
                    "items": ["type": "string"],
                    "default": ["window", "tab", "media"],
                    "description": "参与 Power 单击循环的主循环层顺序；未列入的层自动作为按需层（应用自动层/临时前缀层）。",
                ],
                "timing": ["$ref": "#/$defs/TimingConfig"],
                "motion": ["$ref": "#/$defs/MotionConfig"],
                "hud": ["$ref": "#/$defs/HUDConfig"],
                "templates": [
                    "type": "object",
                    "description": "声明式跨层共享键模板（由各层通过 useTemplates 静态展开）。",
                    "additionalProperties": ["$ref": "#/$defs/BindingsMap"],
                ],
                "layers": [
                    "type": "object",
                    "description": "层定义与增量补丁；将内置层设为 null 可删除该层（baseLayer 不可删除）。",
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
                    "description": "appRules 与内置浏览器/影音规则的合并模式（replace 会整组替换，传 [] 可关闭自动切层；prepend / append 可在内置规则前后叠加）",
                ],
                "appRules": [
                    "type": "array",
                    "description": "前台应用一次性自动切层规则（靠前优先；切入命中应用时触发一次，切入未命中应用维持原选中层，下次再进入命中应用会重新触发）。",
                    "items": [
                        "type": "object",
                        "required": ["bundleIDs", "layer"],
                        "additionalProperties": false,
                        "properties": [
                            "bundleIDs": [
                                "type": "array",
                                "minItems": 1,
                                "items": ["type": "string"],
                                "description": "macOS 应用 Bundle ID 列表（如 com.apple.Safari）",
                            ],
                            "layer": [
                                "type": "string",
                                "description": "命中后自动激活的目标层 ID",
                            ],
                        ],
                    ],
                ],
                "toolFallbackKeys": [
                    "type": "object",
                    "description": "交互工具接管期间回退到底座层的物理按键列表。",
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
                    "description": "物理按键 ID（RC003 标准 13 键：power/voice/up/down/left/right/ok/back/home/menu/volUp/volDown/tv）",
                ],
                "HUDConfig": [
                    "type": "object",
                    "additionalProperties": false,
                    "description": "悬浮状态胶囊位置与显示配置",
                    "properties": [
                        "pillPosition": [
                            "type": "string",
                            "enum": ["top", "bottom", "left", "right", "center"],
                            "default": "bottom",
                            "description": "状态胶囊停靠位置：top（上）/ bottom（下，默认）/ left（左）/ right（右）/ center（中）",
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
                        "overlayIdleTimeoutMs": ["type": "integer", "minimum": 0, "default": 30000, "description": "浮层无操作自动退出毫秒数，0 表示关闭"],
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
                    "description": "语音会话静态时序与回退策略（当前麦源/路由模式/增益归菜单栏运行态，热重载不覆盖）。",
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
                        "name": ["type": "string", "description": "层显示名称"],
                        "accentHex": ["type": ["string", "null"], "description": "可选主题色十六进制字符串"],
                        "replace": ["type": "boolean", "default": false, "description": "true 表示清空底座原按键后再合并"],
                        "useTemplates": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "按序引用的共享模板名列表",
                        ],
                        "bindings": ["$ref": "#/$defs/BindingsMap"],
                    ],
                ],
                "BindingsMap": [
                    "type": "object",
                    "description": "按 KeyID 映射的键位绑定；将任意键设为 null 可显式清空该键。",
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
                        "label": ["type": "string", "description": "HUD 与总览短标题"],
                    ],
                ],
                "Action": [
                    "oneOf": [
                        [
                            "type": "string",
                            "description": "动作简写：key:<chord> | mouse:<btn> | media:<key> | os:<name> | voiceToggle:<chord>[*2] | setVoiceMic:<src> | app:<bundleID> | layer:<id> | toggleLayer:<id> | cycleLayer:next|prev | resetLayer | transient:<id> | popTransient | overview | tool:<id> | resetAll",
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
                                "tapCount": ["type": "integer", "minimum": 1, "maximum": 3, "default": 1, "description": "voiceToggle 连续点击次数（如 2 表示双击 fn）"],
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
                                "tool": ["type": "string", "enum": ["gridPointer", "virtualKeyboard", "appSwitcher"]],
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
                            "description": "持续长按简写：movePointer:<dir> | smoothScroll:<dir> | voicePTT:<chord> | holdChord:<chord> | peekOverview",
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
                                "tapCount": ["type": "integer", "minimum": 1, "maximum": 3, "default": 1, "description": "voiceToggle 连续点击次数（如 2 表示双击 fn）"],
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
                        "levels": [
                            "type": "array",
                            "minItems": 1,
                            "items": ["$ref": "#/$defs/GridLevelSpec"],
                            "description": "网格裁剪拓扑级列表（支持 single 四叉树与 combo 两步行列裁剪）。",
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
                        ["type": "null", "description": "空白占位格（方向键自动跳过）"],
                        [
                            "type": "object",
                            "additionalProperties": false,
                            "properties": [
                                "label": ["type": "string", "description": "默认键帽显示文本"],
                                "shiftedLabel": ["type": "string", "description": "Shift 激活时的键帽文本"],
                                "chineseLabel": ["type": "string", "description": "中文输入法下的条件键帽文本"],
                                "chineseShiftedLabel": ["type": "string", "description": "中文输入法 + Shift 下的键帽文本"],
                                "action": ["$ref": "#/$defs/Action"],
                                "absorbsModifiers": ["type": "boolean", "description": "是否吸收当前粘滞/锁定修饰键（key 动作默认 true，其余默认 false）"],
                                "control": [
                                    "type": "string",
                                    "description": "工具私有控制：empty | clearModifiers | cycleDockPosition | switchMonitor | dismiss | modifier:<mod> | modifier",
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
                        "name": ["type": "string", "description": "页面标签名"],
                        "rows": ["type": "integer", "minimum": 1],
                        "cols": ["type": "integer", "minimum": 1],
                        "replace": ["type": "boolean", "default": false],
                        "includeModifierRow": ["type": "boolean", "default": false, "description": "10 列布局时自动在底部追加共享左右修饰键栏"],
                        "grid": [
                            "type": "array",
                            "minItems": 1,
                            "description": "二维行优先单元格矩阵 [[Cell | null]]",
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
                                    "description": "坐标增量补丁（键格式如 \"r1c8\" 或 \"1,8\"，值为 Cell 或 null）",
                                    "additionalProperties": ["$ref": "#/$defs/VirtualKeyboardCell"],
                                ],
                                [
                                    "type": "array",
                                    "description": "一维行优先单元格数组（需配合 rows 与 cols）",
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
                        "pageOrder": [
                            "type": "array",
                            "minItems": 1,
                            "items": ["type": "string"],
                            "description": "虚拟键盘页面顺序（内置页 ID：input / nav / symbols / keypad / system）",
                        ],
                        "pages": [
                            "oneOf": [
                                [
                                    "type": "object",
                                    "description": "按页面 ID 增量覆盖、新增或设为 null 隐藏内置页",
                                    "additionalProperties": [
                                        "oneOf": [
                                            ["type": "null"],
                                            ["$ref": "#/$defs/VirtualKeyboardPagePatch"],
                                        ],
                                    ],
                                ],
                                [
                                    "type": "array",
                                    "description": "完整页面列表（常用于完整导出或 GUI 回写）",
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
