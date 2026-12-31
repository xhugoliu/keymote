import Foundation

/// Pure, deterministic 1KRO gesture & independent-layer state machine.
/// Contains zero I/O, timers, or macOS APIs; driven solely by `EngineInput` and monotonic timestamps.
public struct KeymoteEngine: Sendable {
    private struct TransientFrame: Equatable, Sendable {
        let layerID: LayerID
        let deadlineNs: UInt64
        var prefixHintVisible: Bool
    }

    private struct PendingDoubleTap: Equatable, Sendable {
        let key: KeyID
        let tapAction: Action?
        let doubleTapAction: Action
        let deadlineNs: UInt64
    }

    private enum PressState: Equatable, Sendable {
        case idle
        case holdingPending(key: KeyID, behavior: KeyBehavior, pressedAtNs: UInt64)
        case holdingRepeat(key: KeyID, action: Action, intervalMs: Int, hasRepeated: Bool)
        case holdingContinuous(key: KeyID, action: ContinuousAction)
        case holdingConsumed(key: KeyID)
    }

    public private(set) var keymap: Keymap
    public private(set) var toolReferences: [HUDToolReference]
    public private(set) var toolFallbackKeys: [ToolID: Set<KeyID>]
    public private(set) var frontmostBundleID: String?
    public private(set) var currentLayerID: LayerID
    public private(set) var activeToolID: ToolID?

    private var transientStack: [TransientFrame] = []
    private var pressState: PressState = .idle
    private var pendingDoubleTap: PendingDoubleTap?
    private var overviewTarget: OverviewTarget?

    public init(
        keymap: Keymap,
        toolReferences: [HUDToolReference] = [
            GridPointerConfig.rc003Default().keymapReference(),
            VirtualKeyboardConfig.rc003Default().keymapReference(),
            ToolPaletteConfig.rc003Default().keymapReference(),
            AppSwitcherConfig.rc003Default().keymapReference(),
        ],
        toolFallbackKeys: [ToolID: Set<KeyID>] = DefaultKeymap.defaultToolFallbackKeys
    ) {
        self.keymap = keymap
        self.toolReferences = toolReferences
        self.toolFallbackKeys = toolFallbackKeys
        self.currentLayerID = keymap.baseLayerID
    }

    public init(profile: KeymoteProfile) {
        self.init(
            keymap: profile.keymap,
            toolReferences: Self.makeToolReferences(for: profile),
            toolFallbackKeys: profile.toolFallbackKeys
        )
    }

    private static func makeToolReferences(for profile: KeymoteProfile) -> [HUDToolReference] {
        [
            profile.gridPointer.keymapReference(),
            profile.virtualKeyboard.keymapReference(),
            profile.toolPalette.keymapReference(),
            profile.appSwitcher.keymapReference(),
        ]
    }

    /// Current read-only HUD state projection.
    public var hudSnapshot: HUDSnapshot {
        buildHUDSnapshot()
    }

