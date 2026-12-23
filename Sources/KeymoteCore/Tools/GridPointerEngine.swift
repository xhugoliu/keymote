import Foundation

/// Pure-Swift recursive grid pointer engine ported from Clickey's core `Region` algorithm,
/// tailored for single-thumb 1KRO RC003 control (`U / R / L / D` 2×2 quadtree by default).
public struct GridPoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct GridRegion: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var center: GridPoint {
        GridPoint(x: (x + width / 2.0).rounded(), y: (y + height / 2.0).rounded())
    }
}

/// Curated click actions for RC003 Grid Pointer (short cycle, high utility).
public enum GridClickAction: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case left
    case right
    case doubleLeft
    case moveOnly
    case drag

    public func displayLabel(dragStartPicked: Bool = false) -> String {
        switch self {
        case .left: return "左键"
        case .right: return "右键"
        case .doubleLeft: return "双击"
        case .moveOnly: return "仅移动"
        case .drag: return dragStartPicked ? "拖拽 · 选终点" : "拖拽 · 选起点"
        }
    }
}

public struct GridStageSpec: Codable, Equatable, Hashable, Sendable {
    public var rows: Int
    public var cols: Int
    public var keys: [KeyID]
    public var labels: [String]

    public init(rows: Int, cols: Int, keys: [KeyID], labels: [String]) {
        self.rows = rows
        self.cols = cols
        self.keys = keys
        self.labels = labels
    }
}

public enum GridLayerSpec: Codable, Equatable, Hashable, Sendable {
    case single(GridStageSpec)
    case combo(stage0: GridStageSpec, stage1: GridStageSpec)
}

public struct GridDisplayCell: Equatable, Sendable {
    public let row: Int
    public let col: Int
    public let label: String

    public init(row: Int, col: Int, label: String) {
        self.row = row
        self.col = col
        self.label = label
    }
}

public struct GridDisplayStep: Equatable, Sendable {
    public let rows: Int
    public let cols: Int
    public let labels: [String]
    /// Number of lookahead layers combined into this display grid (e.g. 3 -> 8×8 "LUD", 2 -> 4×4 "UD", 1 -> 2×2 "D").
    public let subGridDepth: Int
    public let baseRows: Int
    public let baseCols: Int
    public let layerIndex: Int
    public let totalLayers: Int

    public init(
        rows: Int,
        cols: Int,
        labels: [String],
        subGridDepth: Int = 1,
        baseRows: Int? = nil,
        baseCols: Int? = nil,
        layerIndex: Int,
        totalLayers: Int
    ) {
        self.rows = rows
        self.cols = cols
        self.labels = labels
        self.subGridDepth = max(1, subGridDepth)
        self.baseRows = baseRows ?? rows
        self.baseCols = baseCols ?? cols
        self.layerIndex = layerIndex
        self.totalLayers = totalLayers
    }
}

public struct GridPointerConfig: Codable, Equatable, Sendable {
    public var layers: [GridLayerSpec]
    /// Leading single-step layers (`0 ..< comboPreviewLayers`) are previewed together
    /// as one multi-character combo grid (e.g. 3 layers -> 8×8 `LUD`, then 4×4 `UD`, then 2×2 `D`).
    public var comboPreviewLayers: Int
    public var actionCycle: [GridClickAction]
    public var showGrid: Bool
    public var showDiagonals: Bool
    public var directClickKey: KeyID
    public var undoKey: KeyID
    public var cancelKey: KeyID
    public var switchActionKey: KeyID
    public var nextActionAltKey: KeyID?
    public var prevActionAltKey: KeyID?
    public var nextMonitorKey: KeyID

    public init(
        layers: [GridLayerSpec],
        comboPreviewLayers: Int = 0,
        actionCycle: [GridClickAction] = [.left, .right, .doubleLeft, .moveOnly, .drag],
        showGrid: Bool = true,
        showDiagonals: Bool = true,
        directClickKey: KeyID = .ok,
        undoKey: KeyID = .back,
        cancelKey: KeyID = .power,
        switchActionKey: KeyID = .home,
        nextActionAltKey: KeyID? = .volDown,
        prevActionAltKey: KeyID? = .volUp,
        nextMonitorKey: KeyID = .menu
    ) {
        self.layers = layers
        self.comboPreviewLayers = max(0, comboPreviewLayers)
        self.actionCycle = actionCycle.isEmpty ? [.left] : actionCycle
        self.showGrid = showGrid
        self.showDiagonals = showDiagonals
        self.directClickKey = directClickKey
        self.undoKey = undoKey
        self.cancelKey = cancelKey
        self.switchActionKey = switchActionKey
        self.nextActionAltKey = nextActionAltKey
        self.prevActionAltKey = prevActionAltKey
        self.nextMonitorKey = nextMonitorKey
    }

