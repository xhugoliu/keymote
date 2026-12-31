import AppKit
import KeymoteCore
import SwiftUI

/// Cohesive CrAnE achromatic control primitives for the Settings window.
/// Every metric derives strictly from `KM.Space`, `KM.Radius`, `KM.Layout`, `KM.Stroke`, and `KM.TypeScale`
/// (2pt/4pt spacing scale, mathematically concentric continuous corners, zero macOS Aqua blue accents).

// MARK: - Monochrome Pill Toggle Switch

struct KMToggleSwitch: View {
    @Binding var isOn: Bool
    let palette: KM.PopoverPalette

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? palette.activeFill : palette.line)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isOn ? palette.activeFill : palette.lineStrong.opacity(0.65), lineWidth: KM.Stroke.hairline)
                    )
                    .frame(width: 30, height: 18)

                Circle()
                    .fill(isOn ? palette.activeInk : palette.surfaceRaised)
                    .shadow(color: Color.black.opacity(0.14), radius: 1, y: 0.5)
                    .frame(width: 14, height: 14)
                    .padding(KM.Space.xxxs)
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: KM.Motion.snappy), value: isOn)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Monochrome Checkbox Row

struct KMCheckboxRow: View {
    let title: String
    @Binding var isOn: Bool
    let palette: KM.PopoverPalette
    var font: Font = KM.TypeScale.caption(.regular)
    var disabled: Bool = false

