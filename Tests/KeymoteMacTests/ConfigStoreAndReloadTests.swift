import Foundation
import Testing
@testable import KeymoteCore
@testable import KeymoteMac

private final class AtomicBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        self._value = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            _value = newValue
            lock.unlock()
        }
    }

    func mutate(_ transform: (inout T) -> Void) {
        lock.lock()
        transform(&_value)
        lock.unlock()
    }
}

@Suite("ConfigStore 目录监听、热重载回滚与外部命令安全")
struct ConfigStoreAndReloadTests {
    private func makeIsolatedTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keymote-config-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.xhugoliu.keymote.tests.config.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test("defaultConfigURL 支持 KEYMOTE_CONFIG 环境变量（含 ~ 展开）并默认回落 ~/.config/keymote/config.jsonc")
    func defaultConfigURLResolution() {
        let fakeHome = URL(fileURLWithPath: "/tmp/keymote-home", isDirectory: true)
        let defaultURL = ConfigStore.defaultConfigURL(environment: [:], homeDirectory: fakeHome)
        #expect(defaultURL.path == "/tmp/keymote-home/.config/keymote/config.jsonc")

        let overrideURL = ConfigStore.defaultConfigURL(
            environment: ["KEYMOTE_CONFIG": "~/dotfiles/keymote.jsonc"],
            homeDirectory: fakeHome
        )
        #expect(overrideURL.path == "/tmp/keymote-home/dotfiles/keymote.jsonc")
    }

    @Test("ensureStarterConfigFile 生成模板与 Schema，原子保存触发热重载，错误配置保持 Last-Known-Good，删文件回退默认")
    func hotReloadAtomicSaveRollbackAndDeleteFallback() async throws {
        let tempDir = try makeIsolatedTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("nested/config.jsonc")
        let defaults = makeIsolatedDefaults()
        let store = ConfigStore(configFileURL: configURL, defaults: defaults, debounceMs: 30)

        // 1. Initial load when absent -> builtin default, no errors
        let initial = store.loadInitial()
        #expect(initial == KeymoteProfile.builtinDefault())
        #expect(store.currentSnapshot.isUsingBuiltinDefault)
        #expect(!store.currentSnapshot.isCustomFilePresent)

        // 2. Create starter file + schema
        let createdURL = try store.ensureStarterConfigFile()
        #expect(createdURL == configURL.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: configURL.path))
        #expect(FileManager.default.fileExists(atPath: store.schemaFileURL.path))

        let reloadedProfiles = AtomicBox<[KeymoteProfile]>([])
        let stateSnapshots = AtomicBox<[ConfigStateSnapshot]>([])
        store.onProfileChanged = { profile, snap in
            reloadedProfiles.mutate { $0.append(profile) }
            stateSnapshots.mutate { $0.append(snap) }
        }
        store.onStateChanged = { snap in
            stateSnapshots.mutate { $0.append(snap) }
        }
        store.startWatching()
        defer { store.stopWatching() }

        // 3. Atomic editor save (write to temp file + rename replacing inode)
        let validCustomJSONC = """
        {
          "schemaVersion": 1,
          "extends": "builtin:default",
          "timing": { "holdMs": 310 },
          "layers": {
            "safari": {
              "name": "浏览器",
              "bindings": { "left": { "tap": "key:primary+[" } }
            }
          },
          "appRules": [
            { "bundleIDs": ["com.apple.Safari"], "layer": "safari" }
          ]
        }
        """
        let atomicTemp = configURL.deletingLastPathComponent().appendingPathComponent("config.tmp")
        try validCustomJSONC.write(to: atomicTemp, atomically: false, encoding: .utf8)
        _ = try FileManager.default.replaceItemAt(configURL, withItemAt: atomicTemp)

        try await waitUntil(timeoutMs: 1500) {
            store.currentProfile.keymap.timing.holdMs == 310 &&
                store.currentProfile.keymap.layers[LayerID("safari")] != nil
        }
        #expect(!store.currentSnapshot.hasLoadErrors)
        #expect(!store.currentSnapshot.isUsingBuiltinDefault)

        let lastKnownGood = store.currentProfile

        // 4. Write invalid config -> MUST keep Last-Known-Good activeProfile and surface error
        let brokenJSONC = """
        {
          "schemaVersion": 1,
          "extends": "builtin:default",
          "layers": { "window": null }
        }
        """
        let brokenTemp = configURL.deletingLastPathComponent().appendingPathComponent("broken.tmp")
        try brokenJSONC.write(to: brokenTemp, atomically: false, encoding: .utf8)
        _ = try FileManager.default.replaceItemAt(configURL, withItemAt: brokenTemp)

        try await waitUntil(timeoutMs: 1500) {
            store.currentSnapshot.hasLoadErrors
        }
        #expect(store.currentProfile == lastKnownGood)
        #expect(!store.currentSnapshot.errors.isEmpty)

        // 5. Delete config file -> gracefully reverts to built-in default
        try FileManager.default.removeItem(at: configURL)
        try await waitUntil(timeoutMs: 1500) {
            store.currentSnapshot.isUsingBuiltinDefault && !store.currentSnapshot.hasLoadErrors
        }
        #expect(store.currentProfile == KeymoteProfile.builtinDefault())
    }

