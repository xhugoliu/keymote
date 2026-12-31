import CryptoKit
import Darwin
import Foundation
import KeymoteCore

/// Result of saving an edited `KeymoteProfile` back to disk from the GUI Settings window.
public struct ConfigSaveResult: Equatable, Sendable {
    public let succeeded: Bool
    public let diagnostics: [ProfileDiagnostic]
    public let backupFileURL: URL?
    public let errorMessage: String?

    public init(
        succeeded: Bool,
        diagnostics: [ProfileDiagnostic] = [],
        backupFileURL: URL? = nil,
        errorMessage: String? = nil
    ) {
        self.succeeded = succeeded
        self.diagnostics = diagnostics
        self.backupFileURL = backupFileURL
        self.errorMessage = errorMessage
    }
}

/// Immutable snapshot of external declarative configuration state surfaced to the menu bar, HUD & GUI Settings.
public struct ConfigStateSnapshot: Equatable, Sendable {
    public let configFileURL: URL
    public let schemaFileURL: URL
    public let isCustomFilePresent: Bool
    public let isUsingBuiltinDefault: Bool
    public let hasLoadErrors: Bool
    public let sourceMetadata: ConfigSourceMetadata
    public let errors: [ProfileDiagnostic]
    public let warnings: [ProfileDiagnostic]
    public let externalCommands: [CommandSpec]
    public let allowExternalCommands: Bool
    public let lastReloadedAt: Date?
    public let lastNotice: String?
    public let lastNoticeIsWarning: Bool
    public let noticeSequence: UInt64

    public init(
        configFileURL: URL = ConfigStore.defaultConfigURL(),
        schemaFileURL: URL? = nil,
        isCustomFilePresent: Bool = false,
        isUsingBuiltinDefault: Bool = true,
        hasLoadErrors: Bool = false,
        sourceMetadata: ConfigSourceMetadata = .empty,
        errors: [ProfileDiagnostic] = [],
        warnings: [ProfileDiagnostic] = [],
        externalCommands: [CommandSpec] = [],
        allowExternalCommands: Bool = false,
        lastReloadedAt: Date? = nil,
        lastNotice: String? = nil,
        lastNoticeIsWarning: Bool = false,
        noticeSequence: UInt64 = 0
    ) {
        self.configFileURL = configFileURL
        self.schemaFileURL = schemaFileURL ?? configFileURL.deletingLastPathComponent().appendingPathComponent(ProfileCodec.schemaFilename)
        self.isCustomFilePresent = isCustomFilePresent
        self.isUsingBuiltinDefault = isUsingBuiltinDefault
        self.hasLoadErrors = hasLoadErrors
        self.sourceMetadata = sourceMetadata
        self.errors = errors
        self.warnings = warnings
        self.externalCommands = externalCommands
        self.allowExternalCommands = allowExternalCommands
        self.lastReloadedAt = lastReloadedAt
        self.lastNotice = lastNotice
        self.lastNoticeIsWarning = lastNoticeIsWarning
        self.noticeSequence = noticeSequence
    }

    public var displayFilename: String {
        configFileURL.lastPathComponent
    }

    public var shortStatusTag: String {
        if hasLoadErrors {
            return L10n.tr("config.status.loadError")
        }
        if isCustomFilePresent && !isUsingBuiltinDefault {
            if !warnings.isEmpty {
                return L10n.tr("config.status.withWarnings", displayFilename, warnings.count)
            }
            return displayFilename
        }
        return L10n.tr("config.status.builtinDefault")
    }
}

/// Watches the parent directory of a configuration file so atomic editor saves (`write temp + rename`)
/// never break observation across inode changes. Debounces bursts and deduplicates by SHA256 digest.
public final class ConfigFileWatcher: @unchecked Sendable {
    private let fileURL: URL
    private let debounceMs: Int
    private let queue = DispatchQueue(label: "keymote.config.watcher", qos: .utility)

    private var watchedDirectoryURL: URL?
    private var directoryFD: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?
    private var isRunning = false
    private var lastContentSignature: String?

    public var onFileChanged: (@Sendable () -> Void)?

