import AppKit
import CoreGraphics
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Deterministic virtual-clock animated showcase generators for Keymote's 3 interactive tools:
/// 1. `grid-pointer[-en].webp`  — real `GridPointerEngine` + `GridPointerOverlayView`
/// 2. `virtual-keyboard[-en].webp` — real `VirtualKeyboardEngine` + `VirtualKeyboardOverlayView`
/// 3. `tool-palette[-en].webp`  — real `ToolPaletteEngine` + `ToolPaletteOverlayView`
@MainActor
enum ShowcaseAnimatedScenes {
    static let canvasSize = CGSize(width: 1200, height: 675)

    // =========================================================================
    // 1. Grid Pointer (`grid-pointer[-en].webp`) — 1200×675 Seamless Loop
    // =========================================================================

    struct GridWorkspaceState {
        var task1Checked: Bool = false
        var task1Flash: CGFloat = 0
        var showContextMenu: Bool = false
        var contextMenuOrigin: CGPoint = .zero
        var cardInDone: Bool = false
        var cardDraggingPos: CGPoint? = nil
        var doneFlash: CGFloat = 0
        var doneCount: Int = 0
    }

    static func renderGridPointerFrames(language: ResolvedLanguage) throws -> [ShowcaseFrame] {
        let isZH = (language == .zhHans)
        let config = GridPointerConfig.rc003Default()
        let baseRegion = GridRegion(x: 0, y: 0, width: Double(canvasSize.width), height: Double(canvasSize.height))

        // Exact workspace target coordinates inside 1200×675 canvas:
        // - Tiny 22px checkbox -> 4 crops + OK (high precision)
        // - Wide Task 2 row -> ONLY 2 crops + OK direct click!
        // - Large Drag Card & huge Done column -> ONLY 2 crops + OK each!
        let checkboxTarget = CGPoint(x: 39, y: 141)
        let task2Target = CGPoint(x: 150, y: 250)
        let dragCardTarget = CGPoint(x: 740, y: 245)
        let doneZoneTarget = CGPoint(x: 1050, y: 260)
        let idlePointer = CGPoint(x: 190, y: 548)

        // Programmatically compute exact real-engine key sequences for every target
        let clickSeq = resolveGridKeys(config: config, baseRegion: baseRegion, target: checkboxTarget, depth: 4)
        let rightSeq = resolveGridKeys(config: config, baseRegion: baseRegion, target: task2Target, depth: 2)
        let dragStartSeq = resolveGridKeys(config: config, baseRegion: baseRegion, target: dragCardTarget, depth: 2)
        let dragEndSeq = resolveGridKeys(config: config, baseRegion: baseRegion, target: doneZoneTarget, depth: 2)

        var frames: [ShowcaseFrame] = []
        let gridVM = GridPointerViewModel()
        gridVM.screenQuartzRect = baseRegion
        gridVM.showGrid = config.showGrid
        gridVM.showDiagonals = config.showDiagonals
        gridVM.monitorCount = 1

        var ws = GridWorkspaceState()
        var cursorPos = idlePointer

        func emit(
            durationMs: Int,
            overlayVisible: Bool,
            overlayOpacity: CGFloat = 1.0,
            keyPill: (tag: String?, keys: [KeyID], label: String, pressed: Bool)? = nil,
            grabbing: Bool = false,
            ripple: (point: CGPoint, progress: CGFloat, isRightClick: Bool)? = nil,
            fadeVeil: CGFloat = 0,
            sampleTag: String? = nil
        ) throws {
            let scene = ZStack {
                GridWorkspaceBackdrop(
                    size: canvasSize,
                    language: language,
                    state: ws
                )

                if overlayVisible && overlayOpacity > 0.01 {
                    GridPointerOverlayView(viewModel: gridVM)
                        .frame(width: canvasSize.width, height: canvasSize.height)
                        .opacity(overlayOpacity)
                }

                if let pill = keyPill {
                    VStack {
                        HStack {
                            Spacer()
                            ShowcaseRemoteKeyPill(
                                gestureTag: pill.tag,
                                keys: pill.keys,
                                actionLabel: pill.label,
                                pressed: pill.pressed
                            )
                            .padding(.top, 56)
                            .padding(.trailing, 20)
                        }
                        Spacer()
                    }
                }

                ShowcasePointerOverlay(
                    position: cursorPos,
                    grabbing: grabbing,
                    ripple: ripple
                )

                if fadeVeil > 0.001 {
                    Color(white: 0.96).opacity(fadeVeil)
                }
            }
            .overlay(
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
            )
            .frame(width: canvasSize.width, height: canvasSize.height)
            .clipped()
            .environment(\.locale, language.locale)
            .transaction { $0.disablesAnimations = true }

            let cg = try KeymoteShowcaseCLI.renderSwiftUI(scene, size: canvasSize, scale: 1.0)
            frames.append(ShowcaseFrame(image: cg, durationMs: durationMs, sampleTag: sampleTag))
        }

        func syncGridVM(from engine: GridPointerEngine, hint: String? = nil) {
            gridVM.isVisible = true
            gridVM.region = engine.region
            gridVM.displayStep = engine.currentDisplayStep
            gridVM.clickAction = engine.clickAction
            gridVM.dragStartPoint = engine.dragStartPoint
            gridVM.actionHintText = hint
        }

        func emitCursorGlide(
            from start: CGPoint,
            to end: CGPoint,
            steps: Int,
            stepMs: Int,
            isRightClick: Bool,
            grabbing: Bool = false,
            onMove: ((CGPoint, CGFloat) -> Void)? = nil,
            onLand: (() -> Void)? = nil,
            keyPill: (tag: String?, keys: [KeyID], label: String, pressed: Bool)? = nil
        ) throws {
            for s in 1...steps {
                let p = easeOutCubic(CGFloat(s) / CGFloat(steps))
                let pt = curvedPoint(from: start, to: end, t: p, bend: -0.08)
                cursorPos = pt
                onMove?(pt, p)
                try emit(durationMs: stepMs, overlayVisible: false, keyPill: keyPill, grabbing: grabbing)
            }
            onLand?()
            // Click ripple bloom (5 frames)
            for r in 1...5 {
                let rp = CGFloat(r) / 5.0
                try emit(
                    durationMs: 42,
                    overlayVisible: false,
                    keyPill: keyPill.map { ($0.tag, $0.keys, $0.label, false) },
                    grabbing: false,
                    ripple: (point: end, progress: rp, isRightClick: isRightClick)
                )
            }
        }

        let holdTag = isZH ? "长按" : "Hold"
        let openLabel = isZH ? "网格指针" : "Grid Pointer"
        let cropLabel = isZH ? "裁剪区域" : "Zoom Grid"
        let clickLabel = isZH ? "直达点击" : "Click"
        let rightLabel = isZH ? "切换右键" : "Right Click"
        let dragLabel = isZH ? "拖拽模式" : "Drag Mode"

        // --- Opening resting frame ---
        try emit(durationMs: 240, overlayVisible: false, sampleTag: "00_idle")

        // =====================================================================
        // Scene 1: Precision Left Click on tiny checkbox (4 crops + OK)
        // =====================================================================
        var eng = GridPointerEngine(config: config, initialRegion: baseRegion)
        syncGridVM(from: eng, hint: eng.clickAction.displayLabel(dragStartPicked: false))
        try emit(
            durationMs: 280,
            overlayVisible: true,
            keyPill: (holdTag, [.ok], openLabel, true),
            sampleTag: "01_open_8x8"
        )

        var pressedKeys: [KeyID] = []
        for (idx, k) in clickSeq.keys.enumerated() {
            let prevRegion = eng.region
            _ = eng.handleKeyDown(k)
            pressedKeys.append(k)
            syncGridVM(from: eng, hint: nil)
            let targetRegion = eng.region
            gridVM.region = lerpRegion(prevRegion, targetRegion, t: 0.55)
            try emit(
                durationMs: 40,
                overlayVisible: true,
                keyPill: (nil, pressedKeys, cropLabel, true)
            )
            gridVM.region = targetRegion
            try emit(
                durationMs: idx == clickSeq.keys.count - 1 ? 240 : 150,
                overlayVisible: true,
                keyPill: (nil, pressedKeys, cropLabel, false),
                sampleTag: idx == 2 ? "02_zoom_4x4" : nil
            )
        }

        // Direct OK click -> glide cursor -> tick checkbox
        let clickLand = CGPoint(x: eng.region.center.x, y: eng.region.center.y)
        try emit(
            durationMs: 80,
            overlayVisible: true,
            keyPill: (nil, [.ok], clickLabel, true)
        )
        try emitCursorGlide(
            from: cursorPos,
            to: clickLand,
            steps: 6,
            stepMs: 32,
            isRightClick: false,
            onLand: {
                ws.task1Checked = true
                ws.task1Flash = 1.0
                ws.doneCount = 1
            },
            keyPill: (nil, [.ok], clickLabel, false)
        )
        ws.task1Flash = 0
        try emit(durationMs: 360, overlayVisible: false, sampleTag: "03_checked")

        // =====================================================================
        // Scene 2: Wide Target Right Click -> ONLY 2 crops + OK Direct!
        // =====================================================================
        eng = GridPointerEngine(config: config, initialRegion: baseRegion)
        _ = eng.handleKeyDown(.volDown) // nextActionAltKey: .left -> .right
        assert(eng.clickAction == .right, "Expected .right click action after volDown")
        syncGridVM(from: eng, hint: eng.clickAction.displayLabel(dragStartPicked: false))
        try emit(
            durationMs: 260,
            overlayVisible: true,
            keyPill: (nil, [.volDown], rightLabel, true),
            sampleTag: "04_right_mode"
        )

        pressedKeys = []
        for k in rightSeq.keys {
            _ = eng.handleKeyDown(k)
            pressedKeys.append(k)
            syncGridVM(from: eng, hint: nil)
            try emit(
                durationMs: 165,
                overlayVisible: true,
                keyPill: (nil, pressedKeys, isZH ? "2 步直达" : "2-Step Crop", true)
            )
        }

        let rightLand = CGPoint(x: eng.region.center.x, y: eng.region.center.y)
        try emitCursorGlide(
            from: cursorPos,
            to: rightLand,
            steps: 5,
            stepMs: 32,
            isRightClick: true,
            onLand: {
                ws.showContextMenu = true
                ws.contextMenuOrigin = rightLand
            },
            keyPill: (nil, [.ok], isZH ? "OK 提前直点" : "Direct OK Click", true)
        )
        try emit(durationMs: 500, overlayVisible: false, sampleTag: "05_context_menu")

        // =====================================================================
        // Scene 3: Large Targets Smooth Drag -> 2 crops + OK (Start) -> 2 crops + OK (Drop)!
        // =====================================================================
        ws.showContextMenu = false
        eng = GridPointerEngine(config: config, initialRegion: baseRegion)
        _ = eng.handleKeyDown(.volUp) // prevActionAltKey: .left -> .drag
        assert(eng.clickAction == .drag, "Expected .drag click action after volUp")
        syncGridVM(from: eng, hint: eng.clickAction.displayLabel(dragStartPicked: false))
        try emit(
            durationMs: 250,
            overlayVisible: true,
            keyPill: (nil, [.volUp], dragLabel, true)
        )

        pressedKeys = []
        for k in dragStartSeq.keys {
            _ = eng.handleKeyDown(k)
            pressedKeys.append(k)
            syncGridVM(from: eng, hint: nil)
            try emit(
                durationMs: 165,
                overlayVisible: true,
                keyPill: (nil, pressedKeys, isZH ? "2 步选起点" : "2-Step Start", true)
            )
        }

        // OK sets Drag Start -> real dashed drag line appears!
        _ = eng.handleKeyDown(.ok)
        let dragStartPt = CGPoint(x: eng.dragStartPoint?.x ?? dragCardTarget.x, y: eng.dragStartPoint?.y ?? dragCardTarget.y)
        syncGridVM(from: eng, hint: eng.clickAction.displayLabel(dragStartPicked: true))
        try emit(
            durationMs: 260,
            overlayVisible: true,
            keyPill: (nil, [.ok], isZH ? "锁定起点" : "Start Locked", true),
            sampleTag: "06_drag_start"
        )

        pressedKeys = []
        for k in dragEndSeq.keys {
            _ = eng.handleKeyDown(k)
            pressedKeys.append(k)
            syncGridVM(from: eng, hint: nil)
            try emit(
                durationMs: 210,
                overlayVisible: true,
                keyPill: (nil, pressedKeys, isZH ? "2 步选落点" : "2-Step Drop", true),
                sampleTag: pressedKeys.count == dragEndSeq.keys.count ? "07_drag_line" : nil
            )
        }

        let dragEndPt = CGPoint(x: eng.region.center.x, y: eng.region.center.y)
        // 1. Glide cursor to card start
        for s in 1...4 {
            let p = easeOutCubic(CGFloat(s) / 4.0)
            cursorPos = curvedPoint(from: cursorPos, to: dragStartPt, t: p, bend: 0.05)
            try emit(durationMs: 32, overlayVisible: false)
        }
        // 2. Grab & smooth drag card into DONE column
        for s in 1...8 {
            let p = easeInOutCubic(CGFloat(s) / 8.0)
            let pt = CGPoint(
                x: dragStartPt.x + (dragEndPt.x - dragStartPt.x) * p,
                y: dragStartPt.y + (dragEndPt.y - dragStartPt.y) * p
            )
            cursorPos = pt
            ws.cardDraggingPos = pt
            try emit(
                durationMs: 34,
                overlayVisible: false,
                keyPill: (nil, [.ok], isZH ? "平滑拖拽" : "Dragging", false),
                grabbing: true
            )
        }
        // 3. Drop into DONE
        ws.cardDraggingPos = nil
        ws.cardInDone = true
        ws.doneCount = 2
        ws.doneFlash = 1.0
        for r in 1...4 {
            try emit(
                durationMs: 40,
                overlayVisible: false,
                ripple: (point: dragEndPt, progress: CGFloat(r) / 4.0, isRightClick: false)
            )
        }
        ws.doneFlash = 0
        try emit(durationMs: 560, overlayVisible: false, sampleTag: "08_done")

        // Subtle 2-frame clean reset veil so loop back to 00_idle is silky smooth
        try emit(durationMs: 65, overlayVisible: false, fadeVeil: 0.45)
        ws = GridWorkspaceState()
        cursorPos = idlePointer
        try emit(durationMs: 65, overlayVisible: false, fadeVeil: 0.25)

        return frames
    }

