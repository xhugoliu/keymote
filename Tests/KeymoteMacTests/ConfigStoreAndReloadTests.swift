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

    @Test("ActionExecutor 外部命令默认拦截并通知；启用开关后放行执行")
    func externalCommandSecurityGateAndAuthorization() async throws {
        let executor = ActionExecutor()
        let blockedSpecs = AtomicBox<[CommandSpec]>([])
        let executedSpecs = AtomicBox<[CommandSpec]>([])

        executor.onExternalCommandBlocked = { spec in
            blockedSpecs.mutate { $0.append(spec) }
        }
        executor.commandRunnerOverride = { spec in
            executedSpecs.mutate { $0.append(spec) }
        }

        let cmd = CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "left"], label: "左窗")

        // Default: fail-closed (blocked)
        #expect(executor.allowExternalCommands == false)
        executor.performAction(.os(.runCommand(cmd)))
        #expect(blockedSpecs.value == [cmd])
        #expect(executedSpecs.value.isEmpty)

        // Enable authorization -> executes asynchronously
        executor.allowExternalCommands = true
        executor.performAction(.os(.runCommand(cmd)))
        try await waitUntil(timeoutMs: 1000) {
            executedSpecs.value == [cmd]
        }
        #expect(blockedSpecs.value.count == 1)
    }

    @Test("KeymoteRuntime 集成 ConfigStore：热重载自动关闭工具、刷新工具配置、保留运行态麦源并拦截未授权命令")
    func runtimeHotReloadUpdatesToolsPreservesMicAndGatesCommands() async throws {
        final class MockKeySource: KeyEventSource, @unchecked Sendable {
            var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
            var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
            var onStatusMessage: (@Sendable (String) -> Void)?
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
            func updateToolConfigs(gridPointer: GridPointerConfig, virtualKeyboard: VirtualKeyboardConfig) {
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
                router.closed.value.contains(.virtualKeyboard)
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
        try await waitUntil(timeoutMs: 1000) {
            latestSnap.value?.config.lastNotice?.contains("已拦截外部命令") == true
        }
        #expect(executedCmds.value.isEmpty)

        // Enabling external commands allows execution immediately
        runtime.setAllowExternalCommands(true)
        store.flushForTesting()
        runtime.flushEngineQueueForTesting()
        keySource.onKeyEdges?([
            PhysicalKeyEdge(key: .menu, kind: .up, timestampNs: MonotonicClock.nowNanoseconds()),
            PhysicalKeyEdge(key: .menu, kind: .down, timestampNs: MonotonicClock.nowNanoseconds() + 1_000_000),
        ])
        try await waitUntil(timeoutMs: 1000) {
            executedCmds.value.count == 1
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