    public init(fileURL: URL, debounceMs: Int = 200) {
        self.fileURL = fileURL.standardizedFileURL
        self.debounceMs = max(10, debounceMs)
    }

    deinit {
        stop()
    }

    public func start(initialSignature: String? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = true
            self.lastContentSignature = initialSignature ?? Self.computeSignature(for: self.fileURL)
            self.armWatcherLocked()
        }
    }

    public func rearm() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.armWatcherLocked()
        }
    }

    public func updateKnownSignature(_ signature: String) {
        queue.async { [weak self] in
            self?.lastContentSignature = signature
        }
    }

    public func stop() {
        queue.sync {
            isRunning = false
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            teardownSourceLocked()
        }
    }

    public static func computeSignature(for url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else {
            return "<missing>"
        }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Internal (`queue` only)

    private func armWatcherLocked() {
        let targetDir = nearestExistingDirectory(for: fileURL.deletingLastPathComponent())
        if watchedDirectoryURL == targetDir, source != nil {
            return
        }

        teardownSourceLocked()

        let fd = open(targetDir.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend, .link],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            self?.handleDirectoryEventLocked()
        }
        src.setCancelHandler {
            close(fd)
        }
        self.watchedDirectoryURL = targetDir
        self.directoryFD = fd
        self.source = src
        src.resume()
    }

    private func teardownSourceLocked() {
        if let src = source {
            src.cancel()
            source = nil
        }
        directoryFD = -1
        watchedDirectoryURL = nil
    }

    private func handleDirectoryEventLocked() {
        guard isRunning else { return }
        // If parent directory was created or replaced, upgrade/re-arm onto the exact parent directory.
        let idealDir = nearestExistingDirectory(for: fileURL.deletingLastPathComponent())
        if idealDir != watchedDirectoryURL {
            armWatcherLocked()
        } else if let src = source, src.data.contains(.delete) || src.data.contains(.rename) {
            teardownSourceLocked()
            armWatcherLocked()
        }

        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            let newSig = Self.computeSignature(for: self.fileURL)
            guard newSig != self.lastContentSignature else { return }
            self.lastContentSignature = newSig
            self.onFileChanged?()
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + .milliseconds(debounceMs), execute: item)
    }

    private func nearestExistingDirectory(for url: URL) -> URL {
        let fm = FileManager.default
        var candidate = url.standardizedFileURL
        var isDir: ObjCBool = false
        while !fm.fileExists(atPath: candidate.path, isDirectory: &isDir) || !isDir.boolValue {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path {
                break
            }
            candidate = parent
        }
        return candidate
    }
}

/// Manages external declarative JSONC configuration loading, schema synchronization,
/// Last-Known-Good fallback, external command authorization, and directory-level hot-reload.
public final class ConfigStore: @unchecked Sendable {
    public static let envConfigPathKey = "KEYMOTE_CONFIG"
    private static let allowExternalCommandsKey = "keymote.security.allowExternalCommands.v1"

    private let queue = DispatchQueue(label: "keymote.config.store", qos: .userInitiated)
    private let defaults: UserDefaults
    private let watcher: ConfigFileWatcher

    public let configFileURL: URL
    public let schemaFileURL: URL

    private var activeProfile: KeymoteProfile
    private var snapshot: ConfigStateSnapshot
    private var noticeSequence: UInt64 = 0

    /// Fired whenever the active validated `KeymoteProfile` changes (initial load, hot-reload, or fallback on file delete).
    public var onProfileChanged: (@Sendable (KeymoteProfile, ConfigStateSnapshot) -> Void)?
    /// Fired when metadata changes without replacing `activeProfile` (e.g., validation error kept Last-Known-Good, security toggle, blocked command notice).
    public var onStateChanged: (@Sendable (ConfigStateSnapshot) -> Void)?