    private static func resolveGridKeys(
        config: GridPointerConfig,
        baseRegion: GridRegion,
        target: CGPoint,
        depth: Int
    ) -> (keys: [KeyID], landing: CGPoint) {
        var eng = GridPointerEngine(config: config, initialRegion: baseRegion)
        var picked: [KeyID] = []
        let targetX = Double(target.x)
        let targetY = Double(target.y)

        for _ in 0..<depth {
            let r = eng.region
            let isRight = targetX >= (r.x + r.width / 2.0)
            let isBottom = targetY >= (r.y + r.height / 2.0)
            // Matches GridPointerConfig.defaultQuadStage: [0: up (TL), 1: right (TR), 2: left (BL), 3: down (BR)]
            let key: KeyID = switch (isBottom, isRight) {
            case (false, false): .up
            case (false, true):  .right
            case (true, false):  .left
            case (true, true):   .down
            }
            picked.append(key)
            _ = eng.handleKeyDown(key)
        }
        return (picked, CGPoint(x: eng.region.center.x, y: eng.region.center.y))
    }

    // =========================================================================
    // 2. Virtual Keyboard (`virtual-keyboard[-en].webp`) — 1200×675 Modifier & Shortcut Showcase
    // =========================================================================

    struct VKEditorState {
        var line1: String
        var line1Selected: Bool = false
        var line2: String? = nil
        var line2BoldHighlight: Bool = false
        var line2CaretInside: (prefix: String, suffix: String)? = nil
        var shortcutToast: String? = nil
    }