    @Test("VoiceSessionCoordinator.applyTimingConfig 仅更新静态时序，绝不覆盖运行态麦源、路由与增益")
    func voiceTimingReloadPreservesRuntimeMicPreferences() {
        let defaults = makeIsolatedDefaults()
        let coordinator = VoiceSessionCoordinator(
            defaults: defaults,
            initialConfig: VoiceMicConfig(
                selectedSource: .remoteMic,
                routingMode: .virtualMicOnly,
                fallbackToSystemWhenUnavailable: true,
                remoteMicGainPercent: 175,
                commitGraceMs: 250,
                drainTimeoutMs: 350,
                preRollMaxMs: 1500
            )
        )

        coordinator.applyTimingConfig(
            VoiceTimingConfig(
                fallbackToSystemWhenUnavailable: false,
                commitGraceMs: 420,
                drainTimeoutMs: 500,
                preRollMaxMs: 2000
            )
        )
        coordinator.flushForTesting()

        let cfg = coordinator.currentSnapshot.config
        // Runtime preferences strictly preserved
        #expect(cfg.selectedSource == .remoteMic)
        #expect(cfg.routingMode == .virtualMicOnly)
        #expect(cfg.remoteMicGainPercent == 175)
        // Declarative timing fields updated
        #expect(cfg.fallbackToSystemWhenUnavailable == false)
        #expect(cfg.commitGraceMs == 420)
        #expect(cfg.drainTimeoutMs == 500)
        #expect(cfg.preRollMaxMs == 2000)
    }

