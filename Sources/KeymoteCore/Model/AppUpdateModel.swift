import Foundation

/// Strict Semantic Versioning parser & comparator (`MAJOR.MINOR.PATCH[-prerelease]`).
public struct SemanticVersion: Equatable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        self.prerelease = prerelease
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        // Strip optional build metadata (+...)
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }
        guard !trimmed.isEmpty else { return nil }

        let corePart: String
        let preParts: [String]
        if let dashIdx = trimmed.firstIndex(of: "-") {
            corePart = String(trimmed[..<dashIdx])
            let preStr = String(trimmed[trimmed.index(after: dashIdx)...])
            guard !preStr.isEmpty else { return nil }
            let split = preStr.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !split.contains(where: \.isEmpty) else { return nil }
            preParts = split
        } else {
            corePart = trimmed
            preParts = []
        }

        let nums = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard nums.count == 3,
              let maj = Int(nums[0]), maj >= 0,
              let min = Int(nums[1]), min >= 0,
              let pat = Int(nums[2]), pat >= 0 else {
            return nil
        }
        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = preParts
    }

    public var isPrerelease: Bool {
        !prerelease.isEmpty
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        return prerelease.isEmpty ? core : "\(core)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // Per SemVer 2.0.0: a release without prerelease identifiers has higher precedence than a prerelease.
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = min(lhs.prerelease.count, rhs.prerelease.count)
        for i in 0..<count {
            let a = lhs.prerelease[i]
            let b = rhs.prerelease[i]
            if a == b { continue }
            switch (Int(a), Int(b)) {
            case (let ai?, let bi?):
                return ai < bi
            case (.some, .none):
                return true // Numeric identifiers have lower precedence than non-numeric
            case (.none, .some):
                return false
            case (.none, .none):
                return a < b
            }
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

/// Platform download asset descriptor inside `latest.json`.
public struct UpdatePlatformAsset: Codable, Equatable, Hashable, Sendable {
    public let url: String
    public let sha256: String

    public init(url: String, sha256: String) {
        self.url = url
        self.sha256 = sha256
    }
}

/// Static JSON manifest attached to every GitHub Release as `latest.json`.
public struct UpdateManifest: Codable, Equatable, Hashable, Sendable {
    public let version: String
    public let tag: String?
    public let publishedAt: String?
    public let releaseURL: String?
    public let minimumMacOS: String?
    public let notarized: Bool?
    public let platforms: [String: UpdatePlatformAsset]

    public init(
        version: String,
        tag: String? = nil,
        publishedAt: String? = nil,
        releaseURL: String? = nil,
        minimumMacOS: String? = nil,
        notarized: Bool? = nil,
        platforms: [String: UpdatePlatformAsset]
    ) {
        self.version = version
        self.tag = tag
        self.publishedAt = publishedAt
        self.releaseURL = releaseURL
        self.minimumMacOS = minimumMacOS
        self.notarized = notarized
        self.platforms = platforms
    }
}

/// Validated update ready for in-app download and atomic installation.
public struct AvailableAppUpdate: Equatable, Hashable, Sendable {
    public let version: SemanticVersion
    public let tag: String
    public let downloadURL: URL
    public let sha256: String
    public let releasePageURL: URL
    public let publishedAt: String?
    public let notarized: Bool

    public init(
        version: SemanticVersion,
        tag: String,
        downloadURL: URL,
        sha256: String,
        releasePageURL: URL,
        publishedAt: String?,
        notarized: Bool
    ) {
        self.version = version
        self.tag = tag
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.releasePageURL = releasePageURL
        self.publishedAt = publishedAt
        self.notarized = notarized
    }
}

public enum AppUpdateErrorStage: String, Equatable, Hashable, Sendable {
    case check
    case download
    case verify
    case install
}

public enum AppUpdatePhase: Equatable, Sendable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AvailableAppUpdate)
    case downloading(version: String, progress: Double?)
    case verifying(version: String)
    case installing(version: String)
    case error(stage: AppUpdateErrorStage, message: String)

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        case .idle, .upToDate, .available, .error:
            return false
        }
    }

    public var availableUpdate: AvailableAppUpdate? {
        if case .available(let u) = self { return u }
        return nil
    }
}