    /// Processes one event and returns ordered side effects plus the updated HUD snapshot.
    public mutating func handle(_ input: EngineInput) -> EngineOutput {
        var effects: [EngineEffect] = []

        let prevToolID = activeToolID
        let prevOverviewOpen = (overviewTarget != nil)
        let wasOverlayActive = (prevToolID != nil) || prevOverviewOpen

        switch input {
        case .keyEdge(let edge):
            switch edge.kind {
            case .down:
                handleKeyDown(edge, effects: &effects)
            case .up:
                handleKeyUp(edge, effects: &effects)
            }

        case .timerFired(let kind, let nowNs):
            handleTimerFired(kind, nowNs: nowNs, effects: &effects)

        case .frontmostAppChanged(let bundleID, _):
            // One-shot app-entry switch: ignore redundant notifications for the same app;
            // when entering a different app that matches an appRule, switch to its target layer;
            // when entering an unmatched app, keep the currently selected layer unchanged.
            guard bundleID != frontmostBundleID else { break }
            frontmostBundleID = bundleID
            if let bundleID, let matchedID = matchedAppLayerID(for: bundleID) {
                currentLayerID = matchedID
            }

        case .deviceDisconnected:
            cleanupActivePressAndPending(effects: &effects)
            overviewTarget = nil
            if let toolID = activeToolID {
                activeToolID = nil
                effects.append(.closeTool(toolID))
            }

        case .reloadKeymap(let newKeymap, _):
            cleanupActivePressAndPending(effects: &effects)
            clearTransientStack(effects: &effects)
            overviewTarget = nil
            closeActiveToolIfNeeded(effects: &effects)
            keymap = newKeymap
            reconcileCurrentLayerAfterReload()

        case .reloadProfile(let profile, _):
            cleanupActivePressAndPending(effects: &effects)
            clearTransientStack(effects: &effects)
            overviewTarget = nil
            closeActiveToolIfNeeded(effects: &effects)
            keymap = profile.keymap
            toolFallbackKeys = profile.toolFallbackKeys
            toolReferences = Self.makeToolReferences(for: profile)
            reconcileCurrentLayerAfterReload()

        case .selectLayer(let layerID, _):
            cleanupActivePressAndPending(effects: &effects)
            clearTransientStack(effects: &effects)
            overviewTarget = nil
            if let layerID {
                selectLayerIfValid(layerID)
            } else {
                currentLayerID = keymap.baseLayerID
            }

        case .performEngineAction(let engineAction, let nowNs):
            executeEngineAction(engineAction, nowNs: nowNs, effects: &effects)

        case .closeTool:
            if let toolID = activeToolID {
                activeToolID = nil
                effects.append(.closeTool(toolID))
            }

        case .resetAll:
            performResetAll(effects: &effects)

        case .refreshLocalization(let profile):
            toolReferences = Self.makeToolReferences(for: profile)
        }

        syncOverlayIdleTimer(
            input: input,
            wasOverlayActive: wasOverlayActive,
            prevToolID: prevToolID,
            prevOverviewOpen: prevOverviewOpen,
            effects: &effects
        )

        return EngineOutput(effects: effects, hud: buildHUDSnapshot())
    }

    // MARK: - Key Down / Up

    private mutating func handleKeyDown(_ edge: PhysicalKeyEdge, effects: inout [EngineEffect]) {
        if let toolID = activeToolID, !isToolFallbackKey(edge.key, for: toolID) {
            // Flush any pending double-tap from a prior fallback key (e.g., Power tap) before routing to tool.
            if let pending = pendingDoubleTap {
                effects.append(.cancelTimer(.doubleTap))
                pendingDoubleTap = nil
                if let tapAction = pending.tapAction {
                    executeAction(tapAction, nowNs: edge.timestampNs, effects: &effects)
                }
            }
            if let stillActiveTool = activeToolID {
                endCurrentPressIfNeeded(effects: &effects)
                effects.append(.forwardToTool(toolID: stillActiveTool, edge: edge))
                return
            }
        }

        if overviewTarget != nil {
            handleOverviewKeyDown(edge, effects: &effects)
            return
        }

        let key = edge.key
        let nowNs = edge.timestampNs

        // 1. Eager disambiguation for any pending double-tap.
        if let pending = pendingDoubleTap {
            effects.append(.cancelTimer(.doubleTap))
            pendingDoubleTap = nil

            if pending.key == key, nowNs <= pending.deadlineNs {
                // Second tap within window: fire doubleTap immediately on 2nd keyDown.
                executeAction(pending.doubleTapAction, nowNs: nowNs, effects: &effects)
                pressState = .holdingConsumed(key: key)
                return
            } else if let tapAction = pending.tapAction {
                // Different key pressed (or deadline already reached): flush pending tap first
                // so any layer switch takes effect before resolving the new key.
                executeAction(tapAction, nowNs: nowNs, effects: &effects)
            }
        }

        // 2. Clean up any stale press (e.g. missed keyUp across BLE drop).
        endCurrentPressIfNeeded(effects: &effects)

        // 3. Resolve binding from base layer for tool fallback keys, otherwise from the single active independent layer.
        let resolvedBehavior: KeyBehavior?
        if let toolID = activeToolID, isToolFallbackKey(key, for: toolID) {
            resolvedBehavior = keymap.baseLayer.bindings[key]
        } else {
            let (layer, _) = resolveActiveLayer()
            resolvedBehavior = layer.bindings[key]
        }

        guard let behavior = resolvedBehavior, !behavior.isEmpty else {
            // Unbound key while inside a transient layer cleanly dismisses the transient stack.
            if !transientStack.isEmpty {
                clearTransientStack(effects: &effects)
            }
            return
        }

        // 4. Lazy disambiguation: choose minimum-latency path based on configured gestures.
        switch (behavior.tap, behavior.doubleTap, behavior.hold) {
        case (let tap?, nil, nil):
            // Pure tap key -> 0ms fire on keyDown.
            executeAction(tap, nowNs: nowNs, effects: &effects)
            pressState = .holdingConsumed(key: key)

        case (nil, nil, .continuous(let continuous)?):
            // Pure continuous hold key (e.g., pointer move, smooth scroll, pure PTT) -> 0ms start on keyDown.
            if !transientStack.isEmpty {
                clearTransientStack(effects: &effects)
            }
            effects.append(.beginContinuous(continuous))
            pressState = .holdingContinuous(key: key, action: continuous)

        case (nil, nil, .repeat(let action, let fireOnDown, let delayMs, let intervalMs)?):
            let effectiveDelay = max(1, delayMs ?? keymap.timing.repeatDelayMs)
            let effectiveInterval = max(1, intervalMs ?? keymap.timing.repeatIntervalMs)
            if fireOnDown {
                executeAction(action, nowNs: nowNs, effects: &effects)
                effects.append(.scheduleTimer(.repeat, fireAtNs: addMs(nowNs, effectiveDelay)))
                pressState = .holdingRepeat(key: key, action: action, intervalMs: effectiveInterval, hasRepeated: false)
            } else {
                effects.append(.scheduleTimer(.hold, fireAtNs: addMs(nowNs, effectiveDelay)))
                pressState = .holdingPending(key: key, behavior: behavior, pressedAtNs: nowNs)
            }

        case (_, _, .some):
            // Has hold alongside tap and/or doubleTap -> wait for holdMs or early release.
            let holdMs = max(1, behavior.timing?.holdMs ?? keymap.timing.holdMs)
            effects.append(.scheduleTimer(.hold, fireAtNs: addMs(nowNs, holdMs)))
            pressState = .holdingPending(key: key, behavior: behavior, pressedAtNs: nowNs)

        case (_, .some, nil):
            // Has doubleTap without hold -> wait for keyUp to open doubleTap window.
            pressState = .holdingPending(key: key, behavior: behavior, pressedAtNs: nowNs)

        case (nil, nil, nil):
            break
        }
    }

