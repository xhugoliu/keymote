import Foundation

/// Single source of truth for Keymote's semantic version.
/// Read by `KeymoteApp` (`--version`), `scripts/build-app.sh`, and GitHub Actions release verification.
public enum KeymoteVersion {
    public static let current = "1.0.3"
}
