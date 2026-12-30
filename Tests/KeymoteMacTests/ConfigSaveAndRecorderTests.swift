import CoreGraphics
import Foundation
import KeymoteCore
import KeymoteMac
import Testing

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

@Suite("ConfigStore Save & KeyChordRecorderCodec")
struct ConfigSaveAndRecorderTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keymote-save-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("ConfigStore.save writes minimal incremental JSON, creates backup when requested, and suppresses watcher echo")
    func configStoreSaveAndBackup() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let configURL = dir.appendingPathComponent("config.jsonc")
        let initialCommented = """
        {
          // user hand-written comment
          "extends": "builtin:default",
          "hud": { "pillPosition": "top" }
        }
        """
        try initialCommented.write(to: configURL, atomically: true, encoding: .utf8)

        let suiteName = "keymote.tests.save.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ConfigStore(configFileURL: configURL, defaults: defaults, debounceMs: 30)
        _ = store.loadInitial()
        #expect(store.currentSnapshot.sourceMetadata.hasComments)
        #expect(store.currentSnapshot.sourceMetadata.requiresOverwriteNotice)

        let profileChangedCount = LockedCounter()
        store.onProfileChanged = { _, _ in
            profileChangedCount.increment()
        }
        store.startWatching()
        defer { store.stopWatching() }

        var edited = store.currentProfile
        edited.hud.pillPosition = .right
        edited.keymap.timing.holdMs = 280

        let saveResult = store.save(profile: edited, announceHUD: false, createBackup: true)
        #expect(saveResult.succeeded)
        #expect(saveResult.backupFileURL != nil)
        #expect(profileChangedCount.value == 1)

        // Backup contains the original commented file
        let bakContent = try String(contentsOf: saveResult.backupFileURL!, encoding: .utf8)
        #expect(bakContent.contains("// user hand-written comment"))

        // Saved file is compact incremental override & reloads identically
        let savedContent = try String(contentsOf: configURL, encoding: .utf8)
        #expect(savedContent.contains("\"extends\" : \"builtin:default\""))
        #expect(savedContent.contains("\"pillPosition\" : \"right\""))
        #expect(savedContent.contains("\"holdMs\" : 280"))
        #expect(!savedContent.contains("\"layers\""))
        #expect(store.currentSnapshot.sourceMetadata.hasComments == false)

        // Wait past debounce window to ensure ConfigFileWatcher did NOT echo a duplicate reload
        Thread.sleep(forTimeInterval: 0.12)
        #expect(profileChangedCount.value == 1)
    }

    @Test("ConfigStore.save refuses to overwrite broken config unless explicitly forced")
    func configStoreSaveRespectsLoadErrorLock() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let configURL = dir.appendingPathComponent("config.jsonc")
        try "{ broken json".write(to: configURL, atomically: true, encoding: .utf8)

        let suiteName = "keymote.tests.save.err.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ConfigStore(configFileURL: configURL, defaults: defaults)
        _ = store.loadInitial()
        #expect(store.currentSnapshot.hasLoadErrors)

        let blocked = store.save(profile: KeymoteProfile.builtinDefault())
        #expect(!blocked.succeeded)
        #expect(try String(contentsOf: configURL, encoding: .utf8) == "{ broken json")

        let forced = store.save(
            profile: KeymoteProfile.builtinDefault(),
            createBackup: true,
            forceOverwriteOnLoadError: true
        )
        #expect(forced.succeeded)
        #expect(!store.currentSnapshot.hasLoadErrors)
        #expect(forced.backupFileURL != nil)
    }

    @Test("Bidirectional CGKeyCode and left/right modifier mask decoding round-trip all keys")
    func bidirectionalKeyCodeAndModifiers() {
        for key in KeyboardKey.allCases {
            let vk = CGEventKeySynthesizer.virtualKey(for: key)
            #expect(vk != nil, "Missing CGKeyCode for \(key)")
            if let vk {
                #expect(KeyChordRecorderCodec.keyboardKey(for: vk) == key)
            }
        }

        let leftFlags = CGEventKeySynthesizer.cgEventFlags(for: [.leftControl, .leftShift, .leftCommand]).rawValue
        #expect(KeyChordRecorderCodec.modifiers(from: leftFlags) == [.leftControl, .leftShift, .leftCommand])

        let rightFlags = CGEventKeySynthesizer.cgEventFlags(for: [.rightControl, .rightOption, .rightCommand]).rawValue
        #expect(KeyChordRecorderCodec.modifiers(from: rightFlags) == [.rightControl, .rightOption, .rightCommand])

        let fnFlags = CGEventKeySynthesizer.cgEventFlags(for: [.fn]).rawValue
        #expect(KeyChordRecorderCodec.modifiers(from: fnFlags) == [.fn])
    }

    @Test("ModifierPeakTracker captures pure modifier-only chords on release and resets cleanly after regular keys")
    func modifierPeakTrackerBehavior() {
        var tracker = ModifierPeakTracker()

        // Press Left Ctrl -> add Left Shift -> add Left Cmd -> release sequentially
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftControl]) == nil)
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftControl, .leftShift]) == nil)
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftControl, .leftShift, .leftCommand]) == nil)
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftControl, .leftShift]) == nil)
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftControl]) == nil)
        let committed = tracker.handleFlagsChanged(activeModifiers: [])
        #expect(committed == KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil))

        // Regular key press cancels pure-modifier commit when modifiers are subsequently released
        #expect(tracker.handleFlagsChanged(activeModifiers: [.leftCommand]) == nil)
        let regular = tracker.handleKeyDown(key: .w, activeModifiers: [.leftCommand])
        #expect(regular == KeyChord(modifiers: [.leftCommand], key: .w))
        #expect(tracker.handleFlagsChanged(activeModifiers: []) == nil)
    }
}