    static func renderVirtualKeyboardFrames(language: ResolvedLanguage) throws -> [ShowcaseFrame] {
        let isZH = (language == .zhHans)
        let config = VirtualKeyboardConfig.rc003Default()
        var engine = VirtualKeyboardEngine(config: config)
        let holdKeys: [ModifierKey: KeyID] = [
            config.backHoldModifier: config.backspaceKey,
            config.homeHoldModifier: config.spaceKey,
            config.prevPageHoldModifier: config.prevPageKey,
            config.nextPageHoldModifier: config.nextPageKey,
        ]
        let vkVM = VirtualKeyboardViewModel(initialSnapshot: engine.snapshot, modifierHoldKeys: holdKeys)
        vkVM.inputSourceLabel = "ABC"
        vkVM.isChineseInputMode = false

        var frames: [ShowcaseFrame] = []
        var nowNs: UInt64 = 1_000_000_000
        let initialLine = isZH ? "Keymote v1.0 · 单手无线控制 macOS" : "Keymote v1.0 · One-handed macOS control"
        var editor = VKEditorState(line1: initialLine)
        var panelOpacity: CGFloat = 1.0
        var panelOffsetY: CGFloat = 0

        func stepClock(_ ms: Int) {
            nowNs &+= UInt64(ms) &* 1_000_000
        }

        func tapKey(_ key: KeyID) {
            _ = engine.handle(.keyEdge(.init(key: key, kind: .down, timestampNs: nowNs)))
            stepClock(45)
            _ = engine.handle(.keyEdge(.init(key: key, kind: .up, timestampNs: nowNs)))
            stepClock(45)
        }

        func holdPhysicalKey(_ key: KeyID) {
            _ = engine.handle(.keyEdge(.init(key: key, kind: .down, timestampNs: nowNs)))
            stepClock(config.physicalHoldMs + 20)
            _ = engine.handle(.timerFired(.physicalHold, atNs: nowNs))
            stepClock(30)
            _ = engine.handle(.keyEdge(.init(key: key, kind: .up, timestampNs: nowNs)))
            stepClock(40)
        }

        func moveCursor(toRow targetRow: Int, col targetCol: Int) throws {
            var guardSteps = 0
            while (engine.snapshot.cursorRow != targetRow || engine.snapshot.cursorCol != targetCol) && guardSteps < 14 {
                let dir: KeyID
                if engine.snapshot.cursorRow > targetRow {
                    dir = .up
                } else if engine.snapshot.cursorRow < targetRow {
                    dir = .down
                } else if engine.snapshot.cursorCol > targetCol {
                    dir = .left
                } else {
                    dir = .right
                }
                tapKey(dir)
                guardSteps += 1
            }
        }

        func emit(
            durationMs: Int,
            keyPill: (tag: String?, keys: [KeyID], label: String, pressed: Bool)? = nil,
            sampleTag: String? = nil
        ) throws {
            let snap = engine.snapshot
            vkVM.snapshot = snap
            let panelSize = VKMetrics.panelSize(rows: snap.rows, cols: snap.cols)

            let scene = ZStack(alignment: .bottom) {
                VirtualKeyboardEditorBackdrop(
                    size: canvasSize,
                    language: language,
                    editor: editor,
                    isChineseIME: vkVM.isChineseInputMode,
                    activeModBadges: snap.activeModifiers.map { badge in
                        (label: badge.modifier.shortSymbol, isLocked: badge.state == .locked)
                    }
                )

                if let pill = keyPill {
                    VStack {
                        HStack {
                            Spacer()
                            ShowcaseRemoteKeyPill(
                                gestureTag: pill.tag,
                                keys: pill.keys,
                                actionLabel: pill.label,
                                pressed: pill.pressed
                            )
                            .padding(.top, 40)
                            .padding(.trailing, 24)
                        }
                        Spacer()
                    }
                }

                VirtualKeyboardOverlayView(viewModel: vkVM)
                    .frame(width: panelSize.width, height: panelSize.height)
                    .offset(y: 26 + panelOffsetY)
                    .opacity(panelOpacity)
            }
            .overlay(
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
            )
            .frame(width: canvasSize.width, height: canvasSize.height)
            .clipped()
            .environment(\.locale, language.locale)
            .transaction { $0.disablesAnimations = true }

            let cg = try KeymoteShowcaseCLI.renderSwiftUI(scene, size: canvasSize, scale: 1.0)
            frames.append(ShowcaseFrame(image: cg, durationMs: durationMs, sampleTag: sampleTag))
        }

        let tapTag = isZH ? "单击" : "Tap"
        let holdTag = isZH ? "长按" : "Hold"

        // --- Beat 0: Tap TV opens Virtual Keyboard ---
        panelOpacity = 0.0; panelOffsetY = 18
        try emit(durationMs: 200, keyPill: (tapTag, [.tv], isZH ? "虚拟键盘" : "Virtual Keyboard", true))
        panelOpacity = 0.65; panelOffsetY = 6
        try emit(durationMs: 50, keyPill: (tapTag, [.tv], isZH ? "虚拟键盘" : "Virtual Keyboard", true))
        panelOpacity = 1.0; panelOffsetY = 0
        try emit(durationMs: 320, keyPill: (tapTag, [.tv], isZH ? "虚拟键盘" : "Virtual Keyboard", false), sampleTag: "01_open_input")

        // --- Beat 1: Sticky L⌘ (Hold Home) + A -> ⌘A Select All (auto-consumes!) ---
        holdPhysicalKey(.home) // L⌘ -> Sticky (warm sand)
        vkVM.hintText = isZH ? "左 ⌘ · 粘滞修饰键" : "Left ⌘ · Sticky Modifier"
        try emit(durationMs: 420, keyPill: (holdTag, [.home], isZH ? "左 ⌘ 粘滞" : "Sticky L⌘", true), sampleTag: "02_sticky_cmd")
        vkVM.hintText = nil

        // Jump left to 'a' (row 2, col 0) in 2 clean frames
        tapKey(.left); tapKey(.left)
        try emit(durationMs: 110, keyPill: (nil, [.left], isZH ? "移至 A" : "Move to A", true))
        try moveCursor(toRow: 2, col: 0)
        try emit(durationMs: 140, keyPill: (nil, [.left], isZH ? "移至 A" : "Move to A", false))

        // OK triggers ⌘A -> selects full line & auto-consumes sticky L⌘!
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
        editor.line1Selected = true
        editor.shortcutToast = isZH ? "⌘A · 全选" : "⌘A · Select All"
        try emit(durationMs: 140, keyPill: (nil, [.ok], "⌘A", true))
        stepClock(60)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
        try emit(durationMs: 440, keyPill: (nil, [.ok], isZH ? "⌘A（粘滞自动释放）" : "⌘A (Auto-Cleared)", false), sampleTag: "03_cmd_a")

        // --- Beat 2: Locked L⌘ (2× Hold Home) -> Chain ⌘C + ⌘V without re-latching! ---
        holdPhysicalKey(.home) // Off -> Sticky
        try emit(durationMs: 140, keyPill: (holdTag, [.home], isZH ? "左 ⌘ 粘滞" : "Sticky L⌘", true))
        holdPhysicalKey(.home) // Sticky -> Locked (slate-ice blue!)
        vkVM.hintText = isZH ? "左 ⌘ · 已锁定（连续组合键）" : "Left ⌘ · Locked (Multi-Chord)"
        try emit(durationMs: 500, keyPill: (holdTag, [.home], isZH ? "左 ⌘ 锁定" : "Lock L⌘", true), sampleTag: "04_locked_cmd")
        vkVM.hintText = nil

        // Move to 'c' (row 3, col 2) -> OK sends ⌘C (L⌘ stays LOCKED!)
        try moveCursor(toRow: 3, col: 2)
        try emit(durationMs: 130, keyPill: (nil, [.down, .right], "⌘C", false))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
        editor.shortcutToast = isZH ? "⌘C · 已复制" : "⌘C · Copied"
        try emit(durationMs: 140, keyPill: (nil, [.ok], isZH ? "⌘C（左 ⌘ 保持锁定）" : "⌘C (L⌘ Stays Locked)", true))
        stepClock(60)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
        try emit(durationMs: 320, keyPill: (nil, [.ok], isZH ? "⌘C · 已复制" : "⌘C · Copied", false))

        // Move right 1 step to 'v' (row 3, col 3) -> OK sends ⌘V (duplicates line!)
        tapKey(.right)
        try emit(durationMs: 120, keyPill: (nil, [.right], "⌘V", true))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
        editor.line1Selected = false
        editor.line2 = initialLine
        editor.shortcutToast = isZH ? "⌘V · 已粘贴" : "⌘V · Pasted"
        try emit(durationMs: 140, keyPill: (nil, [.ok], "⌘V", true))
        stepClock(60)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
        try emit(durationMs: 420, keyPill: (nil, [.ok], isZH ? "⌘V · 连续粘贴" : "⌘V · Chained Paste", false), sampleTag: "05_locked_paste")

        // Unlock L⌘ (Locked -> Off)
        holdPhysicalKey(.home)

        // --- Beat 3: Stackable Multi-Modifiers (L⌘ + L⇧ via Hold Home + Hold Vol+) -> ⇧⌘Z ---
        holdPhysicalKey(.home)  // L⌘ Sticky
        holdPhysicalKey(.volUp) // L⇧ Sticky -> BOTH lit simultaneously!
        vkVM.hintText = isZH ? "可自由叠加：左 ⌘ + 左 ⇧" : "Stackable: Left ⌘ + Left ⇧"
        try emit(durationMs: 560, keyPill: (holdTag, [.home, .volUp], isZH ? "叠加 ⌘ + ⇧" : "Stack L⌘ + L⇧", true), sampleTag: "06_stack_cmd_shift")
        vkVM.hintText = nil

        // Move to 'z' (row 3, col 0) -> OK triggers ⇧⌘Z (both sticky mods auto-consume!)
        try moveCursor(toRow: 3, col: 0)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
        editor.line2BoldHighlight = true
        editor.shortcutToast = isZH ? "⇧⌘Z · 叠加修饰触发" : "⇧⌘Z · Multi-Mod Chord"
        try emit(durationMs: 140, keyPill: (nil, [.ok], "⇧⌘Z", true))
        stepClock(60)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
        try emit(durationMs: 440, keyPill: (nil, [.ok], "⇧⌘Z", false))

        // --- Beat 4: Live CN/EN IME Switch + Symbols Paired Macro + System F-Keys ---
        holdPhysicalKey(.menu)
        vkVM.isChineseInputMode = true
        vkVM.inputSourceLabel = isZH ? "拼" : "中"
        tapKey(.volDown) // Type -> Nav
        tapKey(.volDown) // Nav -> Sym
        try moveCursor(toRow: 3, col: isZH ? 1 : 0)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
        editor.line2BoldHighlight = false
        editor.line2CaretInside = isZH ? ("【", "】") : ("(", ")")
        editor.shortcutToast = isZH ? "成对符号 · 光标置中" : "Paired Macro · Centered"
        vkVM.hintText = isZH ? "中英标点切换 · 成对符号自动置中" : "Live CN/EN Symbols · Auto-Center Pair"
        try emit(durationMs: 140, keyPill: (holdTag, [.menu], isZH ? "符号配对宏" : "Symbol Pair", true))
        stepClock(60)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
        try emit(durationMs: 560, keyPill: (nil, [.ok], isZH ? "成对符号置中" : "Auto-Center Pair", false), sampleTag: "07_sym_pair")
        vkVM.hintText = nil

        // Quick glance at System (F1–F20 + macOS native controls) before clean loop
        tapKey(.volDown) // Sym -> Num
        tapKey(.volDown) // Num -> Sys
        editor.shortcutToast = isZH ? "F1–F20 · 原生系统控制" : "F1–F20 · macOS Controls"
        try emit(durationMs: 540, keyPill: (tapTag, [.volDown], isZH ? "系统功能页" : "System & F-Keys", true), sampleTag: "08_system")

        return frames
    }