    private mutating func handleKeyUp(_ edge: PhysicalKeyEdge, effects: inout [EngineEffect]) {
        if let toolID = activeToolID {
            // Swallow entry-key release or handle active fallback-key gestures (e.g., Power / Voice) in engine.
            if !isPressOwnedByEngine(for: edge.key) && !isToolFallbackKey(edge.key, for: toolID) {
                effects.append(.forwardToTool(toolID: toolID, edge: edge))
                return
            }
        }

        if overviewTarget != nil {
            if case .holdingConsumed(let k) = pressState, k == edge.key {
                pressState = .idle
            }
            return
        }

        let key = edge.key
        let nowNs = edge.timestampNs

        switch pressState {
        case .holdingPending(let pressedKey, let behavior, _):
            guard pressedKey == key else { return }
            if behavior.hold != nil {
                effects.append(.cancelTimer(.hold))
            }
            pressState = .idle

            if let doubleTap = behavior.doubleTap {
                let windowMs = max(1, behavior.timing?.doubleTapWindowMs ?? keymap.timing.doubleTapWindowMs)
                let deadline = addMs(nowNs, windowMs)
                pendingDoubleTap = PendingDoubleTap(
                    key: key,
                    tapAction: behavior.tap,
                    doubleTapAction: doubleTap,
                    deadlineNs: deadline
                )
                effects.append(.scheduleTimer(.doubleTap, fireAtNs: deadline))
            } else if let tap = behavior.tap {
                executeAction(tap, nowNs: nowNs, effects: &effects)
            }

        case .holdingContinuous(let pressedKey, let continuous):
            guard pressedKey == key else { return }
            pressState = .idle
            effects.append(.endContinuous(continuous))

        case .holdingRepeat(let pressedKey, _, _, _):
            guard pressedKey == key else { return }
            pressState = .idle
            effects.append(.cancelTimer(.repeat))

        case .holdingConsumed(let pressedKey):
            guard pressedKey == key else { return }
            pressState = .idle

        case .idle:
            break
        }
    }

    // MARK: - Timers