    var body: some View {
        Button {
            guard !disabled else { return }
            isOn.toggle()
        } label: {
            HStack(spacing: KM.Space.xs) {
                ZStack {
                    RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                        .fill(isOn ? palette.activeFill : palette.surfaceRaised)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                .strokeBorder(isOn ? palette.activeFill : palette.lineStrong, lineWidth: KM.Stroke.hairline)
                        )
                        .frame(width: 14, height: 14)

                    if isOn {
                        Image(systemName: "checkmark")
                            .font(KM.TypeScale.micro(.bold))
                            .foregroundStyle(palette.activeInk)
                    }
                }

                Text(title)
                    .font(font)
                    .foregroundStyle(disabled ? palette.inkMuted : palette.inkPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
            .opacity(disabled ? 0.55 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// MARK: - Monochrome Segmented Control (Exact Concentric Radii: 4 + 4 = 8)

struct KMSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let palette: KM.PopoverPalette
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: KM.Space.xxs) {
            ForEach(options, id: \.self) { option in
                let selected = (selection == option)
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .font(KM.TypeScale.caption(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xxs)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Layout.segmentedInnerRadius, style: .continuous)
                                .fill(selected ? palette.activeFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(KM.Layout.segmentedInset)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                .fill(palette.canvas)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }
}

// MARK: - Monochrome Menu Dropdown Picker

struct KMMenuPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let palette: KM.PopoverPalette
    var leadingIcon: String? = nil
    let title: (Option) -> String

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    HStack {
                        Text(title(option))
                        if selection == option {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: KM.Space.xs) {
                if let leadingIcon {
                    Image(systemName: leadingIcon)
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                }

                Text(title(selection))
                    .font(KM.TypeScale.label(.medium))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: KM.Space.xs)

                Image(systemName: "chevron.up.chevron.down")
                    .font(KM.TypeScale.micro(.semibold))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, KM.Space.sm)
            .frame(height: KM.Layout.settingsControlHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

// MARK: - Monochrome Hairline TextField

struct KMTextField: View {
    let placeholder: String
    @Binding var text: String
    let palette: KM.PopoverPalette
    var mono: Bool = false
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(KM.TypeScale.label(.regular, mono: mono))
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, KM.Space.sm)
            .frame(height: KM.Layout.settingsControlHeight)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )
            .focusEffectDisabled()
            .onSubmit {
                onSubmit?()
            }
    }
}

// MARK: - Monochrome Inline Stepper Pill (`−  240 ms  +`)

struct KMStepperPill: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let unit: String
    let palette: KM.PopoverPalette

    var body: some View {
        HStack(spacing: 0) {
            Button {
                value = max(range.lowerBound, value - step)
            } label: {
                Text("−")
                    .font(KM.TypeScale.label(.semibold, mono: true))
                    .foregroundStyle(value <= range.lowerBound ? palette.inkMuted : palette.inkPrimary)
                    .frame(width: KM.Space.xl, height: KM.Layout.settingsControlHeight - 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(value <= range.lowerBound)

            Rectangle()
                .fill(palette.line)
                .frame(width: KM.Stroke.hairline, height: 14)

            Text(unit.isEmpty ? "\(value)" : "\(value) \(unit)")
                .font(KM.TypeScale.caption(.medium, mono: true))
                .foregroundStyle(palette.inkPrimary)
                .frame(minWidth: 56)
                .padding(.horizontal, KM.Space.xs)

            Rectangle()
                .fill(palette.line)
                .frame(width: KM.Stroke.hairline, height: 14)

            Button {
                value = min(range.upperBound, value + step)
            } label: {
                Text("+")
                    .font(KM.TypeScale.label(.semibold, mono: true))
                    .foregroundStyle(value >= range.upperBound ? palette.inkMuted : palette.inkPrimary)
                    .frame(width: KM.Space.xl, height: KM.Layout.settingsControlHeight - 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(value >= range.upperBound)
        }
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(palette.surfaceRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }
}

// MARK: - Adaptive Horizontal Tab Strip (Hug Content When Fits, Smooth Scroll + Intact Border When Overflowing)

struct KMHorizontalTabStrip<Content: View>: View {
    let palette: KM.PopoverPalette
    var fill: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
        let bg = fill ?? palette.surface

        ViewThatFits(in: .horizontal) {
            HStack(spacing: KM.Space.xxs) {
                content()
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(KM.Layout.tabBarInset)
            .background(shape.fill(bg))
            .overlay(shape.strokeBorder(palette.line, lineWidth: KM.Stroke.hairline))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: KM.Space.xxs) {
                    content()
                }
                .padding(KM.Layout.tabBarInset)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(shape.fill(bg))
            .clipShape(shape)
            .overlay(shape.strokeBorder(palette.line, lineWidth: KM.Stroke.hairline))
        }
    }
}

// MARK: - Architectural Form Row (Fixed Left Label Axis)

struct KMFormRow<Content: View>: View {
    let label: String
    let palette: KM.PopoverPalette
    var labelWidth: CGFloat = 72
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: KM.Space.md) {
            Text(label)
                .font(KM.TypeScale.caption(.medium))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: labelWidth, alignment: .leading)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Unified 52pt Page Header & Concentric Section Card

struct KMPageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let palette: KM.PopoverPalette
    @ViewBuilder let trailing: () -> Trailing

    init(
        title: String,
        subtitle: String? = nil,
        palette: KM.PopoverPalette,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.palette = palette
        self.trailing = trailing
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: KM.Space.md) {
                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    Text(title)
                        .font(KM.TypeScale.title(.semibold))
                        .foregroundStyle(palette.inkPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(KM.TypeScale.caption(.regular))
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: KM.Space.sm)
                trailing()
            }
            .padding(.horizontal, KM.Space.xl)
            .frame(height: KM.Layout.settingsHeaderHeight)

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)
        }
    }
}

struct KMSectionCard<Accessory: View, Content: View>: View {
    let title: String
    var badge: String? = nil
    var subtitle: String? = nil
    let palette: KM.PopoverPalette
    @ViewBuilder let headerAccessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        badge: String? = nil,
        subtitle: String? = nil,
        palette: KM.PopoverPalette,
        @ViewBuilder headerAccessory: @escaping () -> Accessory = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.badge = badge
        self.subtitle = subtitle
        self.palette = palette
        self.headerAccessory = headerAccessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack(alignment: .top, spacing: KM.Space.sm) {
                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    HStack(spacing: KM.Space.sm) {
                        Text(title)
                            .font(KM.TypeScale.body(.semibold))
                            .foregroundStyle(palette.inkPrimary)
                        if let badge, !badge.isEmpty {
                            Text(badge)
                                .font(KM.TypeScale.micro(.medium, mono: true))
                                .foregroundStyle(palette.inkMuted)
                                .padding(.horizontal, KM.Space.xs)
                                .padding(.vertical, KM.Space.xxxs)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                        .fill(palette.canvas)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                        )
                                )
                        }
                    }
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(KM.TypeScale.caption(.regular))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
                Spacer(minLength: 0)
                headerAccessory()
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            content()
        }
        .padding(KM.Layout.settingsCardInset)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }
}

