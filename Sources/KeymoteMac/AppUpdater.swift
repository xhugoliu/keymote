import AppKit
import CryptoKit
import Foundation
import KeymoteCore

/// Zero-dependency macOS in-app updater powered by GitHub Releases `latest.json`,
/// `URLSession` (inherits macOS system proxy), `CryptoKit.SHA256` verification,
/// `codesign --verify` + `--self-test` pre-flight checks, and atomic `.app` swap + relaunch.
public final class AppUpdater: @unchecked Sendable {
    public static let autoCheckDefaultsKey = "keymote.updater.autoCheck.v1"
    public static let lastAutoCheckDefaultsKey = "keymote.updater.lastAutoCheckAt.v1"
    public static let expectedBundleIdentifier = "com.xhugoliu.keymote"

    private let manifestURL: URL
    private let currentVersion: String
    private let defaults: UserDefaults
    private let stateLock = NSLock()
    private var activeTask: Task<Void, Never>?
    private var currentPhase: AppUpdatePhase = .idle
    private var onPhaseChanged: (@Sendable (AppUpdatePhase) -> Void)?

    public init(
        manifestURL: URL = UpdateManifestEvaluator.defaultManifestURL,
        currentVersion: String = KeymoteVersion.current,
        defaults: UserDefaults = .standard
    ) {
        self.manifestURL = manifestURL
        self.currentVersion = currentVersion
        self.defaults = defaults
    }

    public var autoCheckEnabled: Bool {
        if defaults.object(forKey: Self.autoCheckDefaultsKey) == nil {
            return true
        }
        return defaults.bool(forKey: Self.autoCheckDefaultsKey)
    }