    private mutating func handleTimerFired(_ kind: TimerKind, nowNs: UInt64, effects: inout [EngineEffect]) {
        switch kind {
        case .hold:
            guard case .holdingPending(let key, let behavior, _) = pressState,
                  let hold = behavior.hold else {
                return
            }
            switch hold {
            case .trigger(let action):
                pressState = .holdingConsumed(key: key)
                executeAction(action, nowNs: nowNs, effects: &effects)

            case .continuous(let continuous):
                if !transientStack.isEmpty {
                    clearTransientStack(effects: &effects)
                }
                pressState = .holdingContinuous(key: key, action: continuous)
                effects.append(.beginContinuous(continuous))

            case .repeat(let action, _, _, let intervalMs):
                let effectiveInterval = max(1, intervalMs ?? keymap.timing.repeatIntervalMs)
                pressState = .holdingRepeat(key: key, action: action, intervalMs: effectiveInterval, hasRepeated: true)
                executeAction(action, nowNs: nowNs, effects: &effects)
                effects.append(.scheduleTimer(.repeat, fireAtNs: addMs(nowNs, effectiveInterval)))
            }

        case .repeat:
            guard case .holdingRepeat(let key, let action, let intervalMs, let hasRepeated) = pressState else {
                return
            }
            if !hasRepeated {
                pressState = .holdingRepeat(key: key, action: action, intervalMs: intervalMs, hasRepeated: true)
            }
            executeAction(action, nowNs: nowNs, effects: &effects)
            effects.append(.scheduleTimer(.repeat, fireAtNs: addMs(nowNs, intervalMs)))

        case .doubleTap:
            guard let pending = pendingDoubleTap else { return }
            pendingDoubleTap = nil
            if let tap = pending.tapAction {
                executeAction(tap, nowNs: nowNs, effects: &effects)
            }

        case .prefixHint:
            guard !transientStack.isEmpty else { return }
            transientStack[transientStack.count - 1].prefixHintVisible = true

        case .transientTimeout:
            clearTransientStack(effects: &effects)

        case .overlayIdle:
            guard overviewTarget != nil || activeToolID != nil else { return }
            if isActivelyHoldingEngineKey {
                // Defer auto-dismiss while user is actively holding a fallback key (e.g., Voice PTT inside OSK).
                let timeoutMs = keymap.timing.overlayIdleTimeoutMs
                if timeoutMs > 0 {
                    effects.append(.scheduleTimer(.overlayIdle, fireAtNs: addMs(nowNs, timeoutMs)))
                }
                return
            }
            overviewTarget = nil
            if let toolID = activeToolID {
                activeToolID = nil
                effects.append(.closeTool(toolID))
            }
        }
    }

    private var isActivelyHoldingEngineKey: Bool {
        switch pressState {
        case .holdingPending, .holdingRepeat, .holdingContinuous:
            return true
        case .idle, .holdingConsumed:
            return false
        }
    }

    private func syncOverlayIdleTimer(
        input: EngineInput,
        wasOverlayActive: Bool,
        prevToolID: ToolID?,
        prevOverviewOpen: Bool,
        effects: inout [EngineEffect]
    ) {
        // When `.overlayIdle` itself just fired, the timer already completed (or deferred itself above).
        if case .timerFired(.overlayIdle, _) = input {
            return
        }

        let isOverviewOpen = (overviewTarget != nil)
        let isOverlayActive = (activeToolID != nil) || isOverviewOpen
        let timeoutMs = keymap.timing.overlayIdleTimeoutMs

        if wasOverlayActive && !isOverlayActive {
            effects.append(.cancelTimer(.overlayIdle))
            return
        }

        guard timeoutMs > 0, isOverlayActive else { return }

        let overlaySwitched = (activeToolID != prevToolID) || (isOverviewOpen != prevOverviewOpen)
        let isUserKeyDown: Bool = if case .keyEdge(let edge) = input, edge.kind == .down { true } else { false }
        let endedContinuousHold = effects.contains { effect in
            if case .endContinuous = effect { return true }
            return false
        }

        if !wasOverlayActive || overlaySwitched || isUserKeyDown || endedContinuousHold {
            effects.append(.scheduleTimer(.overlayIdle, fireAtNs: addMs(timestampNs(of: input), timeoutMs)))
        }
    }

    private func timestampNs(of input: EngineInput) -> UInt64 {
        switch input {
        case .keyEdge(let edge): return edge.timestampNs
        case .timerFired(_, let atNs): return atNs
        case .frontmostAppChanged(_, let atNs): return atNs
        case .deviceDisconnected(let atNs): return atNs
        case .reloadKeymap(_, let atNs): return atNs
        case .reloadProfile(_, let atNs): return atNs
        case .selectLayer(_, let atNs): return atNs
        case .performEngineAction(_, let atNs): return atNs
        case .closeTool(let atNs): return atNs
        case .resetAll(let atNs): return atNs
        case .refreshLocalization: return 0
        }
    }

    // MARK: - Action Execution & Layer Stack