    /// Default RC003 single-thumb D-pad `2×2` quadtree (`U / R / L / D`), 6 levels (`1/4096` precision):
    /// - First 3 layers (`0, 1, 2`) render as combo-preview grids: `8×8` (`LUD`) -> `4×4` (`UD`) -> `2×2` (`D`).
    /// - Last 3 layers (`3, 4, 5`) render step-by-step `2×2` (`U / R / L / D`) down to ~23×15 px.
    /// - `OK` clicks the center crosshair immediately at any layer.
    public static func rc003Default() -> GridPointerConfig {
        let quadStage = GridStageSpec(
            rows: 2,
            cols: 2,
            keys: [.up, .right, .left, .down],
            labels: ["U", "R", "L", "D"]
        )
        return GridPointerConfig(
            layers: Array(repeating: .single(quadStage), count: 6),
            comboPreviewLayers: 3
        )
    }
}

public struct GridPointerSnapshot: Equatable, Sendable {
    public let layerIndex: Int
    public let stage: Int
    public let region: GridRegion

    public init(layerIndex: Int, stage: Int, region: GridRegion) {
        self.layerIndex = layerIndex
        self.stage = stage
        self.region = region
    }
}

public enum GridPointerOutcome: Equatable, Sendable {
    case ignored
    case updated(showActionHint: Bool)
    case switchMonitor(nextIndex: Int)
    case dragStartCaptured(point: GridPoint)
    case execute(point: GridPoint, action: GridClickAction, dragStart: GridPoint?)
    case dismissed
}

/// Deterministic state machine for the built-in Grid Pointer tool.
public struct GridPointerEngine: Equatable, Sendable {
    public let config: GridPointerConfig
    public private(set) var monitorIndex: Int
    public private(set) var monitorCount: Int
    public private(set) var baseRegion: GridRegion
    public private(set) var region: GridRegion
    public private(set) var layerIndex: Int = 0
    public private(set) var stage: Int = 0
    public private(set) var history: [GridPointerSnapshot] = []
    public private(set) var clickAction: GridClickAction
    public private(set) var dragStartPoint: GridPoint?
    public private(set) var isDone: Bool = false

    public init(
        config: GridPointerConfig = .rc003Default(),
        initialRegion: GridRegion,
        monitorIndex: Int = 0,
        monitorCount: Int = 1
    ) {
        self.config = config
        self.baseRegion = initialRegion
        self.region = initialRegion
        self.monitorIndex = monitorIndex
        self.monitorCount = max(1, monitorCount)
        self.clickAction = config.actionCycle.first ?? .left
        self.isDone = config.layers.isEmpty
    }

    public static func cropRegion(_ current: GridRegion, rows: Int, cols: Int, index: Int) -> GridRegion {
        let safeRows = max(1, rows)
        let safeCols = max(1, cols)
        let row = index / safeCols
        let col = index % safeCols
        let cellW = current.width / Double(safeCols)
        let cellH = current.height / Double(safeRows)
        return GridRegion(
            x: current.x + Double(col) * cellW,
            y: current.y + Double(row) * cellH,
            width: cellW,
            height: cellH
        )
    }

    public var currentDisplayStep: GridDisplayStep? {
        guard !isDone, layerIndex < config.layers.count else { return nil }
        switch config.layers[layerIndex] {
        case .single(let spec):
            let previewLimit = min(config.comboPreviewLayers, config.layers.count)
            if layerIndex < previewLimit {
                var depth = 0
                var stages: [GridStageSpec] = []
                for idx in layerIndex..<previewLimit {
                    guard case .single(let s) = config.layers[idx] else { break }
                    stages.append(s)
                    depth += 1
                }
                if depth > 1 {
                    return expandMultiLayerPreview(stages: stages, startLayerIndex: layerIndex)
                }
            }
            return GridDisplayStep(
                rows: spec.rows,
                cols: spec.cols,
                labels: spec.labels,
                subGridDepth: 1,
                baseRows: spec.rows,
                baseCols: spec.cols,
                layerIndex: layerIndex,
                totalLayers: config.layers.count
            )
        case .combo(let stage0, let stage1):
            if stage == 0 {
                var labels: [String] = []
                for rLabel in stage1.labels {
                    for cLabel in stage0.labels {
                        labels.append(cLabel + rLabel)
                    }
                }
                return GridDisplayStep(
                    rows: stage1.labels.count,
                    cols: stage0.labels.count,
                    labels: labels,
                    subGridDepth: 1,
                    baseRows: stage1.labels.count,
                    baseCols: stage0.labels.count,
                    layerIndex: layerIndex,
                    totalLayers: config.layers.count
                )
            } else {
                return GridDisplayStep(
                    rows: stage1.rows,
                    cols: stage1.cols,
                    labels: stage1.labels,
                    subGridDepth: 1,
                    baseRows: stage1.rows,
                    baseCols: stage1.cols,
                    layerIndex: layerIndex,
                    totalLayers: config.layers.count
                )
            }
        }
    }