    // =========================================================================
    // 3. Tool Palette (`tool-palette[-en].webp`) — 1200×675 Seamless Loop
    // =========================================================================

    static func renderToolPaletteFrames(language: ResolvedLanguage) throws -> [ShowcaseFrame] {
        let isZH = (language == .zhHans)
        let config = ToolPaletteConfig.rc003Default()
        var engine = ToolPaletteEngine(config: config, monitorCount: 2)
        let tpVM = ToolPaletteViewModel(initialSnapshot: engine.snapshot, config: config)

        var frames: [ShowcaseFrame] = []
        var nowNs: UInt64 = 1_000_000_000
        var volumeLevel: Int? = nil
        var panelOpacity: CGFloat = 1.0
        var panelScale: CGFloat = 1.0

        func stepClock(_ ms: Int) {
            nowNs &+= UInt64(ms) &* 1_000_000
        }

        func tapKey(_ key: KeyID) {
            _ = engine.handle(.keyEdge(.init(key: key, kind: .down, timestampNs: nowNs)))
            stepClock(45)
            _ = engine.handle(.keyEdge(.init(key: key, kind: .up, timestampNs: nowNs)))
            stepClock(45)
        }

        func emit(
            durationMs: Int,
            keyPill: (tag: String?, keys: [KeyID], label: String, pressed: Bool)? = nil,
            sampleTag: String? = nil
        ) throws {
            let snap = engine.snapshot
            tpVM.snapshot = snap
            let panelSize = ToolPaletteMetrics.panelSize(columns: snap.columns, itemCount: snap.items.count)

            let scene = ZStack {
                ShowcasePaperDesktopBackdrop(
                    size: canvasSize,
                    language: language,
                    showBackgroundWindows: true,
                    highlightMenuBarIcon: false
                )

                // Soft dim veil behind floating dark palette for clean editorial contrast
                Color.black.opacity(0.08 * panelOpacity)

                ToolPaletteOverlayView(viewModel: tpVM)
                    .frame(width: panelSize.width, height: panelSize.height)
                    .scaleEffect(panelScale)
                    .opacity(panelOpacity)

                if let pill = keyPill {
                    VStack {
                        HStack {
                            Spacer()
                            ShowcaseRemoteKeyPill(
                                gestureTag: pill.tag,
                                keys: pill.keys,
                                actionLabel: pill.label,
                                pressed: pill.pressed
                            )
                            .padding(.top, 40)
                            .padding(.trailing, 24)
                        }
                        Spacer()
                    }
                }

                // Live monochrome macOS-style Volume HUD bar during stay-open repeat
                if let vol = volumeLevel {
                    VStack {
                        Spacer()
                        ShowcaseVolumeOSDPill(levelPercent: vol, language: language)
                            .padding(.bottom, 28)
                    }
                }
            }
            .overlay(
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
            )
            .frame(width: canvasSize.width, height: canvasSize.height)
            .clipped()
            .environment(\.locale, language.locale)
            .transaction { $0.disablesAnimations = true }

            let cg = try KeymoteShowcaseCLI.renderSwiftUI(scene, size: canvasSize, scale: 1.0)
            frames.append(ShowcaseFrame(image: cg, durationMs: durationMs, sampleTag: sampleTag))
        }

        let doubleTapTag = isZH ? "双击" : "2×"

        // --- Beat 1: Double-Tap TV opens Group 1 (System) ---
        panelOpacity = 0.0; panelScale = 0.96
        try emit(durationMs: 180, keyPill: (doubleTapTag, [.tv], isZH ? "快捷工具盘" : "Tool Palette", true))
        panelOpacity = 0.65; panelScale = 0.985
        try emit(durationMs: 50, keyPill: (doubleTapTag, [.tv], isZH ? "快捷工具盘" : "Tool Palette", true))
        panelOpacity = 1.0; panelScale = 1.0
        try emit(durationMs: 460, keyPill: (doubleTapTag, [.tv], isZH ? "快捷工具盘" : "Tool Palette", false), sampleTag: "01_system")

        // D-Pad moves across System cards
        tapKey(.right)
        try emit(durationMs: 240, keyPill: (nil, [.right], isZH ? "选择动作" : "Navigate", true))
        tapKey(.down)
        try emit(durationMs: 320, keyPill: (nil, [.down], isZH ? "选择动作" : "Navigate", true))

        // --- Beat 2: Vol- switches to Group 2 (Window) ---
        tapKey(.volDown)
        try emit(durationMs: 460, keyPill: (nil, [.volDown], isZH ? "窗口分组" : "Window Group", true), sampleTag: "02_window")
        tapKey(.right)
        try emit(durationMs: 260, keyPill: (nil, [.right], isZH ? "右侧空间" : "Right Space", true))

        // --- Beat 3: Vol- switches to Group 3 (Apps) ---
        tapKey(.volDown)
        try emit(durationMs: 460, keyPill: (nil, [.volDown], isZH ? "常用应用" : "Apps Group", true), sampleTag: "03_apps")
        tapKey(.right)
        try emit(durationMs: 240, keyPill: (nil, [.right], "Safari", true))
        tapKey(.right)
        try emit(durationMs: 280, keyPill: (nil, [.right], isZH ? "终端" : "Terminal", true))

        // --- Beat 4: Vol- switches to Group 4 (Audio & IME) + Stay-Open Repeat on Vol+ ---
        tapKey(.volDown)
        try emit(durationMs: 380, keyPill: (nil, [.volDown], isZH ? "音画与输入" : "Audio & IME", true))
        // Deterministically navigate by (row, col) to 'vol_up' (stay-open card) since left/right wraps within a row
        if let targetIdx = engine.snapshot.items.firstIndex(where: { $0.id == "vol_up" }) {
            let cols = max(1, engine.snapshot.columns)
            let targetRow = targetIdx / cols
            let targetCol = targetIdx % cols
            var guardSteps = 0
            while engine.snapshot.selectedIndex != targetIdx && guardSteps < 9 {
                let curRow = engine.snapshot.selectedIndex / cols
                let curCol = engine.snapshot.selectedIndex % cols
                let moveKey: KeyID
                if curRow > targetRow {
                    moveKey = .up
                } else if curRow < targetRow {
                    moveKey = .down
                } else if curCol < targetCol {
                    moveKey = .right
                } else {
                    moveKey = .left
                }
                tapKey(moveKey)
                guardSteps += 1
                try emit(durationMs: 160, keyPill: (nil, [moveKey], isZH ? "音量加" : "Vol +", true))
            }
        }
        try emit(durationMs: 280, keyPill: (nil, [.ok], isZH ? "音量加 · 保持打开" : "Vol + · Stay Open", false), sampleTag: "04_audio_vol")

        // 3 consecutive OK taps while Tool Palette STAYS OPEN!
        for (idx, vol) in [60, 70, 80].enumerated() {
            _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: nowNs)))
            volumeLevel = vol
            try emit(
                durationMs: 140,
                keyPill: (nil, [.ok], isZH ? "保持打开连发 (\(vol)%)" : "Stay-Open Repeat (\(vol)%)", true),
                sampleTag: idx == 2 ? "05_stay_open_repeat" : nil
            )
            stepClock(80)
            _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: nowNs)))
            try emit(
                durationMs: idx == 2 ? 640 : 190,
                keyPill: (nil, [.ok], isZH ? "保持打开连发 (\(vol)%)" : "Stay-Open Repeat (\(vol)%)", false)
            )
        }

        // Clean wrap back to Group 1
        volumeLevel = nil
        tapKey(.volDown)
        try emit(durationMs: 240, keyPill: (nil, [.volDown], isZH ? "循环回系统组" : "Loop to System", false))

        return frames
    }

    // MARK: - Math Helpers

    private static func easeOutCubic(_ t: CGFloat) -> CGFloat {
        let clamped = max(0, min(1, t))
        return 1 - pow(1 - clamped, 3)
    }

    private static func easeInOutCubic(_ t: CGFloat) -> CGFloat {
        let clamped = max(0, min(1, t))
        return clamped < 0.5
            ? 4 * clamped * clamped * clamped
            : 1 - pow(-2 * clamped + 2, 3) / 2
    }

    private static func curvedPoint(from start: CGPoint, to end: CGPoint, t: CGFloat, bend: CGFloat) -> CGPoint {
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let ctrl = CGPoint(x: mid.x - dy * bend, y: mid.y + dx * bend)
        let u = 1 - t
        return CGPoint(
            x: u * u * start.x + 2 * u * t * ctrl.x + t * t * end.x,
            y: u * u * start.y + 2 * u * t * ctrl.y + t * t * end.y
        )
    }

    private static func lerpRegion(_ a: GridRegion, _ b: GridRegion, t: Double) -> GridRegion {
        GridRegion(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t
        )
    }
}

