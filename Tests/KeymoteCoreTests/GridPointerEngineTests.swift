import Testing
@testable import KeymoteCore

@Suite("GridPointerEngine 网格指针引擎")
struct GridPointerEngineTests {
    private let screen = GridRegion(x: 0, y: 0, width: 1600, height: 1000)

    @Test("默认 5 层 2×2 四叉树（U/R/L/D）裁剪坐标与末层自动点击")
    func fiveLevelQuadtreeCropsAndAutoClicks() {
        var engine = GridPointerEngine(initialRegion: screen)

        // Step 1: R (top-right -> x: 800..1600, y: 0..500)
        #expect(engine.handleKeyDown(.right) == .updated(showActionHint: false))
        #expect(engine.region == GridRegion(x: 800, y: 0, width: 800, height: 500))

        // Step 2: L (bottom-left -> x: 800..1200, y: 250..500)
        #expect(engine.handleKeyDown(.left) == .updated(showActionHint: false))
        #expect(engine.region == GridRegion(x: 800, y: 250, width: 400, height: 250))

        // Step 3: U (top-left -> x: 800..1000, y: 250..375)
        #expect(engine.handleKeyDown(.up) == .updated(showActionHint: false))
        #expect(engine.region == GridRegion(x: 800, y: 250, width: 200, height: 125))

        // Step 4: D (bottom-right -> x: 900..1000, y: 312.5..375)
        #expect(engine.handleKeyDown(.down) == .updated(showActionHint: false))
        #expect(engine.region == GridRegion(x: 900, y: 312.5, width: 100, height: 62.5))

        // Step 5 (leaf): U (top-left -> x: 900..950, y: 312.5..343.75 -> center (925, 328))
        let leaf = engine.handleKeyDown(.up)
        #expect(leaf == .execute(point: GridPoint(x: 925, y: 328), action: .left, dragStart: nil))
        #expect(engine.isDone)
    }

    @Test("任意层按 OK 直接点击当前选框中心；Back 逐步撤销，顶层退出")
    func directClickAndUndoStack() {
        var engine = GridPointerEngine(initialRegion: screen)

        _ = engine.handleKeyDown(.up)
        #expect(engine.region == GridRegion(x: 0, y: 0, width: 800, height: 500))

        // Undo returns to root
        #expect(engine.handleKeyDown(.back) == .updated(showActionHint: false))
        #expect(engine.region == screen)

        // Undo at root dismisses
        #expect(engine.handleKeyDown(.back) == .dismissed)
        #expect(engine.isDone)

        // Direct click at depth 1 clicks center of quadrant immediately
        var engine2 = GridPointerEngine(initialRegion: screen)
        _ = engine2.handleKeyDown(.down) // bottom-right: (800..1600, 500..1000) -> center (1200, 750)
        #expect(engine2.handleKeyDown(.ok) == .execute(point: GridPoint(x: 1200, y: 750), action: .left, dragStart: nil))
    }

    @Test("Home / Vol± 切换 5 态点击动作，并支持两段式拖拽与退回重选起点")
    func actionCycleAndTwoStageDrag() {
        var engine = GridPointerEngine(initialRegion: screen)
        #expect(engine.clickAction == .left)

        #expect(engine.handleKeyDown(.home) == .updated(showActionHint: true))
        #expect(engine.clickAction == .right)

        #expect(engine.handleKeyDown(.home) == .updated(showActionHint: true))
        #expect(engine.clickAction == .doubleLeft)

        #expect(engine.handleKeyDown(.home) == .updated(showActionHint: true))
        #expect(engine.clickAction == .moveOnly)

        #expect(engine.handleKeyDown(.home) == .updated(showActionHint: true))
        #expect(engine.clickAction == .drag)

        // Reverse step via Vol+ returns to moveOnly, then Vol- returns to drag
        #expect(engine.handleKeyDown(.volUp) == .updated(showActionHint: true))
        #expect(engine.clickAction == .moveOnly)
        #expect(engine.handleKeyDown(.volDown) == .updated(showActionHint: true))
        #expect(engine.clickAction == .drag)

        // Stage 1: crop top-left and press OK to capture drag start
        _ = engine.handleKeyDown(.up)
        let startOut = engine.handleKeyDown(.ok)
        #expect(startOut == .dragStartCaptured(point: GridPoint(x: 400, y: 250)))
        #expect(engine.dragStartPoint == GridPoint(x: 400, y: 250))
        #expect(engine.region == screen)
        #expect(!engine.isDone)

        // Back at root of stage 2 clears drag start instead of closing tool
        #expect(engine.handleKeyDown(.back) == .updated(showActionHint: true))
        #expect(engine.dragStartPoint == nil)
        #expect(!engine.isDone)

        // Re-pick start (top-left) then pick end (bottom-right)
        _ = engine.handleKeyDown(.up)
        _ = engine.handleKeyDown(.ok)
        _ = engine.handleKeyDown(.down)
        let finishOut = engine.handleKeyDown(.ok)
        #expect(finishOut == .execute(
            point: GridPoint(x: 1200, y: 750),
            action: .drag,
            dragStart: GridPoint(x: 400, y: 250)
        ))
        #expect(engine.isDone)
    }

    @Test("多屏切换（Menu）与电源键直接取消")
    func multiMonitorAndCancel() {
        var engine = GridPointerEngine(initialRegion: screen, monitorIndex: 0, monitorCount: 2)

        #expect(engine.handleKeyDown(.menu) == .switchMonitor(nextIndex: 1))
        let secondScreen = GridRegion(x: 1600, y: 0, width: 2560, height: 1440)
        engine.switchToMonitor(index: 1, region: secondScreen)
        #expect(engine.monitorIndex == 1)
        #expect(engine.region == secondScreen)

        _ = engine.handleKeyDown(.right)
        #expect(engine.handleKeyDown(.power) == .dismissed)
        #expect(engine.isDone)
    }

    @Test("兼容 Clickey 两步 combo 层模式（先选列再选行）")
    func comboLayerModeWorks() {
        let cols = GridStageSpec(rows: 1, cols: 4, keys: [.left, .up, .down, .right], labels: ["L", "U", "D", "R"])
        let rows = GridStageSpec(rows: 4, cols: 1, keys: [.up, .left, .right, .down], labels: ["U", "L", "R", "D"])
        let config = GridPointerConfig(layers: [.combo(stage0: cols, stage1: rows)])

        var engine = GridPointerEngine(config: config, initialRegion: screen)
        #expect(engine.currentDisplayStep?.rows == 4)
        #expect(engine.currentDisplayStep?.cols == 4)
        #expect(engine.currentDisplayStep?.labels.count == 16)

        // Pick column 0 (L -> x: 0..400), then row 3 (D -> y: 750..1000) -> center (200, 875)
        #expect(engine.handleKeyDown(.left) == .updated(showActionHint: false))
        #expect(engine.region == GridRegion(x: 0, y: 0, width: 400, height: 1000))

        let out = engine.handleKeyDown(.down)
        #expect(out == .execute(point: GridPoint(x: 200, y: 875), action: .left, dragStart: nil))
    }
}