// MARK: - Custom CrAnE Floating Overlay ScrollView (Replaces Clunky Native macOS Scrollbar)

private struct SendableObserverToken: @unchecked Sendable {
    let token: NSObjectProtocol
}

@MainActor
private final class KMScrollController: ObservableObject {
    @Published var contentHeight: CGFloat = 0
    @Published var viewportHeight: CGFloat = 0
    @Published var scrollOffset: CGFloat = 0
    @Published var isScrolling: Bool = false
    @Published var isHoveringRail: Bool = false
    @Published var isDraggingThumb: Bool = false

    private weak var scrollView: NSScrollView?
    nonisolated(unsafe) private var observerTokens: [SendableObserverToken] = []
    private var fadeWorkItem: DispatchWorkItem?
    private var dragStartOffset: CGFloat = 0

    deinit {
        let tokens = observerTokens
        if !tokens.isEmpty {
            DispatchQueue.main.async {
                for box in tokens {
                    NotificationCenter.default.removeObserver(box.token)
                }
            }
        }
    }

    var isScrollable: Bool {
        contentHeight > viewportHeight + 2
    }

    var maxScrollOffset: CGFloat {
        max(0, contentHeight - viewportHeight)
    }

    var shouldShowScrollbar: Bool {
        isScrollable && (isScrolling || isHoveringRail || isDraggingThumb)
    }

    func attach(to scrollView: NSScrollView) {
        if self.scrollView === scrollView {
            syncMetrics(markScrolling: false)
            return
        }
        detach()
        self.scrollView = scrollView

        // Completely suppress macOS's classic gray scrollbar gutter even when System Settings has "Always show scroll bars".
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView?.postsFrameChangedNotifications = true

        let center = NotificationCenter.default
        let boundsToken = center.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncMetrics(markScrolling: true)
            }
        }
        observerTokens.append(SendableObserverToken(token: boundsToken))

        if let docView = scrollView.documentView {
            let frameToken = center.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: docView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncMetrics(markScrolling: false)
                }
            }
            observerTokens.append(SendableObserverToken(token: frameToken))
        }

        let scrollFrameToken = center.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncMetrics(markScrolling: false)
            }
        }
        observerTokens.append(SendableObserverToken(token: scrollFrameToken))

        syncMetrics(markScrolling: false)
    }

    func detach() {
        fadeWorkItem?.cancel()
        fadeWorkItem = nil
        for box in observerTokens {
            NotificationCenter.default.removeObserver(box.token)
        }
        observerTokens.removeAll()
        scrollView = nil
    }

    func syncMetrics(markScrolling: Bool) {
        guard let sv = scrollView, let docView = sv.documentView else { return }
        if sv.hasVerticalScroller { sv.hasVerticalScroller = false }
        if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }

        let clipHeight = sv.contentView.bounds.height
        let docHeight = docView.frame.height
        let maxScroll = max(0, docHeight - clipHeight)
        let rawY = sv.contentView.bounds.origin.y
        let topOffset: CGFloat = docView.isFlipped ? rawY : (maxScroll - rawY)
        let clampedOffset = min(max(0, topOffset), maxScroll)

        if abs(viewportHeight - clipHeight) > 0.5 { viewportHeight = clipHeight }
        if abs(contentHeight - docHeight) > 0.5 { contentHeight = docHeight }
        if abs(scrollOffset - clampedOffset) > 0.5 {
            scrollOffset = clampedOffset
            if markScrolling && !isDraggingThumb {
                pulseScrolling()
            }
        }
    }

    func beginDrag() {
        isDraggingThumb = true
        dragStartOffset = scrollOffset
        fadeWorkItem?.cancel()
    }

    func updateDrag(deltaY: CGFloat, trackTravel: CGFloat) {
        guard trackTravel > 1, maxScrollOffset > 0 else { return }
        let ratio = deltaY / trackTravel
        scrollTo(topOffset: dragStartOffset + ratio * maxScrollOffset)
    }

    func endDrag() {
        isDraggingThumb = false
        pulseScrolling()
    }

    func jumpToTrackLocation(y: CGFloat, trackHeight: CGFloat, thumbHeight: CGFloat) {
        let travel = max(1, trackHeight - thumbHeight)
        let centered = min(max(0, y - thumbHeight / 2), travel)
        scrollTo(topOffset: (centered / travel) * maxScrollOffset)
        pulseScrolling()
    }

    private func scrollTo(topOffset: CGFloat) {
        guard let sv = scrollView, let docView = sv.documentView else { return }
        let maxScroll = max(0, docView.frame.height - sv.contentView.bounds.height)
        let clamped = min(max(0, topOffset), maxScroll)
        let targetOriginY = docView.isFlipped ? clamped : (maxScroll - clamped)
        sv.contentView.setBoundsOrigin(NSPoint(x: sv.contentView.bounds.origin.x, y: targetOriginY))
        sv.reflectScrolledClipView(sv.contentView)
        scrollOffset = clamped
    }

    private func pulseScrolling() {
        isScrolling = true
        fadeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isScrolling = false
        }
        fadeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: item)
    }
}