// MARK: - Grid Pointer Interactive Paper Workspace Backdrop (Clickey-inspired CrAnE Monochrome)

private struct GridWorkspaceBackdrop: View {
    let size: CGSize
    let language: ResolvedLanguage
    let state: ShowcaseAnimatedScenes.GridWorkspaceState

    private var isZH: Bool { language == .zhHans }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: 0.985)

            VStack(spacing: 0) {
                // Top workspace header bar (46pt)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(white: 0.92))
                        .frame(width: 22, height: 22)
                        .overlay(
                            KeymoteMarkIcon(size: 12, outline: true)
                                .foregroundStyle(Color(white: 0.22))
                        )

                    Text(isZH ? "Keymote 工作台" : "Keymote Workspace")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(white: 0.12))

                    Text("main")
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color(white: 0.54))

                    Spacer()

                    Text(isZH ? "6 级 3+2+1 四叉树" : "6-Level 3+2+1 Quadtree")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(white: 0.48))

                    Text(isZH ? "\(state.doneCount) / 2 完成" : "\(state.doneCount) / 2 Done")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(white: 0.16))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color(white: 0.93))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                                )
                        )
                }
                .padding(.horizontal, 24)
                .frame(height: 46)
                .background(Color.white)

                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .frame(height: 1)

                // 3-Column CrAnE Workspace Grid
                HStack(spacing: 0) {
                    // Column 1: CHECKLIST (450pt)
                    VStack(alignment: .leading, spacing: 0) {
                        columnHeader(isZH ? "待办清单" : "CHECKLIST", count: "3")
                        taskRow(
                            title: isZH ? "审批 PR #42 — 四叉树引擎" : "Approve PR #42 — Grid Engine",
                            subtitle: isZH ? "精准左键 · 4 步命中 22px 选框" : "left click · 4-step precision target",
                            checked: state.task1Checked,
                            flash: state.task1Flash
                        )
                        dividerLine
                        taskRow(
                            title: isZH ? "核对遮罩对比度预设" : "Review overlay contrast presets",
                            subtitle: isZH ? "右键菜单 · 2 步裁剪 + OK 提前直点" : "right click · 2 steps + OK direct",
                            checked: false,
                            flash: 0
                        )
                        dividerLine
                        taskRow(
                            title: isZH ? "校验 macOS 本地签名与自检" : "Verify macOS signing & self-test",
                            subtitle: isZH ? "102 项单元测试全通过" : "102 Swift Testing unit tests",
                            checked: false,
                            flash: 0
                        )
                        Spacer()
                        HStack {
                            Text(isZH ? "平滑光标滑行 · 220 ms" : "Smooth Glide · 220 ms")
                            Spacer()
                            Text(isZH ? "OK = 随时直达执行" : "OK = Direct Anytime")
                        }
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color(white: 0.52))
                        .padding(.horizontal, 28)
                        .padding(.bottom, 22)
                    }
                    .frame(width: 450)

                    Rectangle()
                        .fill(Color.black.opacity(0.08))
                        .frame(width: 1)

                    // Column 2: IN PROGRESS (390pt, card aligned to 4×4 cell (2,1) center (750, 253) for 2-step grab!)
                    VStack(alignment: .leading, spacing: 0) {
                        columnHeader(isZH ? "进行中" : "IN PROGRESS", count: state.cardInDone ? "0" : "1")

                        if !state.cardInDone && state.cardDraggingPos == nil {
                            releaseCard(lifted: false)
                                .padding(.horizontal, 24)
                                .padding(.top, 78)
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.10), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                .frame(height: 126)
                                .padding(.horizontal, 24)
                                .padding(.top, 78)
                        }
                        Spacer()
                    }
                    .frame(width: 390)

                    // Column 3: DONE (359pt, drop zone aligned to 4×4 cell (3,1) center (1050, 253) for 2-step drop!)
                    VStack(alignment: .leading, spacing: 0) {
                        columnHeader(isZH ? "已完成" : "DONE", count: state.cardInDone ? "1" : "0")

                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(state.doneFlash > 0 ? Color.black.opacity(0.04) : Color(white: 0.968))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            Color.black.opacity(state.cardInDone ? 0.16 : 0.12),
                                            style: StrokeStyle(lineWidth: 1.2, dash: state.cardInDone ? [] : [5, 4])
                                        )
                                )

                            if state.cardInDone {
                                VStack {
                                    releaseCard(lifted: false, completed: true)
                                        .padding(14)
                                    Spacer()
                                }
                            } else {
                                Text(isZH ? "拖拽放置区" : "Drop Zone")
                                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Color(white: 0.56))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 22)
                        .padding(.top, 10)
                        .padding(.bottom, 28)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            // Floating macOS Right-Click Context Menu (Scene 2)
            if state.showContextMenu {
                VStack(alignment: .leading, spacing: 2) {
                    contextMenuItem(isZH ? "置顶任务" : "Pin to Top", icon: "pin", highlighted: true)
                    contextMenuItem(isZH ? "创建副本" : "Duplicate", icon: "plus.square.on.square", highlighted: false)
                    Rectangle().fill(Color.black.opacity(0.08)).frame(height: 0.75).padding(.vertical, 3)
                    contextMenuItem(isZH ? "归档条目" : "Archive Item", icon: "archivebox", highlighted: false)
                }
                .padding(5)
                .frame(width: 174)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(0.18), radius: 16, x: 0, y: 8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.8)
                        )
                )
                .position(x: state.contextMenuOrigin.x + 92, y: state.contextMenuOrigin.y + 56)
            }

            // Floating Dragged Card Ghost (Scene 3)
            if let dragPos = state.cardDraggingPos {
                releaseCard(lifted: true)
                    .frame(width: 310)
                    .position(x: dragPos.x, y: dragPos.y)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func columnHeader(_ title: String, count: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Color(white: 0.44))
            Spacer()
            Text(count)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(white: 0.54))
        }
        .padding(.horizontal, 28)
        .padding(.top, 26)
        .padding(.bottom, 16)
    }

    private func taskRow(title: String, subtitle: String, checked: Bool, flash: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(checked ? Color(white: 0.10) : Color.white)
                    .frame(width: 22, height: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(checked ? Color(white: 0.10) : Color(white: 0.72), lineWidth: 1.2)
                    )
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(checked ? Color(white: 0.50) : Color(white: 0.12))
                    .strikethrough(checked, color: Color(white: 0.55))
                Text(subtitle)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color(white: 0.52))
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(flash > 0 ? Color.black.opacity(0.04 * flash) : Color.clear)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.black.opacity(0.07))
            .frame(height: 1)
            .padding(.horizontal, 28)
    }

    private func releaseCard(lifted: Bool, completed: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(isZH ? "两段式拖拽" : "TWO-STAGE DRAG")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.48))
                Spacer()
                if completed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(white: 0.18))
                } else {
                    Text("#12")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(white: 0.56))
                }
            }

            Text(isZH ? "发布 Keymote v1.0" : "Ship Keymote v1.0")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(white: 0.10))

            Text(isZH ? "遥控器单手选起点与落点，自动平滑拖放。" : "Pick start & drop targets with the D-Pad.")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(Color(white: 0.46))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white)
                .shadow(
                    color: Color.black.opacity(lifted ? 0.20 : 0.06),
                    radius: lifted ? 18 : 6,
                    x: 0,
                    y: lifted ? 10 : 2
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.black.opacity(lifted ? 0.22 : 0.11), lineWidth: lifted ? 1.2 : 1.0)
                )
        )
    }

    private func contextMenuItem(_ title: String, icon: String, highlighted: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 14)
            Text(title)
                .font(.system(size: 12.5, weight: highlighted ? .medium : .regular))
            Spacer()
        }
        .foregroundStyle(highlighted ? Color.white : Color(white: 0.16))
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(highlighted ? Color(white: 0.12) : Color.clear)
        )
    }
}