    public static func defaultConfigURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let raw = environment[envConfigPathKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            let expanded: String
            if raw == "~" {
                expanded = homeDirectory.path
            } else if raw.hasPrefix("~/") {
                expanded = homeDirectory.path + "/" + raw.dropFirst(2)
            } else {
                expanded = raw
            }
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }
        return homeDirectory
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("keymote", isDirectory: true)
            .appendingPathComponent(ProfileCodec.defaultConfigFilename)
            .standardizedFileURL
    }

    public init(
        configFileURL: URL = ConfigStore.defaultConfigURL(),
        defaults: UserDefaults = .standard,
        debounceMs: Int = 200
    ) {
        self.configFileURL = configFileURL.standardizedFileURL
        self.schemaFileURL = configFileURL.deletingLastPathComponent()
            .appendingPathComponent(ProfileCodec.schemaFilename)
            .standardizedFileURL
        self.defaults = defaults
        self.watcher = ConfigFileWatcher(fileURL: self.configFileURL, debounceMs: debounceMs)

        let allowCmds = defaults.bool(forKey: Self.allowExternalCommandsKey)
        let builtin = KeymoteProfile.builtinDefault()
        self.activeProfile = builtin
        self.snapshot = ConfigStateSnapshot(
            configFileURL: self.configFileURL,
            schemaFileURL: self.schemaFileURL,
            isCustomFilePresent: false,
            isUsingBuiltinDefault: true,
            hasLoadErrors: false,
            errors: [],
            warnings: [],
            externalCommands: builtin.externalCommands(),
            allowExternalCommands: allowCmds
        )
    }

    public var currentProfile: KeymoteProfile {
        queue.sync { activeProfile }
    }

    public var currentSnapshot: ConfigStateSnapshot {
        queue.sync { snapshot }
    }

    public var allowExternalCommands: Bool {
        queue.sync { snapshot.allowExternalCommands }
    }

    /// Synchronously loads the initial configuration (if present) and refreshes companion schema if config dir exists.
    @discardableResult
    public func loadInitial() -> KeymoteProfile {
        queue.sync {
            _ = reloadLocked(announce: false, isInitialLoad: true)
            return activeProfile
        }
    }

    public func startWatching() {
        watcher.onFileChanged = { [weak self] in
            self?.reloadNow(announce: true)
        }
        let sig = ConfigFileWatcher.computeSignature(for: configFileURL)
        watcher.start(initialSignature: sig)
    }

    public func stopWatching() {
        watcher.stop()
        watcher.onFileChanged = nil
    }

    public func reloadNow(announce: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            let changedProfile = self.reloadLocked(announce: announce, isInitialLoad: false)
            let snap = self.snapshot
            let prof = self.activeProfile
            if changedProfile {
                self.onProfileChanged?(prof, snap)
            } else {
                self.onStateChanged?(snap)
            }
        }
    }

    /// Creates `~/.config/keymote/`, writes up-to-date `keymote.schema.json`, and writes starter `config.jsonc`
    /// only if no config file exists yet. Re-arms watcher onto the created directory.
    @discardableResult
    public func ensureStarterConfigFile() throws -> URL {
        try queue.sync {
            let fm = FileManager.default
            let dir = configFileURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            writeSchemaFileIfDirectoryExistsLocked(force: true)
            if !fm.fileExists(atPath: configFileURL.path) {
                let content = ProfileCodec.starterTemplateJSONC + "\n"
                try content.write(to: configFileURL, atomically: true, encoding: .utf8)
                watcher.updateKnownSignature(ConfigFileWatcher.computeSignature(for: configFileURL))
                _ = reloadLocked(announce: false, isInitialLoad: false)
                let snap = snapshot
                let prof = activeProfile
                onProfileChanged?(prof, snap)
            }
            watcher.rearm()
            return configFileURL
        }
    }

    /// Validates and atomically writes an edited `KeymoteProfile` to disk as minimal incremental JSON
    /// (preserving `extends: "none"` if the existing file opted into full export), updates the file watcher
    /// SHA256 signature to avoid self-triggered duplicate reloads, and notifies runtime listeners.
    @discardableResult
    public func save(
        profile: KeymoteProfile,
        announceHUD: Bool = false,
        createBackup: Bool = false,
        forceOverwriteOnLoadError: Bool = false,
        preserveFullExport: Bool? = nil
    ) -> ConfigSaveResult {
        var callbackPayload: (KeymoteProfile, ConfigStateSnapshot)?

        let result: ConfigSaveResult = queue.sync {
            let allowCmds = defaults.bool(forKey: Self.allowExternalCommandsKey)

            if snapshot.hasLoadErrors && !forceOverwriteOnLoadError {
                return ConfigSaveResult(
                    succeeded: false,
                    diagnostics: snapshot.errors,
                    errorMessage: L10n.tr("config.error.blockedByLoadError")
                )
            }

            let diagnostics = ProfileValidator.validate(
                profile: profile,
                allowExternalCommands: allowCmds
            )
            let errors = diagnostics.filter { $0.severity == .error }
            guard errors.isEmpty else {
                return ConfigSaveResult(
                    succeeded: false,
                    diagnostics: diagnostics,
                    errorMessage: errors.first?.formattedSummary ?? L10n.tr("config.error.validationFailed")
                )
            }

            let useFull = preserveFullExport ?? snapshot.sourceMetadata.usesExtendsNone
            let encodedJSON: String
            do {
                encodedJSON = try ProfilePatchEncoder.exportPatchJSON(
                    profile: profile,
                    preserveFullExport: useFull
                )
            } catch {
                return ConfigSaveResult(
                    succeeded: false,
                    diagnostics: diagnostics,
                    errorMessage: L10n.tr("config.error.encodeFailed", error.localizedDescription)
                )
            }

            let fm = FileManager.default
            let dir = configFileURL.deletingLastPathComponent()
            var backupURL: URL?
            do {
                if !fm.fileExists(atPath: dir.path) {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                }
                writeSchemaFileIfDirectoryExistsLocked(force: false)

                if createBackup && fm.fileExists(atPath: configFileURL.path) {
                    let bakURL = configFileURL.appendingPathExtension("bak")
                    if fm.fileExists(atPath: bakURL.path) {
                        try fm.removeItem(at: bakURL)
                    }
                    try fm.copyItem(at: configFileURL, to: bakURL)
                    backupURL = bakURL
                }

                try encodedJSON.write(to: configFileURL, atomically: true, encoding: .utf8)
            } catch {
                return ConfigSaveResult(
                    succeeded: false,
                    diagnostics: diagnostics,
                    backupFileURL: backupURL,
                    errorMessage: L10n.tr("config.error.writeFailed", error.localizedDescription)
                )
            }

            let newSig = ConfigFileWatcher.computeSignature(for: configFileURL)
            watcher.updateKnownSignature(newSig)
            watcher.rearm()

            let warnings = diagnostics.filter { $0.severity == .warning }
            let nextMeta = ConfigSourceMetadata(
                hasComments: false,
                hasTemplates: false,
                usesExtendsNone: useFull,
                usesAppRulesMode: false
            )

            var noticeText = snapshot.lastNotice
            var noticeWarn = snapshot.lastNoticeIsWarning
            if announceHUD {
                noticeSequence &+= 1
                noticeText = warnings.isEmpty
                    ? L10n.tr("config.notice.saved")
                    : L10n.tr("config.notice.savedWithWarnings", warnings.count)
                noticeWarn = false
            }

            activeProfile = profile
            snapshot = ConfigStateSnapshot(
                configFileURL: configFileURL,
                schemaFileURL: schemaFileURL,
                isCustomFilePresent: true,
                isUsingBuiltinDefault: false,
                hasLoadErrors: false,
                sourceMetadata: nextMeta,
                errors: [],
                warnings: warnings,
                externalCommands: profile.externalCommands(),
                allowExternalCommands: allowCmds,
                lastReloadedAt: Date(),
                lastNotice: noticeText,
                lastNoticeIsWarning: noticeWarn,
                noticeSequence: noticeSequence
            )
            callbackPayload = (activeProfile, snapshot)
            return ConfigSaveResult(
                succeeded: true,
                diagnostics: diagnostics,
                backupFileURL: backupURL
            )
        }

        if let (prof, snap) = callbackPayload {
            onProfileChanged?(prof, snap)
        }
        return result
    }

    public func setAllowExternalCommands(_ allowed: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.defaults.set(allowed, forKey: Self.allowExternalCommandsKey)

            let refreshedWarnings = ProfileValidator.validate(
                profile: self.activeProfile,
                allowExternalCommands: allowed
            ).filter { $0.severity == .warning }

            self.noticeSequence &+= 1
            let noticeText = allowed
                ? L10n.tr("config.notice.externalCommandsEnabled")
                : L10n.tr("config.notice.externalCommandsDisabled")
            self.snapshot = ConfigStateSnapshot(
                configFileURL: self.configFileURL,
                schemaFileURL: self.schemaFileURL,
                isCustomFilePresent: self.snapshot.isCustomFilePresent,
                isUsingBuiltinDefault: self.snapshot.isUsingBuiltinDefault,
                hasLoadErrors: self.snapshot.hasLoadErrors,
                sourceMetadata: self.snapshot.sourceMetadata,
                errors: self.snapshot.errors,
                warnings: refreshedWarnings,
                externalCommands: self.activeProfile.externalCommands(),
                allowExternalCommands: allowed,
                lastReloadedAt: self.snapshot.lastReloadedAt,
                lastNotice: noticeText,
                lastNoticeIsWarning: false,
                noticeSequence: self.noticeSequence
            )
            self.onStateChanged?(self.snapshot)
        }
    }

    public func postExternalCommandBlockedNotice(_ spec: CommandSpec) {
        queue.async { [weak self] in
            guard let self else { return }
            let name = spec.label ?? URL(fileURLWithPath: spec.executable).lastPathComponent
            self.noticeSequence &+= 1
            self.snapshot = ConfigStateSnapshot(
                configFileURL: self.configFileURL,
                schemaFileURL: self.schemaFileURL,
                isCustomFilePresent: self.snapshot.isCustomFilePresent,
                isUsingBuiltinDefault: self.snapshot.isUsingBuiltinDefault,
                hasLoadErrors: self.snapshot.hasLoadErrors,
                sourceMetadata: self.snapshot.sourceMetadata,
                errors: self.snapshot.errors,
                warnings: self.snapshot.warnings,
                externalCommands: self.snapshot.externalCommands,
                allowExternalCommands: self.snapshot.allowExternalCommands,
                lastReloadedAt: self.snapshot.lastReloadedAt,
                lastNotice: L10n.tr("runtime.commandBlocked", name),
                lastNoticeIsWarning: true,
                noticeSequence: self.noticeSequence
            )
            self.onStateChanged?(self.snapshot)
        }
    }

    public func exportCurrentProfileJSON() -> String? {
        queue.sync {
            try? ProfileCodec.exportJSON(profile: activeProfile)
        }
    }

    internal func flushForTesting() {
        queue.sync {}
    }

    // MARK: - Internal (`queue` only)

    /// Returns `true` when `activeProfile` was replaced (caller should invoke `onProfileChanged`).
    private func reloadLocked(announce: Bool, isInitialLoad: Bool) -> Bool {
        let fm = FileManager.default
        let allowCmds = defaults.bool(forKey: Self.allowExternalCommandsKey)

        writeSchemaFileIfDirectoryExistsLocked(force: false)

        guard fm.fileExists(atPath: configFileURL.path) else {
            let wasCustom = snapshot.isCustomFilePresent || !snapshot.isUsingBuiltinDefault || snapshot.hasLoadErrors
            let builtin = KeymoteProfile.builtinDefault()
            let profileChanged = (activeProfile != builtin) || wasCustom
            activeProfile = builtin

            var noticeText: String? = snapshot.lastNotice
            var noticeWarn = snapshot.lastNoticeIsWarning
            if announce && wasCustom {
                noticeSequence &+= 1
                noticeText = L10n.tr("config.notice.removedFallback")
                noticeWarn = false
            }

            snapshot = ConfigStateSnapshot(
                configFileURL: configFileURL,
                schemaFileURL: schemaFileURL,
                isCustomFilePresent: false,
                isUsingBuiltinDefault: true,
                hasLoadErrors: false,
                errors: [],
                warnings: [],
                externalCommands: builtin.externalCommands(),
                allowExternalCommands: allowCmds,
                lastReloadedAt: Date(),
                lastNotice: noticeText,
                lastNoticeIsWarning: noticeWarn,
                noticeSequence: noticeSequence
            )
            return profileChanged && !isInitialLoad
        }

        let rawText: String
        do {
            rawText = try String(contentsOf: configFileURL, encoding: .utf8)
        } catch {
            let errDiag = ProfileDiagnostic(
                severity: .error,
                path: "",
                message: L10n.tr("config.error.readFailed", error.localizedDescription)
            )
            var noticeText = snapshot.lastNotice
            var noticeWarn = snapshot.lastNoticeIsWarning
            if announce {
                noticeSequence &+= 1
                noticeText = L10n.tr("config.notice.readFailedKept")
                noticeWarn = true
            }
            snapshot = ConfigStateSnapshot(
                configFileURL: configFileURL,
                schemaFileURL: schemaFileURL,
                isCustomFilePresent: true,
                isUsingBuiltinDefault: snapshot.isUsingBuiltinDefault,
                hasLoadErrors: true,
                errors: [errDiag],
                warnings: snapshot.warnings,
                externalCommands: activeProfile.externalCommands(),
                allowExternalCommands: allowCmds,
                lastReloadedAt: snapshot.lastReloadedAt,
                lastNotice: noticeText,
                lastNoticeIsWarning: noticeWarn,
                noticeSequence: noticeSequence
            )
            return false
        }

        let sourceMeta = ProfileCodec.inspectSourceMetadata(jsonc: rawText)
        let resolved = ProfileCodec.load(jsonc: rawText, allowExternalCommands: allowCmds)
        if let validProfile = resolved.profile, resolved.errors.isEmpty {
            activeProfile = validProfile
            let warnings = resolved.warnings
            var noticeText = snapshot.lastNotice
            var noticeWarn = snapshot.lastNoticeIsWarning
            if announce {
                noticeSequence &+= 1
                if warnings.isEmpty {
                    noticeText = L10n.tr("config.notice.reloaded")
                    noticeWarn = false
                } else {
                    noticeText = L10n.tr("config.notice.reloadedWithWarnings", warnings.count)
                    noticeWarn = false
                }
            }

            snapshot = ConfigStateSnapshot(
                configFileURL: configFileURL,
                schemaFileURL: schemaFileURL,
                isCustomFilePresent: true,
                isUsingBuiltinDefault: false,
                hasLoadErrors: false,
                sourceMetadata: sourceMeta,
                errors: [],
                warnings: warnings,
                externalCommands: validProfile.externalCommands(),
                allowExternalCommands: allowCmds,
                lastReloadedAt: Date(),
                lastNotice: noticeText,
                lastNoticeIsWarning: noticeWarn,
                noticeSequence: noticeSequence
            )
            return !isInitialLoad
        } else {
            // Keep Last-Known-Good activeProfile untouched!
            var noticeText = snapshot.lastNotice
            var noticeWarn = snapshot.lastNoticeIsWarning
            if announce {
                noticeSequence &+= 1
                noticeText = L10n.tr("config.notice.invalidKept", resolved.errors.count)
                noticeWarn = true
            }
            snapshot = ConfigStateSnapshot(
                configFileURL: configFileURL,
                schemaFileURL: schemaFileURL,
                isCustomFilePresent: true,
                isUsingBuiltinDefault: snapshot.isUsingBuiltinDefault,
                hasLoadErrors: true,
                sourceMetadata: sourceMeta,
                errors: resolved.errors,
                warnings: resolved.warnings,
                externalCommands: activeProfile.externalCommands(),
                allowExternalCommands: allowCmds,
                lastReloadedAt: snapshot.lastReloadedAt,
                lastNotice: noticeText,
                lastNoticeIsWarning: noticeWarn,
                noticeSequence: noticeSequence
            )
            return false
        }
    }

    private func writeSchemaFileIfDirectoryExistsLocked(force: Bool) {
        let fm = FileManager.default
        let dir = schemaFileURL.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            return
        }
        let schemaText = ProfileJSONSchema.generateJSON()
        if !force, let existing = try? String(contentsOf: schemaFileURL, encoding: .utf8), existing == schemaText {
            return
        }
        try? schemaText.write(to: schemaFileURL, atomically: true, encoding: .utf8)
    }
}