    private func expandMultiLayerPreview(stages: [GridStageSpec], startLayerIndex: Int) -> GridDisplayStep {
        var cells: [(row: Int, col: Int, label: String)] = [(0, 0, "")]
        var totalRows = 1
        var totalCols = 1

        for spec in stages {
            let sr = max(1, spec.rows)
            let sc = max(1, spec.cols)
            var nextCells: [(row: Int, col: Int, label: String)] = []
            nextCells.reserveCapacity(cells.count * sr * sc)

            for cell in cells {
                for r in 0..<sr {
                    for c in 0..<sc {
                        let idx = r * sc + c
                        let piece = idx < spec.labels.count ? spec.labels[idx] : ""
                        nextCells.append((
                            row: cell.row * sr + r,
                            col: cell.col * sc + c,
                            label: cell.label + piece
                        ))
                    }
                }
            }
            cells = nextCells
            totalRows *= sr
            totalCols *= sc
        }

        var ordered = Array(repeating: "", count: totalRows * totalCols)
        for cell in cells {
            let flat = cell.row * totalCols + cell.col
            if flat >= 0 && flat < ordered.count {
                ordered[flat] = cell.label
            }
        }

        let first = stages[0]
        return GridDisplayStep(
            rows: totalRows,
            cols: totalCols,
            labels: ordered,
            subGridDepth: stages.count,
            baseRows: first.rows,
            baseCols: first.cols,
            layerIndex: startLayerIndex,
            totalLayers: config.layers.count
        )
    }

    public mutating func switchToMonitor(index: Int, region newBaseRegion: GridRegion) {
        monitorIndex = index
        baseRegion = newBaseRegion
        region = newBaseRegion
        layerIndex = 0
        stage = 0
        history.removeAll()
        isDone = config.layers.isEmpty
    }

    public mutating func handleKeyDown(_ key: KeyID) -> GridPointerOutcome {
        guard !isDone else { return .ignored }

        if key == config.cancelKey {
            isDone = true
            return .dismissed
        }

        if key == config.undoKey {
            if let prev = history.popLast() {
                region = prev.region
                layerIndex = prev.layerIndex
                stage = prev.stage
                return .updated(showActionHint: false)
            }
            // In drag stage 2 at root, undo returns to picking drag start instead of dismissing.
            if clickAction == .drag, dragStartPoint != nil {
                dragStartPoint = nil
                resetRegionToBase()
                return .updated(showActionHint: true)
            }
            isDone = true
            return .dismissed
        }

        if key == config.switchActionKey || key == config.nextActionAltKey {
            cycleClickAction(step: 1)
            return .updated(showActionHint: true)
        }

        if let prevKey = config.prevActionAltKey, key == prevKey {
            cycleClickAction(step: -1)
            return .updated(showActionHint: true)
        }

        if key == config.nextMonitorKey {
            guard monitorCount > 1 else { return .updated(showActionHint: false) }
            let nextIdx = (monitorIndex + 1) % monitorCount
            return .switchMonitor(nextIndex: nextIdx)
        }

        if key == config.directClickKey {
            return commitTargetPoint(region.center)
        }

        guard let step = activeStageSpec(),
              let keyIdx = step.keys.firstIndex(of: key) else {
            return .ignored
        }

        let nextRegion = Self.cropRegion(region, rows: step.rows, cols: step.cols, index: keyIdx)
        history.append(GridPointerSnapshot(layerIndex: layerIndex, stage: stage, region: region))
        region = nextRegion

        let reachedLeaf = advanceLayerAndStage()
        if reachedLeaf {
            return commitTargetPoint(nextRegion.center)
        }
        return .updated(showActionHint: false)
    }

    // MARK: - Private Helpers

    private mutating func commitTargetPoint(_ point: GridPoint) -> GridPointerOutcome {
        if clickAction == .drag, dragStartPoint == nil {
            dragStartPoint = point
            resetRegionToBase()
            return .dragStartCaptured(point: point)
        }

        let start = dragStartPoint
        isDone = true
        return .execute(point: point, action: clickAction, dragStart: start)
    }

    private mutating func cycleClickAction(step: Int) {
        let cycle = config.actionCycle
        guard !cycle.isEmpty else { return }
        let idx = cycle.firstIndex(of: clickAction) ?? 0
        let count = cycle.count
        let nextIdx = ((idx + step) % count + count) % count
        clickAction = cycle[nextIdx]
        if clickAction != .drag {
            dragStartPoint = nil
        }
    }

    private mutating func resetRegionToBase() {
        region = baseRegion
        layerIndex = 0
        stage = 0
        history.removeAll()
    }

    private func activeStageSpec() -> GridStageSpec? {
        guard layerIndex < config.layers.count else { return nil }
        switch config.layers[layerIndex] {
        case .single(let spec):
            return spec
        case .combo(let stage0, let stage1):
            return stage == 0 ? stage0 : stage1
        }
    }

    /// Advances `(layerIndex, stage)`. Returns `true` when the final layer completes.
    private mutating func advanceLayerAndStage() -> Bool {
        guard layerIndex < config.layers.count else { return true }
        switch config.layers[layerIndex] {
        case .single:
            let nextLayer = layerIndex + 1
            if nextLayer >= config.layers.count {
                return true
            }
            layerIndex = nextLayer
            stage = 0
            return false

        case .combo:
            if stage == 0 {
                stage = 1
                return false
            }
            let nextLayer = layerIndex + 1
            if nextLayer >= config.layers.count {
                return true
            }
            layerIndex = nextLayer
            stage = 0
            return false
        }
    }
}