    private mutating func executeAction(_ action: Action, nowNs: UInt64, effects: inout [EngineEffect]) {
        switch action {
        case .engine(let engineAction):
            executeEngineAction(engineAction, nowNs: nowNs, effects: &effects)

        case .input, .os, .macro:
            if !transientStack.isEmpty {
                clearTransientStack(effects: &effects)
            }
            effects.append(.performAction(action))
        }
    }

    private mutating func executeEngineAction(_ action: EngineAction, nowNs: UInt64, effects: inout [EngineEffect]) {
        switch action {
        case .pushTransient(let targetLayerID, let timeoutMs):
            guard keymap.layers[targetLayerID] != nil else { return }
            let effectiveTimeout = max(1, timeoutMs ?? keymap.timing.transientTimeoutMs)
            let deadline = addMs(nowNs, effectiveTimeout)
            let alreadyShowingHint = transientStack.last?.prefixHintVisible ?? false
            transientStack.append(
                TransientFrame(
                    layerID: targetLayerID,
                    deadlineNs: deadline,
                    prefixHintVisible: alreadyShowingHint
                )
            )
            effects.append(.scheduleTimer(.transientTimeout, fireAtNs: deadline))
            if !alreadyShowingHint {
                let delayMs = max(0, keymap.timing.prefixHintDelayMs)
                if delayMs == 0 {
                    transientStack[transientStack.count - 1].prefixHintVisible = true
                } else {
                    effects.append(.scheduleTimer(.prefixHint, fireAtNs: addMs(nowNs, delayMs)))
                }
            }

        case .popTransient:
            guard !transientStack.isEmpty else { return }
            transientStack.removeLast()
            if let top = transientStack.last {
                effects.append(.scheduleTimer(.transientTimeout, fireAtNs: top.deadlineNs))
            } else {
                effects.append(.cancelTimer(.prefixHint))
                effects.append(.cancelTimer(.transientTimeout))
            }

        case .toggleOverview:
            if overviewTarget != nil {
                overviewTarget = nil
            } else {
                clearTransientStack(effects: &effects)
                if let previousTool = activeToolID {
                    activeToolID = nil
                    effects.append(.closeTool(previousTool))
                    overviewTarget = .tool(previousTool)
                } else {
                    let (currentLayer, _) = resolveActiveLayer()
                    overviewTarget = .layer(currentLayer.id)
                }
            }

        case .resetAll:
            performResetAll(effects: &effects)

        case .setLayer(let targetLayerID):
            closeActiveToolIfNeeded(effects: &effects)
            clearTransientStack(effects: &effects)
            selectLayerIfValid(targetLayerID)

        case .toggleLayer(let targetLayerID):
            closeActiveToolIfNeeded(effects: &effects)
            clearTransientStack(effects: &effects)
            guard keymap.layers[targetLayerID] != nil else { return }
            currentLayerID = (currentLayerID == targetLayerID) ? keymap.baseLayerID : targetLayerID

        case .cycleLayer(let step):
            closeActiveToolIfNeeded(effects: &effects)
            clearTransientStack(effects: &effects)
            let order = keymap.cycleLayerIDs
            guard !order.isEmpty else { return }
            let (currentLayer, _) = resolveActiveLayer()
            let currentIdx = order.firstIndex(of: currentLayer.id) ?? 0
            let count = order.count
            let nextIdx = ((currentIdx + step) % count + count) % count
            selectLayerIfValid(order[nextIdx])

        case .resetLayer:
            closeActiveToolIfNeeded(effects: &effects)
            clearTransientStack(effects: &effects)
            currentLayerID = keymap.baseLayerID

        case .openTool(let toolID):
            clearTransientStack(effects: &effects)
            overviewTarget = nil
            if let existing = activeToolID, existing != toolID {
                effects.append(.closeTool(existing))
            }
            activeToolID = toolID
            effects.append(.openTool(toolID))
        }
    }

    private mutating func performResetAll(effects: inout [EngineEffect]) {
        cleanupActivePressAndPending(effects: &effects)
        clearTransientStack(effects: &effects)
        currentLayerID = keymap.baseLayerID
        overviewTarget = nil
        if let toolID = activeToolID {
            activeToolID = nil
            effects.append(.closeTool(toolID))
        }
    }

    // MARK: - Interactive Overview Takeover (Browse & Activate Layers / Tools)

    private var allOverviewTargets: [OverviewTarget] {
        keymap.allOrderedLayerIDs.map { .layer($0) } + toolReferences.map { .tool($0.id) }
    }