// MARK: - Virtual Keyboard Live Modifier & Shortcut Editor Backdrop

private struct VirtualKeyboardEditorBackdrop: View {
    let size: CGSize
    let language: ResolvedLanguage
    let editor: ShowcaseAnimatedScenes.VKEditorState
    let isChineseIME: Bool
    let activeModBadges: [(label: String, isLocked: Bool)]

    private var isZH: Bool { language == .zhHans }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ShowcasePaperDesktopBackdrop(
                size: size,
                language: language,
                showBackgroundWindows: false,
                highlightMenuBarIcon: false
            )

            // Crisp monochrome Notes / Draft window showcasing modifier-driven shortcuts
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 1.0, green: 0.373, blue: 0.341)).frame(width: 10, height: 10)
                    Circle().fill(Color(red: 0.996, green: 0.737, blue: 0.180)).frame(width: 10, height: 10)
                    Circle().fill(Color(red: 0.157, green: 0.784, blue: 0.251)).frame(width: 10, height: 10)

                    Spacer()

                    Text(isZH ? "备忘录 — 修饰键与快捷组合（无焦点浮窗）" : "Notes — Modifier Chords & Shortcuts (Non-Activating)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(white: 0.22))

                    Spacer()

                    Text(isChineseIME ? (isZH ? "拼音 · 中文标点" : "Pinyin · CN") : "ABC")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isChineseIME ? Color.white : Color(white: 0.35))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isChineseIME ? Color(white: 0.12) : Color(white: 0.90))
                        )
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Color(white: 0.96))

                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(isZH ? "物理长按直出左修饰（返⌥ · 主⌘ · 音+⇧ · 音-⌃），支持粘滞 / 锁定 / 叠加" : "Hold physical keys for Left ⌥/⌘/⇧/⌃ — Sticky, Locked & Stackable")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(white: 0.48))
                        Spacer()
                        if let toast = editor.shortcutToast {
                            Text(toast)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color(white: 0.12))
                                )
                        }
                    }

                    // Live editor content area responding to ⌘A, ⌘C, ⌘V, ⇧⌘Z, and paired macros
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text("1")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color(white: 0.62))
                                .frame(width: 14, alignment: .trailing)

                            Text(editor.line1)
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(editor.line1Selected ? Color.white : Color(white: 0.10))
                                .padding(.horizontal, editor.line1Selected ? 6 : 0)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(editor.line1Selected ? Color(white: 0.14) : Color.clear)
                                )
                            Spacer()
                        }

                        if let line2 = editor.line2 {
                            HStack(spacing: 10) {
                                Text("2")
                                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Color(white: 0.62))
                                    .frame(width: 14, alignment: .trailing)

                                HStack(spacing: 0) {
                                    Text(line2)
                                        .font(.system(size: 19, weight: editor.line2BoldHighlight ? .semibold : .regular))
                                        .foregroundStyle(Color(white: 0.14))

                                    if let pair = editor.line2CaretInside {
                                        Text(" " + pair.prefix)
                                            .font(.system(size: 19, weight: .semibold))
                                            .foregroundStyle(Color(white: 0.10))
                                        Rectangle()
                                            .fill(Color(white: 0.10))
                                            .frame(width: 2, height: 20)
                                            .padding(.horizontal, 1)
                                        Text(pair.suffix)
                                            .font(.system(size: 19, weight: .semibold))
                                            .foregroundStyle(Color(white: 0.10))
                                    }
                                }
                                .padding(.horizontal, editor.line2BoldHighlight ? 6 : 0)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(editor.line2BoldHighlight ? Color.black.opacity(0.08) : Color.clear)
                                )
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(white: 0.975))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
                            )
                    )

                    HStack(spacing: 8) {
                        Text(isZH ? "焦点始终保留在文档窗口内" : "Editor keeps focus at all times")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(Color(white: 0.54))
                        Spacer()
                        ForEach(Array(activeModBadges.enumerated()), id: \.offset) { _, badge in
                            HStack(spacing: 4) {
                                Text(badge.label)
                                Text(badge.isLocked ? (isZH ? "锁" : "LOCK") : (isZH ? "单" : "1×"))
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .opacity(0.75)
                            }
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.12))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(
                                        badge.isLocked
                                            ? KM.Overlay.signalLocked.opacity(0.38)
                                            : KM.Overlay.signalSticky.opacity(0.38)
                                    )
                            )
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .frame(width: 840, height: 228)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.11), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.09), radius: 16, x: 0, y: 6)
            .offset(x: (size.width - 840) / 2, y: 84)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - Tool Palette Monochrome Volume OSD Feedback Pill

private struct ShowcaseVolumeOSDPill: View {
    let levelPercent: Int
    let language: ResolvedLanguage

    var body: some View {
        let filledBars = max(1, min(10, levelPercent / 10))
        HStack(spacing: 10) {
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)

            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(idx < filledBars ? KM.Overlay.emphasisFill : KM.Overlay.surfaceWellActive)
                        .frame(width: 12, height: 6)
                }
            }

            Text("\(levelPercent)%")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(KM.Overlay.inkSecondary)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .shadow(color: Color.black.opacity(0.24), radius: 14, x: 0, y: 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: 0.9)
                )
        )
    }
}