public enum UpdateEvaluationResult: Equatable, Sendable {
    case upToDate
    case available(AvailableAppUpdate)
    case invalidManifest(String)
}

/// Pure, unit-testable evaluator for Keymote's GitHub Releases `latest.json` update manifest.
public enum UpdateManifestEvaluator {
    public static let repositorySlug = "xhugoliu/keymote"
    public static let defaultManifestURL = URL(string: "https://github.com/\(repositorySlug)/releases/latest/download/latest.json")!
    public static let defaultReleasesPageURL = URL(string: "https://github.com/\(repositorySlug)/releases/latest")!

    public static var currentPlatformKey: String {
        #if arch(arm64)
        return "macos-arm64"
        #else
        return "macos-x86_64"
        #endif
    }

    public static func evaluate(
        currentVersion: String = KeymoteVersion.current,
        manifest: UpdateManifest,
        platformKey: String = currentPlatformKey,
        allowedRepoSlug: String = repositorySlug
    ) -> UpdateEvaluationResult {
        guard let currentSemVer = SemanticVersion(parsing: currentVersion) else {
            return .invalidManifest("Invalid current version: \(currentVersion)")
        }
        guard let remoteSemVer = SemanticVersion(parsing: manifest.version) else {
            return .invalidManifest("Invalid manifest version: \(manifest.version)")
        }
        guard remoteSemVer > currentSemVer else {
            return .upToDate
        }

        guard let asset = manifest.platforms[platformKey] else {
            return .invalidManifest("No update artifact for platform \(platformKey)")
        }

        guard let downloadURL = URL(string: asset.url),
              isTrustedDownloadURL(downloadURL, allowedRepoSlug: allowedRepoSlug) else {
            return .invalidManifest("Untrusted update download URL")
        }

        let normalizedSHA = asset.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isValidSHA256Hex(normalizedSHA) else {
            return .invalidManifest("Invalid SHA256 digest in update manifest")
        }

        let tag = manifest.tag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? manifest.tag!
            : "v\(remoteSemVer.description)"
        let fallbackReleaseURL = URL(string: "https://github.com/\(allowedRepoSlug)/releases/tag/\(tag)")
            ?? defaultReleasesPageURL
        let releasePageURL: URL
        if let rawRelease = manifest.releaseURL,
           let parsed = URL(string: rawRelease),
           parsed.scheme?.lowercased() == "https",
           parsed.host?.lowercased() == "github.com" {
            releasePageURL = parsed
        } else {
            releasePageURL = fallbackReleaseURL
        }

        return .available(
            AvailableAppUpdate(
                version: remoteSemVer,
                tag: tag,
                downloadURL: downloadURL,
                sha256: normalizedSHA,
                releasePageURL: releasePageURL,
                publishedAt: manifest.publishedAt,
                notarized: manifest.notarized ?? false
            )
        )
    }

    public static func isTrustedDownloadURL(_ url: URL, allowedRepoSlug: String = repositorySlug) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        if host == "github.com" {
            let expectedPrefix = "/\(allowedRepoSlug.lowercased())/releases/download/"
            return url.path.lowercased().hasPrefix(expectedPrefix)
        }
        if host == "objects.githubusercontent.com" || host == "release-assets.githubusercontent.com" {
            return true
        }
        return false
    }

    public static func isValidSHA256Hex(_ hex: String) -> Bool {
        guard hex.count == 64 else { return false }
        return hex.allSatisfy { ch in
            (ch >= "0" && ch <= "9") || (ch >= "a" && ch <= "f")
        }
    }
}