private struct KMScrollViewIntrospector: NSViewRepresentable {
    let controller: KMScrollController

    final class ProbeView: NSView {
        weak var controller: KMScrollController?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachEnclosingScrollView()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attachEnclosingScrollView()
        }

        func attachEnclosingScrollView() {
            guard let controller else { return }
            var cursor: NSView? = superview
            while let view = cursor {
                if let sv = view as? NSScrollView {
                    controller.attach(to: sv)
                    return
                }
                cursor = view.superview
            }
        }
    }

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView(frame: .zero)
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.controller = controller
        nsView.attachEnclosingScrollView()
    }

    static func dismantleNSView(_ nsView: ProbeView, coordinator: ()) {
        nsView.controller?.detach()
    }
}

/// Drop-in replacement for `ScrollView` using Keymote's CrAnE minimalist floating scrollbar:
/// zero gray AppKit track gutter, smooth auto-fade, hover thickness expansion, and 120Hz thumb dragging.
struct KMScrollView<Content: View>: View {
    let palette: KM.PopoverPalette
    @ViewBuilder let content: () -> Content

    @StateObject private var controller = KMScrollController()

    var body: some View {
        ZStack(alignment: .trailing) {
            ScrollView(.vertical, showsIndicators: false) {
                content()
                    .background(
                        KMScrollViewIntrospector(controller: controller)
                            .frame(width: 0, height: 0)
                    )
            }
            .scrollIndicators(.never)

            if controller.isScrollable {
                scrollbarOverlay
            }
        }
    }

    private var scrollbarOverlay: some View {
        GeometryReader { geo in
            let inset = KM.Layout.scrollbarInset
            let trackHeight = max(1, geo.size.height - inset * 2)
            let visibleRatio = min(1.0, controller.viewportHeight / max(1, controller.contentHeight))
            let thumbHeight = max(KM.Layout.scrollbarMinThumbLength, min(trackHeight, trackHeight * visibleRatio))
            let travel = max(0, trackHeight - thumbHeight)
            let progress = controller.maxScrollOffset > 0 ? (controller.scrollOffset / controller.maxScrollOffset) : 0
            let thumbY = inset + travel * min(max(0, progress), 1)
            let active = controller.isHoveringRail || controller.isDraggingThumb
            let thickness = active ? KM.Layout.scrollbarHoverThickness : KM.Layout.scrollbarThickness

            ZStack(alignment: .topTrailing) {
                // Subtle rail background only on hover/drag
                Capsule(style: .continuous)
                    .fill(active ? palette.scrollbarTrackHover : Color.clear)
                    .frame(width: thickness, height: trackHeight)
                    .padding(.top, inset)
                    .padding(.trailing, inset)

                // Floating monochrome thumb pill
                Capsule(style: .continuous)
                    .fill(active ? palette.scrollbarThumbHover : palette.scrollbarThumb)
                    .frame(width: thickness, height: thumbHeight)
                    .offset(y: thumbY)
                    .padding(.trailing, inset)
            }
            .frame(width: KM.Layout.scrollbarHitWidth, height: geo.size.height, alignment: .topTrailing)
            .contentShape(Rectangle())
            .opacity(controller.shouldShowScrollbar ? 1.0 : 0.55)
            .animation(.easeOut(duration: KM.Motion.gentle), value: controller.shouldShowScrollbar)
            .animation(.easeOut(duration: KM.Motion.snappy), value: active)
            .onHover { hovering in
                controller.isHoveringRail = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !controller.isDraggingThumb {
                            // If clicked outside the thumb, jump first; otherwise start smooth thumb drag.
                            let startY = value.startLocation.y
                            if startY < thumbY || startY > thumbY + thumbHeight {
                                controller.jumpToTrackLocation(y: startY - inset, trackHeight: trackHeight, thumbHeight: thumbHeight)
                            }
                            controller.beginDrag()
                        }
                        controller.updateDrag(deltaY: value.translation.height, trackTravel: travel)
                    }
                    .onEnded { _ in
                        controller.endDrag()
                    }
            )
        }
        .frame(width: KM.Layout.scrollbarHitWidth)
    }
}