    private mutating func handleOverviewKeyDown(_ edge: PhysicalKeyEdge, effects: inout [EngineEffect]) {
        guard let currentTarget = overviewTarget else { return }
        cleanupActivePressAndPending(effects: &effects)

        let key = edge.key
        let targets = allOverviewTargets

        switch key {
        case .right, .volDown:
            if !targets.isEmpty {
                let idx = targets.firstIndex(of: currentTarget) ?? 0
                overviewTarget = targets[(idx + 1) % targets.count]
            }
            pressState = .holdingConsumed(key: key)

        case .left, .volUp:
            if !targets.isEmpty {
                let idx = targets.firstIndex(of: currentTarget) ?? 0
                overviewTarget = targets[(idx - 1 + targets.count) % targets.count]
            }
            pressState = .holdingConsumed(key: key)

        case .up, .down:
            switch currentTarget {
            case .layer:
                if let firstTool = toolReferences.first {
                    overviewTarget = .tool(firstTool.id)
                } else if !targets.isEmpty {
                    let step = (key == .down) ? 1 : -1
                    let idx = targets.firstIndex(of: currentTarget) ?? 0
                    overviewTarget = targets[((idx + step) % targets.count + targets.count) % targets.count]
                }
            case .tool:
                let (activeLayer, _) = resolveActiveLayer()
                overviewTarget = .layer(activeLayer.id)
            }
            pressState = .holdingConsumed(key: key)

        case .ok:
            overviewTarget = nil
            switch currentTarget {
            case .layer(let targetLayerID):
                selectLayerIfValid(targetLayerID)
            case .tool(let toolID):
                activeToolID = toolID
                effects.append(.openTool(toolID))
            }
            pressState = .holdingConsumed(key: key)

        case .menu:
            overviewTarget = nil
            effects.append(.openSettings(currentTarget))
            pressState = .holdingConsumed(key: key)

        case .back, .power:
            overviewTarget = nil
            pressState = .holdingConsumed(key: key)

        default:
            // Swallow all other keys while Overview is active so nothing leaks to background apps.
            pressState = .holdingConsumed(key: key)
        }
    }

    private mutating func cleanupActivePressAndPending(effects: inout [EngineEffect]) {
        endCurrentPressIfNeeded(effects: &effects)
        if pendingDoubleTap != nil {
            pendingDoubleTap = nil
            effects.append(.cancelTimer(.doubleTap))
        }
    }

    private mutating func endCurrentPressIfNeeded(effects: inout [EngineEffect]) {
        switch pressState {
        case .idle:
            break
        case .holdingPending(_, let behavior, _):
            if behavior.hold != nil {
                effects.append(.cancelTimer(.hold))
            }
            pressState = .idle
        case .holdingRepeat:
            effects.append(.cancelTimer(.repeat))
            pressState = .idle
        case .holdingContinuous(_, let continuous):
            effects.append(.endContinuous(continuous))
            pressState = .idle
        case .holdingConsumed:
            pressState = .idle
        }
    }

    private mutating func closeActiveToolIfNeeded(effects: inout [EngineEffect]) {
        if let toolID = activeToolID {
            activeToolID = nil
            effects.append(.closeTool(toolID))
        }
    }

    private func isToolFallbackKey(_ key: KeyID, for toolID: ToolID) -> Bool {
        toolFallbackKeys[toolID]?.contains(key) == true
    }

    private func isPressOwnedByEngine(for key: KeyID) -> Bool {
        switch pressState {
        case .idle:
            return false
        case .holdingPending(let k, _, _),
             .holdingRepeat(let k, _, _, _),
             .holdingContinuous(let k, _),
             .holdingConsumed(let k):
            return k == key
        }
    }

    private mutating func clearTransientStack(effects: inout [EngineEffect]) {
        guard !transientStack.isEmpty else { return }
        transientStack.removeAll()
        effects.append(.cancelTimer(.prefixHint))
        effects.append(.cancelTimer(.transientTimeout))
    }

    // MARK: - Single Active Layer Resolution (No Inheritance)

    /// Returns the first `appRules` layer matching `bundleID`, or `nil` when unmatched.
    private func matchedAppLayerID(for bundleID: String) -> LayerID? {
        for rule in keymap.appRules where rule.bundleIDs.contains(bundleID) {
            if keymap.layers[rule.layerID] != nil {
                return rule.layerID
            }
        }
        return nil
    }

