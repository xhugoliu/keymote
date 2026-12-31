import Foundation
import KeymoteCore
import Testing

@Suite("In-App Update Manifest & SemVer Evaluation")
struct AppUpdateTests {
    @Test("SemanticVersion parses, formats, and compares releases & prereleases strictly")
    func semVerComparison() throws {
        let v016 = try #require(SemanticVersion(parsing: "v0.16.1"))
        let v100rc = try #require(SemanticVersion(parsing: "1.0.0-rc.1"))
        let v100 = try #require(SemanticVersion(parsing: "1.0.0"))
        let v101 = try #require(SemanticVersion(parsing: "1.0.1"))
        let v110 = try #require(SemanticVersion(parsing: "1.10.0"))
        let v120 = try #require(SemanticVersion(parsing: "1.2.0"))

        #expect(v016 < v100rc)
        #expect(v100rc < v100)
        #expect(v100 < v101)
        #expect(v101 < v120)
        #expect(v120 < v110)
        #expect(v100 == SemanticVersion(parsing: "v1.0.0+build30"))
        #expect(SemanticVersion(parsing: "not-a-version") == nil)
        #expect(SemanticVersion(parsing: "1.0") == nil)
    }

    @Test("UpdateManifestEvaluator accepts newer trusted GitHub Release manifests and rejects tampered ones")
    func manifestEvaluationAndSecurityGuards() throws {
        let validSHA = String(repeating: "a", count: 64)
        let manifest = UpdateManifest(
            version: "1.1.0",
            tag: "v1.1.0",
            publishedAt: "2027-01-15T12:00:00Z",
            releaseURL: "https://github.com/xhugoliu/keymote/releases/tag/v1.1.0",
            minimumMacOS: "14.0",
            notarized: false,
            platforms: [
                "macos-arm64": UpdatePlatformAsset(
                    url: "https://github.com/xhugoliu/keymote/releases/download/v1.1.0/Keymote-v1.1.0-arm64.zip",
                    sha256: validSHA
                ),
            ]
        )

        // Round-trip Codable check
        let data = try JSONEncoder().encode(manifest)
        let decoded = try JSONDecoder().decode(UpdateManifest.self, from: data)
        #expect(decoded == manifest)

        // Newer version -> available
        let res = UpdateManifestEvaluator.evaluate(currentVersion: "1.0.0", manifest: decoded, platformKey: "macos-arm64")
        guard case .available(let update) = res else {
            Issue.record("Expected .available, got \(res)")
            return
        }
        #expect(update.version == SemanticVersion(major: 1, minor: 1, patch: 0))
        #expect(update.sha256 == validSHA)
        #expect(update.tag == "v1.1.0")

        // Same or older version -> upToDate
        #expect(UpdateManifestEvaluator.evaluate(currentVersion: "1.1.0", manifest: decoded, platformKey: "macos-arm64") == .upToDate)
        #expect(UpdateManifestEvaluator.evaluate(currentVersion: "1.2.0", manifest: decoded, platformKey: "macos-arm64") == .upToDate)

        // Untrusted host -> rejected
        let evilManifest = UpdateManifest(
            version: "2.0.0",
            platforms: [
                "macos-arm64": UpdatePlatformAsset(
                    url: "https://evil.example.com/Keymote.zip",
                    sha256: validSHA
                ),
            ]
        )
        if case .invalidManifest = UpdateManifestEvaluator.evaluate(currentVersion: "1.0.0", manifest: evilManifest, platformKey: "macos-arm64") {
            // Expected
        } else {
            Issue.record("Expected untrusted host to be rejected")
        }

        // Invalid SHA256 -> rejected
        let badSHAManifest = UpdateManifest(
            version: "2.0.0",
            platforms: [
                "macos-arm64": UpdatePlatformAsset(
                    url: "https://github.com/xhugoliu/keymote/releases/download/v2.0.0/Keymote-v2.0.0-arm64.zip",
                    sha256: "short"
                ),
            ]
        )
        if case .invalidManifest = UpdateManifestEvaluator.evaluate(currentVersion: "1.0.0", manifest: badSHAManifest, platformKey: "macos-arm64") {
            // Expected
        } else {
            Issue.record("Expected malformed SHA256 to be rejected")
        }
    }
}