// MARK: - Unified Categorized SF Symbol Picker (CrAnE Monochrome)

/// Reusable inline 6-category × 12-symbol SF Symbol picker with live preview, custom SF Symbol input,
/// invalid-symbol detection, and reset-to-default control. Shared by Layers, Tools, and Tool Palette cards.
struct KMIconPickerGrid: View {
    let selectedIcon: String?
    let resolvedIcon: String
    let resetLabel: String
    @Binding var category: KeymoteIconCategory
    let palette: KM.PopoverPalette
    let onChange: (String?) -> Void

    private var customInputIsInvalid: Bool {
        guard let raw = selectedIcon?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        return NSImage(systemSymbolName: raw, accessibilityDescription: nil) == nil
    }

    private var previewSymbolName: String {
        if NSImage(systemSymbolName: resolvedIcon, accessibilityDescription: nil) != nil {
            return resolvedIcon
        }
        return "questionmark.square.dashed"
    }

    private static let gridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 4),
        count: 6
    )

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack(spacing: KM.Space.xs) {
                Image(systemName: previewSymbolName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(customInputIsInvalid ? palette.warning : palette.inkPrimary)
                    .frame(width: KM.Layout.settingsControlHeight, height: KM.Layout.settingsControlHeight)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .fill(palette.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .strokeBorder(customInputIsInvalid ? palette.warning : palette.line, lineWidth: KM.Stroke.hairline)
                            )
                    )

                KMTextField(
                    placeholder: resolvedIcon,
                    text: Binding<String>(
                        get: { selectedIcon ?? "" },
                        set: { input in
                            let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
                            onChange(trimmed.isEmpty ? nil : trimmed)
                        }
                    ),
                    palette: palette,
                    mono: true
                )

                if selectedIcon != nil {
                    Button(resetLabel) {
                        onChange(nil)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .fixedSize()
                }
            }

            if customInputIsInvalid {
                Text(L10n.tr("iconPicker.invalidSymbol"))
                    .font(KM.TypeScale.micro(.medium))
                    .foregroundStyle(palette.warning)
            }

            // 6-category segmented bar
            HStack(spacing: 2) {
                ForEach(KeymoteIconCategory.allCases) { cat in
                    let active = (category == cat)
                    Button {
                        category = cat
                    } label: {
                        Text(cat.title)
                            .font(KM.TypeScale.micro(active ? .semibold : .regular))
                            .foregroundStyle(active ? palette.activeInk : palette.inkSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                    .fill(active ? palette.activeFill : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )

            // 6×2 monochrome symbol grid
            LazyVGrid(columns: Self.gridColumns, spacing: 4) {
                ForEach(category.symbols, id: \.self) { sym in
                    let isSelected = (resolvedIcon == sym)
                    Button {
                        onChange(sym)
                    } label: {
                        Image(systemName: sym)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? palette.activeInk : palette.inkPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .fill(isSelected ? palette.activeFill : palette.canvas)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .strokeBorder(isSelected ? palette.activeFill : palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(sym)
                }
            }
        }
    }
}