    public func setAutoCheckEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.autoCheckDefaultsKey)
    }

    public func setPhaseObserver(_ observer: (@Sendable (AppUpdatePhase) -> Void)?) {
        stateLock.lock()
        onPhaseChanged = observer
        let phase = currentPhase
        stateLock.unlock()
        observer?(phase)
    }

    /// Runs a quiet background check once every 24 hours after launch when auto-check is enabled.
    /// Silent on network errors so startup is never disrupted offline.
    public func scheduleStartupAutoCheckIfNeeded(delaySeconds: TimeInterval = 8.0) {
        guard autoCheckEnabled else { return }
        if let lastCheck = defaults.object(forKey: Self.lastAutoCheckDefaultsKey) as? Date,
           Date().timeIntervalSince(lastCheck) < 24 * 60 * 60 {
            return
        }

        let delayNs = UInt64(max(0.5, delaySeconds) * 1_000_000_000)
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            self?.checkForUpdates(silentOnFailure: true)
        }
    }

    /// Checks `latest.json` on GitHub Releases (retrying once on transient failure).
    public func checkForUpdates(silentOnFailure: Bool = false) {
        stateLock.lock()
        if currentPhase.isBusy {
            stateLock.unlock()
            return
        }
        if !silentOnFailure {
            currentPhase = .checking
        }
        let observer = onPhaseChanged
        stateLock.unlock()

        if !silentOnFailure {
            observer?(.checking)
        }

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let result = await self.fetchAndEvaluateWithRetry()
            self.defaults.set(Date(), forKey: Self.lastAutoCheckDefaultsKey)

            switch result {
            case .success(let evaluation):
                switch evaluation {
                case .upToDate:
                    if silentOnFailure {
                        self.publish(.idle)
                    } else {
                        self.publish(.upToDate(checkedAt: Date()))
                    }
                case .available(let update):
                    self.publish(.available(update))
                case .invalidManifest(let reason):
                    if silentOnFailure {
                        self.publish(.idle)
                    } else {
                        self.publish(.error(stage: .check, message: reason))
                    }
                }
            case .failure(let error):
                if silentOnFailure {
                    self.publish(.idle)
                } else {
                    self.publish(.error(stage: .check, message: error.localizedDescription))
                }
            }
        }

        stateLock.lock()
        activeTask = task
        stateLock.unlock()
    }

    /// Downloads, verifies SHA256 + codesign + `--self-test`, atomically swaps the `.app` bundle,
    /// and triggers a clean terminate + relaunch.
    public func downloadAndInstall(
        _ update: AvailableAppUpdate,
        onRequestTerminate: @escaping @Sendable () -> Void
    ) {
        stateLock.lock()
        if currentPhase.isBusy {
            stateLock.unlock()
            return
        }
        currentPhase = .downloading(version: update.version.description, progress: 0)
        let observer = onPhaseChanged
        stateLock.unlock()
        observer?(.downloading(version: update.version.description, progress: 0))

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let targetAppURL = try self.resolveInstallableTargetAppURL()

                // 1. Download archive with live progress
                let downloadedZip = try await self.downloadArchive(
                    from: update.downloadURL,
                    version: update.version.description
                )

                // 2. Verify SHA256 strictly before extracting anything
                self.publish(.verifying(version: update.version.description))
                let actualSHA = try Self.computeSHA256Hex(of: downloadedZip)
                guard actualSHA == update.sha256 else {
                    try? FileManager.default.removeItem(at: downloadedZip)
                    throw UpdateError.digestMismatch
                }

                // 3. Extract into isolated temporary staging directory & validate bundle integrity
                let stageRoot = FileManager.default.temporaryDirectory
                    .appendingPathComponent("keymote-update-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: stageRoot, withIntermediateDirectories: true)

                do {
                    try Self.runTool("/usr/bin/ditto", arguments: ["-x", "-k", downloadedZip.path, stageRoot.path])
                    try? FileManager.default.removeItem(at: downloadedZip)

                    let stagedApp = stageRoot.appendingPathComponent("Keymote.app", isDirectory: true)
                    guard FileManager.default.fileExists(atPath: stagedApp.path) else {
                        throw UpdateError.missingAppBundle
                    }

                    // Clear quarantine flag on extracted app before running pre-flight verification
                    _ = try? Self.runTool("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", stagedApp.path])

                    // Verify Bundle ID, code signature, and headless `--self-test`
                    try Self.verifyStagedApp(stagedApp)

                    // 4. Spawn detached atomic swap + relaunch helper, then cleanly terminate current app
                    self.publish(.installing(version: update.version.description))
                    try Self.spawnAtomicSwapAndRelaunch(
                        oldPID: ProcessInfo.processInfo.processIdentifier,
                        targetApp: targetAppURL,
                        stagedApp: stagedApp,
                        stageRoot: stageRoot
                    )

                    onRequestTerminate()
                } catch {
                    try? FileManager.default.removeItem(at: stageRoot)
                    throw error
                }
            } catch let updateErr as UpdateError {
                self.publish(.error(stage: updateErr.stage, message: updateErr.localizedDescription))
            } catch {
                self.publish(.error(stage: .install, message: error.localizedDescription))
            }
        }

        stateLock.lock()
        activeTask = task
        stateLock.unlock()
    }

    // MARK: - Networking

    private func fetchAndEvaluateWithRetry() async -> Result<UpdateEvaluationResult, Error> {
        do {
            return .success(try await fetchAndEvaluateOnce())
        } catch {
            // Single automatic retry after 900ms for transient proxy/network hiccups.
            try? await Task.sleep(nanoseconds: 900_000_000)
            do {
                return .success(try await fetchAndEvaluateOnce())
            } catch {
                return .failure(error)
            }
        }
    }

    private func fetchAndEvaluateOnce() async throws -> UpdateEvaluationResult {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: manifestURL)
        request.setValue("Keymote/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw UpdateError.httpStatus(stage: .check, statusCode: code)
        }

        let manifest = try JSONDecoder().decode(UpdateManifest.self, from: data)
        return UpdateManifestEvaluator.evaluate(currentVersion: currentVersion, manifest: manifest)
    }

    private func downloadArchive(from url: URL, version: String) async throws -> URL {
        let destURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("keymote-download-\(UUID().uuidString).zip")

        let delegate = DownloadDelegate(destinationURL: destURL) { [weak self] progress in
            self?.publish(.downloading(version: version, progress: progress))
        }

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("Keymote/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        return try await delegate.start(with: session, request: request)
    }

    // MARK: - Verification & Atomic Replacement

    private func resolveInstallableTargetAppURL() throws -> URL {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        guard bundleURL.pathExtension.lowercased() == "app" else {
            throw UpdateError.notPackagedApp
        }
        let parentDir = bundleURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            throw UpdateError.targetNotWritable(parentDir.path)
        }
        return bundleURL
    }

    public static func computeSHA256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 64 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func verifyStagedApp(_ appURL: URL) throws {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let bundleID = dict["CFBundleIdentifier"] as? String,
              bundleID == expectedBundleIdentifier else {
            throw UpdateError.bundleIDMismatch
        }

        let execURL = appURL.appendingPathComponent("Contents/MacOS/Keymote")
        guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
            throw UpdateError.missingAppBundle
        }

        do {
            try runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", appURL.path])
        } catch {
            throw UpdateError.signatureVerificationFailed
        }

        do {
            try runTool(execURL.path, arguments: ["--self-test"])
        } catch {
            throw UpdateError.selfTestFailed
        }
    }

    private static func spawnAtomicSwapAndRelaunch(
        oldPID: Int32,
        targetApp: URL,
        stagedApp: URL,
        stageRoot: URL
    ) throws {
        let script = """
        OLD_PID="$1"
        TARGET="$2"
        STAGED="$3"
        STAGE_ROOT="$4"
        BACKUP="${TARGET}.updating-backup-$$"

        # Wait up to 10s for the old Keymote process to restore hidutil & exit cleanly
        i=0
        while kill -0 "$OLD_PID" 2>/dev/null && [ "$i" -lt 100 ]; do
          sleep 0.1
          i=$((i + 1))
        done

        rm -rf "$BACKUP"
        if mv "$TARGET" "$BACKUP"; then
          if mv "$STAGED" "$TARGET"; then
            rm -rf "$BACKUP" "$STAGE_ROOT"
            /usr/bin/open "$TARGET" >/dev/null 2>&1 || true
            exit 0
          else
            # Roll back immediately if placing the new bundle fails
            mv "$BACKUP" "$TARGET" 2>/dev/null || true
            rm -rf "$STAGE_ROOT"
            exit 1
          fi
        else
          rm -rf "$STAGE_ROOT"
          exit 1
        fi
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script, "keymote-updater", String(oldPID), targetApp.path, stagedApp.path, stageRoot.path]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    @discardableResult
    private static func runTool(_ executable: String, arguments: [String]) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errText = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw UpdateError.toolFailed(executable: executable, detail: errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    private func publish(_ phase: AppUpdatePhase) {
        stateLock.lock()
        currentPhase = phase
        let observer = onPhaseChanged
        stateLock.unlock()
        observer?(phase)
    }

    // MARK: - Internal Errors & Download Delegate

    private enum UpdateError: LocalizedError {
        case httpStatus(stage: AppUpdateErrorStage, statusCode: Int)
        case digestMismatch
        case missingAppBundle
        case bundleIDMismatch
        case signatureVerificationFailed
        case selfTestFailed
        case notPackagedApp
        case targetNotWritable(String)
        case toolFailed(executable: String, detail: String)

        var stage: AppUpdateErrorStage {
            switch self {
            case .httpStatus(let s, _): return s
            case .digestMismatch, .missingAppBundle, .bundleIDMismatch, .signatureVerificationFailed, .selfTestFailed:
                return .verify
            case .notPackagedApp, .targetNotWritable, .toolFailed:
                return .install
            }
        }

        var errorDescription: String? {
            switch self {
            case .httpStatus(_, let code):
                return L10n.tr("update.err.httpStatus", code)
            case .digestMismatch:
                return L10n.tr("update.err.shaMismatch")
            case .missingAppBundle:
                return L10n.tr("update.err.missingBundle")
            case .bundleIDMismatch:
                return L10n.tr("update.err.bundleID")
            case .signatureVerificationFailed:
                return L10n.tr("update.err.signature")
            case .selfTestFailed:
                return L10n.tr("update.err.selfTest")
            case .notPackagedApp:
                return L10n.tr("update.err.notPackaged")
            case .targetNotWritable(let dir):
                return L10n.tr("update.err.notWritable", dir)
            case .toolFailed(_, let detail):
                return detail.isEmpty ? L10n.tr("update.err.installGeneric") : detail
            }
        }
    }

    private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        private let destinationURL: URL
        private let onProgress: @Sendable (Double?) -> Void
        private let lock = NSLock()
        private var continuation: CheckedContinuation<URL, Error>?
        private var completed = false

        init(destinationURL: URL, onProgress: @escaping @Sendable (Double?) -> Void) {
            self.destinationURL = destinationURL
            self.onProgress = onProgress
        }

        func start(with session: URLSession, request: URLRequest) async throws -> URL {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                self.continuation = cont
                lock.unlock()
                let task = session.downloadTask(with: request)
                task.resume()
            }
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            if totalBytesExpectedToWrite > 0 {
                let ratio = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
                onProgress(ratio)
            } else {
                onProgress(nil)
            }
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                finish(with: .failure(UpdateError.httpStatus(stage: .download, statusCode: http.statusCode)))
                return
            }
            do {
                try? FileManager.default.removeItem(at: destinationURL)
                try FileManager.default.moveItem(at: location, to: destinationURL)
                onProgress(1.0)
                finish(with: .success(destinationURL))
            } catch {
                finish(with: .failure(error))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                finish(with: .failure(error))
            }
        }

        private func finish(with result: Result<URL, Error>) {
            lock.lock()
            guard !completed, let cont = continuation else {
                lock.unlock()
                return
            }
            completed = true
            continuation = nil
            lock.unlock()
            cont.resume(with: result)
        }
    }
}