    private mutating func reconcileCurrentLayerAfterReload() {
        guard keymap.layers[currentLayerID] == nil else { return }
        if let bundleID = frontmostBundleID, let matchedID = matchedAppLayerID(for: bundleID) {
            currentLayerID = matchedID
        } else {
            currentLayerID = keymap.baseLayerID
        }
    }

    private mutating func selectLayerIfValid(_ targetLayerID: LayerID) {
        guard keymap.layers[targetLayerID] != nil else { return }
        currentLayerID = targetLayerID
    }

    private func resolveActiveLayer() -> (Layer, ActiveLayerSource) {
        if let top = transientStack.last, let layer = keymap.layers[top.layerID] {
            return (layer, .transient(depth: transientStack.count))
        }
        if let layer = keymap.layers[currentLayerID] {
            return (layer, .regular)
        }
        return (keymap.baseLayer, .regular)
    }

    private func buildHUDSnapshot() -> HUDSnapshot {
        let (layer, source) = resolveActiveLayer()
        let pressedKey: KeyID?
        let activeContinuousLabel: String?
        switch pressState {
        case .idle:
            pressedKey = nil
            activeContinuousLabel = nil
        case .holdingPending(let key, _, _):
            pressedKey = key
            activeContinuousLabel = nil
        case .holdingRepeat(let key, let action, _, let hasRepeated):
            pressedKey = key
            activeContinuousLabel = hasRepeated ? action.overviewHUDLabel : nil
        case .holdingContinuous(let key, let continuous):
            pressedKey = key
            activeContinuousLabel = continuous.defaultHUDLabel
        case .holdingConsumed(let key):
            pressedKey = key
            activeContinuousLabel = nil
        }

        let resolvedOverviewTarget = overviewTarget ?? .layer(layer.id)
        let overviewTitle: String
        let overviewAccentHex: String?
        let overviewSubtitle: String?
        var summaries: [KeyID: HUDKeySlotSummary] = [:]

        switch resolvedOverviewTarget {
        case .layer(let targetLayerID):
            let displayLayer = keymap.layers[targetLayerID] ?? layer
            overviewTitle = displayLayer.displayName
            overviewAccentHex = displayLayer.accentHex
            overviewSubtitle = nil
            for (key, behavior) in displayLayer.bindings where !behavior.isEmpty {
                summaries[key] = makeKeySlotSummary(
                    key: key,
                    behavior: behavior,
                    isPressed: pressedKey == key
                )
            }

        case .tool(let toolID):
            if let ref = toolReferences.first(where: { $0.id == toolID }) {
                overviewTitle = ref.name
                overviewAccentHex = ref.accentHex
                overviewSubtitle = ref.subtitle
                for (key, slot) in ref.keySummaries {
                    summaries[key] = HUDKeySlotSummary(
                        key: slot.key,
                        primaryLabel: slot.primaryLabel,
                        secondaryLabel: slot.secondaryLabel,
                        tapLabel: slot.tapLabel,
                        doubleTapLabel: slot.doubleTapLabel,
                        holdLabel: slot.holdLabel,
                        holdMode: slot.holdMode,
                        doubleTapMs: slot.doubleTapMs,
                        holdMs: slot.holdMs,
                        isPressed: pressedKey == key
                    )
                }
                // Reflect temporary base-layer fallback bindings (e.g., Power / Voice) for unbound tool keys.
                if let fallbackKeys = toolFallbackKeys[toolID] {
                    for key in fallbackKeys where summaries[key] == nil {
                        if let behavior = keymap.baseLayer.bindings[key], !behavior.isEmpty {
                            summaries[key] = makeKeySlotSummary(
                                key: key,
                                behavior: behavior,
                                isPressed: pressedKey == key
                            )
                        }
                    }
                }
            } else {
                overviewTitle = toolID.displayName
                overviewAccentHex = layer.accentHex
                overviewSubtitle = nil
            }
        }

        let sortedLayers: [HUDLayerItem] = keymap.allOrderedLayerIDs.compactMap { id in
            guard let item = keymap.layers[id] else { return nil }
            return HUDLayerItem(
                id: item.id,
                name: item.displayName,
                icon: item.resolvedIcon,
                accentHex: item.accentHex,
                isCycleLayer: keymap.isCycleLayer(id),
                roleBadge: keymap.onDemandRoleBadge(for: id)
            )
        }

        let isPeekingOverview: Bool
        if case .holdingContinuous(_, .peekOverview) = pressState {
            isPeekingOverview = true
        } else {
            isPeekingOverview = false
        }

        return HUDSnapshot(
            activeLayerID: layer.id,
            activeLayerName: layer.displayName,
            activeLayerIcon: layer.resolvedIcon,
            activeLayerAccentHex: layer.accentHex,
            source: source,
            activeToolID: activeToolID,
            showOverview: (transientStack.last?.prefixHintVisible ?? false) || isPeekingOverview || (overviewTarget != nil),
            isOverviewInteractive: overviewTarget != nil,
            overviewTarget: resolvedOverviewTarget,
            overviewTitle: overviewTitle,
            overviewAccentHex: overviewAccentHex,
            overviewSubtitle: overviewSubtitle,
            pressedKey: pressedKey,
            activeContinuousLabel: activeContinuousLabel,
            keySummaries: summaries,
            availableLayers: sortedLayers,
            availableTools: toolReferences
        )
    }