    @Test("ActionExecutor 外部命令默认拦截并通知；启用开关后放行执行并触发胶囊反馈")
    func externalCommandSecurityGateAndAuthorization() async throws {
        let executor = ActionExecutor()
        let blockedSpecs = AtomicBox<[CommandSpec]>([])
        let executedSpecs = AtomicBox<[CommandSpec]>([])
        let feedbackLabels = AtomicBox<[String]>([])

        executor.onExternalCommandBlocked = { spec in
            blockedSpecs.mutate { $0.append(spec) }
        }
        executor.onActionFeedback = { label in
            feedbackLabels.mutate { $0.append(label) }
        }
        executor.commandRunnerOverride = { spec in
            executedSpecs.mutate { $0.append(spec) }
        }

        let cmd = CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "left"], label: "左窗")

        // Default: fail-closed (blocked -> no success feedback)
        #expect(executor.allowExternalCommands == false)
        executor.performAction(.os(.runCommand(cmd)))
        #expect(blockedSpecs.value == [cmd])
        #expect(executedSpecs.value.isEmpty)
        #expect(feedbackLabels.value.isEmpty)

        // Enable authorization -> executes asynchronously and emits action HUD feedback
        executor.allowExternalCommands = true
        executor.performAction(.os(.runCommand(cmd)))
        try await waitUntil(timeoutMs: 1000) {
            executedSpecs.value == [cmd]
        }
        #expect(blockedSpecs.value.count == 1)
        #expect(feedbackLabels.value == ["左窗"])

        // Macro wrapping runCommand emits ONE macro label (nested steps do not double-flash)
        let macro = MacroAction(
            steps: [.os(.runCommand(cmd)), .delay(ms: 1)],
            defaultDelayMs: 0,
            label: "切窗宏"
        )
        executor.performAction(.macro(macro))
        try await waitUntil(timeoutMs: 1000) {
            executedSpecs.value.count == 2
        }
        #expect(feedbackLabels.value == ["左窗", "切窗宏"])
    }

    @Test("离散动作胶囊白名单精准覆盖媒体播控、序列宏与外部命令，静默高频键鼠与系统自带 OSD 动作")
    func discreteActionFeedbackSelection() {
        // Plan A inclusions (verified in both zh-Hans and en)
        L10n.withLanguage(.zhHans) {
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.playPause)) == "播放/暂停")
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.nextTrack)) == "下一曲")
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.previousTrack)) == "上一曲")
        }
        L10n.withLanguage(.en) {
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.playPause)) == "Play/Pause")
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.nextTrack)) == "Next Track")
            #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.previousTrack)) == "Prev Track")
        }
        #expect(
            ActionExecutor.discreteFeedbackLabel(
                for: .macro(MacroAction(steps: [.keyChord(KeyChord(modifiers: [.leftCommand], key: .t))], label: "新建标签"))
            ) == "新建标签"
        )
        #expect(
            ActionExecutor.discreteFeedbackLabel(
                for: .os(.runCommand(CommandSpec(executable: "/usr/local/bin/filmwmctl", label: "左窗")))
            ) == "左窗"
        )

        // Plan A exclusions (high-frequency input & actions with native macOS OSD/animations)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.volumeUp)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.volumeDown)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.mute)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .mediaKey(.brightnessUp)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .keyChord(KeyChord(modifiers: [.leftCommand], key: .w))) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .mouseClick(.left)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .scrollStep(.down, pixels: 40)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .os(.missionControl)) == nil)
        #expect(ActionExecutor.discreteFeedbackLabel(for: .os(.activateApp(bundleID: "com.apple.Safari"))) == nil)
    }

    @Test("KeymoteRuntime 集成 ConfigStore：热重载自动关闭工具、刷新工具配置、保留运行态麦源并拦截未授权命令")
    func runtimeHotReloadUpdatesToolsPreservesMicAndGatesCommands() async throws {
        final class MockKeySource: KeyEventSource, @unchecked Sendable {
            var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
            var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
            func start() {}
            func stop() {}
        }

        final class MockToolRouter: ToolRouter, @unchecked Sendable {
            let opened = AtomicBox<[ToolID]>([])
            let closed = AtomicBox<[ToolID]>([])
            let latestGrid = AtomicBox<GridPointerConfig?>(nil)
            let latestVK = AtomicBox<VirtualKeyboardConfig?>(nil)

            func openTool(id: ToolID) { opened.mutate { $0.append(id) } }
            func closeTool(id: ToolID) { closed.mutate { $0.append(id) } }
            func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {}
            func updateToolConfigs(
                gridPointer: GridPointerConfig,
                virtualKeyboard: VirtualKeyboardConfig,
                toolPalette: ToolPaletteConfig,
                appSwitcher: AppSwitcherConfig
            ) {
                latestGrid.value = gridPointer
                latestVK.value = virtualKeyboard
            }
        }

        let tempDir = try makeIsolatedTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("config.jsonc")
        let defaults = makeIsolatedDefaults()
        let store = ConfigStore(configFileURL: configURL, defaults: defaults, debounceMs: 30)
        let keySource = MockKeySource()
        let router = MockToolRouter()
        let voice = VoiceSessionCoordinator(
            defaults: defaults,
            initialConfig: VoiceMicConfig(selectedSource: .remoteMic, routingMode: .virtualMicOnly, remoteMicGainPercent: 150)
        )
        let executor = ActionExecutor()
        let executedCmds = AtomicBox<[CommandSpec]>([])
        executor.commandRunnerOverride = { spec in executedCmds.mutate { $0.append(spec) } }

        let runtime = KeymoteRuntime(
            configStore: store,
            keySource: keySource,
            shield: NativeKeyShield(commandRunner: { _ in HidutilCommandResult(status: 0, stdout: "", stderr: "") }),
            executor: executor,
            voiceCoordinator: voice
        )
        runtime.setToolRouter(router)

        let latestSnap = AtomicBox<RuntimeStateSnapshot?>(nil)
        runtime.setStateObserver { snap in
            latestSnap.value = snap
        }
        runtime.start(enableShield: false)
        defer { runtime.stop() }

        // Open Virtual Keyboard before hot-reload
        runtime.performAction(.openTool(.virtualKeyboard))
        runtime.flushEngineQueueForTesting()
        #expect(router.opened.value == [.virtualKeyboard])

        // Write a new config with custom tool params + voice timing + external command
        // Disable appRules in this fixture so host frontmost window (e.g. a browser) never flakes the test.
        let newJSONC = """
        {
          "schemaVersion": 1,
          "extends": "builtin:default",
          "appRules": [],
          "hud": { "pillPosition": "top" },
          "layers": {
            "window": {
              "bindings": {
                "menu": {
                  "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "left"], "label": "左窗" }
                }
              }
            }
          },
          "voice": { "commitGraceMs": 333 },
          "tools": {
            "gridPointer": { "showDiagonals": false },
            "virtualKeyboard": { "initialDockPosition": "right" }
          }
        }
        """
        try newJSONC.write(to: configURL, atomically: true, encoding: .utf8)

        try await waitUntil(timeoutMs: 1500) {
            router.latestVK.value?.initialDockPosition == .right &&
                router.latestGrid.value?.showDiagonals == false &&
                router.closed.value.contains(.virtualKeyboard) &&
                latestSnap.value?.hudConfig.pillPosition == .top
        }

        // Runtime voice mic preferences strictly preserved while voiceTiming updated
        voice.flushForTesting()
        #expect(voice.currentSnapshot.config.selectedSource == .remoteMic)
        #expect(voice.currentSnapshot.config.remoteMicGainPercent == 150)
        #expect(voice.currentSnapshot.config.commitGraceMs == 333)

        // Ensure the test targets `window` even if a browser/media app was frontmost at runtime start
        runtime.selectLayer(.window)
        runtime.flushEngineQueueForTesting()

        // Pressing menu triggers blocked notice while allowExternalCommands == false
        keySource.onKeyEdges?([PhysicalKeyEdge(key: .menu, kind: .down, timestampNs: MonotonicClock.nowNanoseconds())])
        let expectedBlockedNotice = L10n.tr("runtime.commandBlocked", "左窗")
        try await waitUntil(timeoutMs: 1000) {
            latestSnap.value?.config.lastNotice == expectedBlockedNotice
        }
        #expect(executedCmds.value.isEmpty)

        // Enabling external commands allows execution immediately and publishes runtime actionNotice
        runtime.setAllowExternalCommands(true)
        store.flushForTesting()
        runtime.flushEngineQueueForTesting()
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .menu, kind: .up, timestampNs: MonotonicClock.nowNanoseconds()),
            PhysicalKeyEdge(key: .menu, kind: .down, timestampNs: MonotonicClock.nowNanoseconds() + 1_000_000),
        ])
        try await waitUntil(timeoutMs: 1000) {
            executedCmds.value.count == 1 && latestSnap.value?.actionNotice == "左窗"
        }
        let seqBeforeTool = latestSnap.value?.actionNoticeSequence ?? 0

        // Executing an action while an interactive tool owns the screen must NOT publish a stray pill notice
        runtime.performAction(.openTool(.virtualKeyboard))
        runtime.flushEngineQueueForTesting()
        runtime.performAction(.os(.runCommand(CommandSpec(executable: "/usr/local/bin/filmwmctl", label: "工具内命令"))))
        try await waitUntil(timeoutMs: 1000) {
            executedCmds.value.count == 2
        }
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.actionNoticeSequence == seqBeforeTool)
    }

    @Test("KeymoteRuntime 总览按菜单键直达对应层/工具设置回调并关闭总览")
    func runtimeOverviewMenuDispatchesOpenSettingsTarget() {
        final class MockKeySource: KeyEventSource, @unchecked Sendable {
            var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
            var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
            func start() {}
            func stop() {}
        }

        let keySource = MockKeySource()
        let runtime = KeymoteRuntime(
            keymap: DefaultKeymap.make(),
            keySource: keySource,
            shield: NativeKeyShield(commandRunner: { _ in HidutilCommandResult(status: 0, stdout: "", stderr: "") })
        )
        let receivedTargets = AtomicBox<[OverviewTarget]>([])
        let latestSnap = AtomicBox<RuntimeStateSnapshot?>(nil)
        runtime.setOpenSettingsHandler { target in
            receivedTargets.mutate { $0.append(target) }
        }
        runtime.setStateObserver { snap in
            latestSnap.value = snap
        }
        runtime.start(enableShield: false)
        defer { runtime.stop() }

        runtime.selectLayer(.window)
        runtime.performAction(.toggleOverview)
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.hud.showOverview == true)

        let baseNs = MonotonicClock.nowNanoseconds()
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .right, kind: .down, timestampNs: baseNs),
            PhysicalKeyEdge(key: .right, kind: .up, timestampNs: baseNs + 20_000_000),
            PhysicalKeyEdge(key: .menu, kind: .down, timestampNs: baseNs + 40_000_000),
            PhysicalKeyEdge(key: .menu, kind: .up, timestampNs: baseNs + 60_000_000),
        ])
        runtime.flushEngineQueueForTesting()
        #expect(receivedTargets.value == [.layer(.tab)])
        #expect(latestSnap.value?.hud.showOverview == false)

        runtime.performAction(.toggleOverview)
        runtime.flushEngineQueueForTesting()
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .down, kind: .down, timestampNs: baseNs + 100_000_000),
            PhysicalKeyEdge(key: .down, kind: .up, timestampNs: baseNs + 120_000_000),
            PhysicalKeyEdge(key: .menu, kind: .down, timestampNs: baseNs + 140_000_000),
            PhysicalKeyEdge(key: .menu, kind: .up, timestampNs: baseNs + 160_000_000),
        ])
        runtime.flushEngineQueueForTesting()
        #expect(receivedTargets.value == [.layer(.tab), .tool(.gridPointer)])
        #expect(latestSnap.value?.hud.showOverview == false)
    }

    @Test("KeymoteRuntime 浮窗空闲倒计时胶囊发出提醒、按键立即取消且超时自动关闭浮窗")
    func runtimeOverlayIdleCountdownEmitsAndCancelsOnInput() async throws {
        final class MockKeySource: KeyEventSource, @unchecked Sendable {
            var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
            var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
            var onStatusChanged: (@Sendable (KeySourceStatus) -> Void)?
            func start() {}
            func stop() {}
        }

        var keymap = DefaultKeymap.make()
        keymap.timing.overlayIdleTimeoutMs = 1_400 // fires 1s countdown warning at +400ms, auto-dismiss at +1400ms

        let keySource = MockKeySource()
        let runtime = KeymoteRuntime(
            keymap: keymap,
            keySource: keySource,
            shield: NativeKeyShield(commandRunner: { _ in HidutilCommandResult(status: 0, stdout: "", stderr: "") })
        )
        let latestSnap = AtomicBox<RuntimeStateSnapshot?>(nil)
        runtime.setStateObserver { snap in
            latestSnap.value = snap
        }
        runtime.start(enableShield: false)
        defer { runtime.stop() }

        // 1. Open Overview -> wait for 1s countdown warning -> key press immediately clears countdown & refreshes timer
        runtime.performAction(.toggleOverview)
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.hud.isOverviewInteractive == true)
        #expect(latestSnap.value?.overlayIdleCountdownSeconds == nil)

        try await waitUntil(timeoutMs: 1_200) {
            latestSnap.value?.overlayIdleCountdownSeconds == 1 &&
                (latestSnap.value?.overlayIdleCountdownSequence ?? 0) >= 1
        }
        #expect(latestSnap.value?.hud.isOverviewInteractive == true)

        let pressNs = MonotonicClock.nowNanoseconds()
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .right, kind: .down, timestampNs: pressNs),
            PhysicalKeyEdge(key: .right, kind: .up, timestampNs: pressNs + 10_000_000),
        ])
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.hud.isOverviewInteractive == true)
        #expect(latestSnap.value?.overlayIdleCountdownSeconds == nil)

        // Close Overview manually
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .back, kind: .down, timestampNs: pressNs + 20_000_000),
            PhysicalKeyEdge(key: .back, kind: .up, timestampNs: pressNs + 30_000_000),
        ])
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.hud.isOverviewInteractive == false)

        // 2. Open Tool Palette -> countdown fires -> idle timeout auto-dismisses tool & clears countdown
        runtime.performAction(.openTool(.toolPalette))
        runtime.flushEngineQueueForTesting()
        #expect(latestSnap.value?.hud.activeToolID == .toolPalette)

        try await waitUntil(timeoutMs: 1_200) {
            latestSnap.value?.overlayIdleCountdownSeconds == 1
        }
        try await waitUntil(timeoutMs: 2_000) {
            latestSnap.value?.hud.activeToolID == nil &&
                latestSnap.value?.overlayIdleCountdownSeconds == nil
        }
    }

    private func waitUntil(timeoutMs: Int, condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
        while !condition() {
            if Date() >= deadline {
                Issue.record("Timed out after \(timeoutMs)ms waiting for condition")
                return
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
    }
}
