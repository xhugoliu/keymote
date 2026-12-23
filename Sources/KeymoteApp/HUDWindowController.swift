import AppKit
import Combine
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Non-activating floating HUD displaying a minimal active-layer pill
/// and an RC003 13-key `which-key` card when in a transient prefix or pinned by the user.
@MainActor
final class HUDWindowController {
    private let panel: NSPanel
    private var cancellable: AnyCancellable?
    private var lastLayerID: LayerID?
    private var layerFlashActive: Bool = false
    private var layerFlashWorkItem: DispatchWorkItem?
    private var latestArgs: (snapshot: RuntimeStateSnapshot, badgeEnabled: Bool, pinned: Bool)?

    init(viewModel: AppViewModel) {
        let contentView = HUDRootView(viewModel: viewModel)
        let hosting = NSHostingView(rootView: contentView)

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 340),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = hosting
        self.panel = p

        cancellable = Publishers.CombineLatest3(
            viewModel.$snapshot,
            viewModel.$hudBadgeEnabled,
            viewModel.$pinWhichKeyCard
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] snapshot, badgeEnabled, pinned in
            self?.handleUpdate(snapshot: snapshot, badgeEnabled: badgeEnabled, pinned: pinned)
        }
    }

    private func handleUpdate(snapshot: RuntimeStateSnapshot, badgeEnabled: Bool, pinned: Bool) {
        latestArgs = (snapshot, badgeEnabled, pinned)

        let currentLayer = snapshot.hud.activeLayerID
        if let prev = lastLayerID, prev != currentLayer {
            layerFlashWorkItem?.cancel()
            layerFlashActive = true
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.layerFlashActive = false
                if let args = self.latestArgs {
                    self.updateVisibilityAndFrame(snapshot: args.snapshot, badgeEnabled: args.badgeEnabled, pinned: args.pinned)
                }
            }
            layerFlashWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: item)
        }
        lastLayerID = currentLayer

        updateVisibilityAndFrame(snapshot: snapshot, badgeEnabled: badgeEnabled, pinned: pinned)
    }

    private func updateVisibilityAndFrame(snapshot: RuntimeStateSnapshot, badgeEnabled: Bool, pinned: Bool) {
        let showCard = pinned || snapshot.hud.showWhichKeyCard
        let showPill = badgeEnabled && (
            layerFlashActive ||
            snapshot.hud.source != .base ||
            snapshot.hud.activeContinuousLabel != nil ||
            snapshot.hud.pressedKey != nil
        )

        guard showCard || showPill else {
            panel.orderOut(nil)
            return
        }

        let size = showCard ? NSSize(width: 280, height: 420) : NSSize(width: 240, height: 46)
        positionPanel(size: size)
        panel.orderFrontRegardless()
    }

    private func positionPanel(size: NSSize) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }
        let x = visibleFrame.midX - size.width / 2
        let y = visibleFrame.minY + 26
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }
}

private struct HUDRootView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let hud = viewModel.snapshot.hud
        let showCard = viewModel.pinWhichKeyCard || hud.showWhichKeyCard

        VStack(spacing: 8) {
            Spacer(minLength: 0)

            if showCard {
                WhichKeyRemoteCard(hud: hud)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            LayerPillView(hud: hud)
        }
        .padding(6)
        .animation(.easeOut(duration: 0.12), value: showCard)
        .animation(.easeOut(duration: 0.08), value: hud.pressedKey)
    }
}

private struct LayerPillView: View {
    let hud: HUDSnapshot

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(accentColor)
                .frame(width: 8, height: 8)

            Text(hud.activeLayerName)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)

            Text(hud.source.badgeText)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.12)))

            if let activity = hud.activeContinuousLabel {
                Text(activity)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.80))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(accentColor.opacity(0.55), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.32), radius: 8, y: 3)
    }

    private var accentColor: Color {
        Color(hex: hud.activeLayerAccentHex) ?? .green
    }
}

private struct WhichKeyRemoteCard: View {
    let hud: HUDSnapshot

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Keymote · \(hud.activeLayerName)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("RC003")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }

            // Row 1: Power & Voice
            HStack(spacing: 24) {
                keyCell(.power, width: 96)
                keyCell(.voice, width: 96)
            }

            // Row 2: D-Pad cross
            VStack(spacing: 6) {
                keyCell(.up, width: 76)
                HStack(spacing: 6) {
                    keyCell(.left, width: 70)
                    keyCell(.ok, width: 70)
                    keyCell(.right, width: 70)
                }
                keyCell(.down, width: 76)
            }

            // Row 3: Lower 3x2 grid
            HStack(spacing: 14) {
                VStack(spacing: 6) {
                    keyCell(.back, width: 100)
                    keyCell(.home, width: 100)
                    keyCell(.menu, width: 100)
                }
                VStack(spacing: 6) {
                    keyCell(.volUp, width: 100)
                    keyCell(.volDown, width: 100)
                    keyCell(.tv, width: 100)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.84))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }

    private func keyCell(_ key: KeyID, width: CGFloat) -> some View {
        let descriptor = RC003HardwareSpec.descriptorByKey[key]
        let summary = hud.keySummaries[key]
        let isPressed = hud.pressedKey == key
        let isBound = summary != nil

        return VStack(spacing: 1) {
            Text(descriptor?.shortLabel ?? key.rawValue)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(isPressed ? .black.opacity(0.75) : .white.opacity(0.5))

            Text(summary?.primaryLabel ?? "—")
                .font(.system(size: 11, weight: isBound ? .semibold : .regular, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(isPressed ? .black : (isBound ? .white : .white.opacity(0.28)))

            if let secondary = summary?.secondaryLabel {
                Text(secondary)
                    .font(.system(size: 8, weight: .regular, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(isPressed ? .black.opacity(0.7) : .white.opacity(0.55))
            }
        }
        .frame(width: width, height: 38)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isPressed
                        ? Color.green
                        : (isBound ? Color.white.opacity(0.12) : Color.white.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isPressed ? Color.white : Color.white.opacity(isBound ? 0.22 : 0.08),
                            lineWidth: isPressed ? 1.5 : 0.8
                        )
                )
        )
    }
}

private extension Color {
    init?(hex: String?) {
        guard let hex else { return nil }
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