    private func resolvedActionLabel(_ action: Action) -> String {
        switch action {
        case .engine(.openTool(let toolID)):
            return toolReferences.first(where: { $0.id == toolID })?.name ?? toolID.displayName
        case .engine(.setLayer(let layerID)):
            let name = keymap.layers[layerID]?.displayName ?? DefaultKeymap.localizedDefaultLayerName(for: layerID) ?? layerID.rawValue
            return L10n.tr("action.setLayer", name)
        case .engine(.toggleLayer(let layerID)):
            let name = keymap.layers[layerID]?.displayName ?? DefaultKeymap.localizedDefaultLayerName(for: layerID) ?? layerID.rawValue
            return L10n.tr("action.toggleLayer", name)
        case .engine(.pushTransient(let layerID, _)):
            let name = keymap.layers[layerID]?.displayName ?? DefaultKeymap.localizedDefaultLayerName(for: layerID) ?? layerID.rawValue
            return L10n.tr("action.pushTransient", name)
        default:
            return action.overviewHUDLabel
        }
    }

    private func resolvedHoldLabel(_ hold: HoldAction) -> String {
        switch hold {
        case .trigger(let action):
            return resolvedActionLabel(action)
        case .repeat(let action, _, _, _):
            return resolvedActionLabel(action)
        case .continuous(let continuous):
            return continuous.overviewHUDLabel
        }
    }

    private func makeKeySlotSummary(
        key: KeyID,
        behavior: KeyBehavior,
        isPressed: Bool
    ) -> HUDKeySlotSummary {
        let holdMode: HUDHoldMode? = switch behavior.hold {
        case .trigger: .trigger
        case .repeat: .repeat
        case .continuous: .continuous
        case nil: nil
        }
        let tapLabel: String?
        if let tap = behavior.tap {
            tapLabel = resolvedActionLabel(tap)
        } else if behavior.doubleTap == nil,
                  case .repeat(let action, let fireOnDown, _, _) = behavior.hold,
                  fireOnDown {
            tapLabel = resolvedActionLabel(action)
        } else {
            tapLabel = nil
        }
        let doubleTapMs: Int? = behavior.doubleTap != nil
            ? max(1, behavior.timing?.doubleTapWindowMs ?? keymap.timing.doubleTapWindowMs)
            : nil
        let holdMs: Int? = switch behavior.hold {
        case .trigger:
            max(1, behavior.timing?.holdMs ?? keymap.timing.holdMs)
        case .continuous:
            (behavior.tap != nil || behavior.doubleTap != nil)
                ? max(1, behavior.timing?.holdMs ?? keymap.timing.holdMs)
                : nil
        case .repeat(_, _, let delayMs, _):
            max(1, delayMs ?? keymap.timing.repeatDelayMs)
        case nil:
            nil
        }
        return HUDKeySlotSummary(
            key: key,
            primaryLabel: behavior.resolvedPrimaryHUDLabel,
            secondaryLabel: behavior.resolvedSecondaryHUDLabel,
            tapLabel: tapLabel,
            doubleTapLabel: behavior.doubleTap.map(resolvedActionLabel),
            holdLabel: behavior.hold.map(resolvedHoldLabel),
            holdMode: holdMode,
            doubleTapMs: doubleTapMs,
            holdMs: holdMs,
            isPressed: isPressed
        )
    }

    private func addMs(_ baseNs: UInt64, _ ms: Int) -> UInt64 {
        let deltaNs = UInt64(max(0, ms)) * 1_000_000
        let (result, overflow) = baseNs.addingReportingOverflow(deltaNs)
        return overflow ? UInt64.max : result
    }
}
