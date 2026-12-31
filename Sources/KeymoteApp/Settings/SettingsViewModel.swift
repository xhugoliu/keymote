import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac

enum SettingsTab: String, CaseIterable, Identifiable {
    case layersAndKeys
    case tools
    case appRules
    case inputAndTiming
    case voice
    case generalAndAppearance
    case configAndSecurity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layersAndKeys: return L10n.tr("settings.tab.layersAndKeys")
        case .tools: return L10n.tr("settings.tab.tools")
        case .appRules: return L10n.tr("settings.tab.appRules")
        case .inputAndTiming: return L10n.tr("settings.tab.inputAndTiming")
        case .voice: return L10n.tr("settings.tab.voice")
        case .generalAndAppearance: return L10n.tr("settings.tab.generalAndAppearance")
        case .configAndSecurity: return L10n.tr("settings.tab.configAndSecurity")
        }
    }

    var symbolName: String {
        switch self {
        case .layersAndKeys: return "av.remote"
        case .tools: return KeymoteIconCatalog.Chrome.tools
        case .appRules: return KeymoteIconCatalog.Chrome.appRules
        case .inputAndTiming: return KeymoteIconCatalog.Chrome.inputAndTiming
        case .voice: return "mic"
        case .generalAndAppearance: return KeymoteIconCatalog.Chrome.generalAndAppearance
        case .configAndSecurity: return KeymoteIconCatalog.Chrome.configAndSecurity
        }
    }
}

enum ToolsSubtab: String, CaseIterable, Identifiable {
    case gridPointer
    case virtualKeyboard
    case toolPalette
    case appSwitcher

    var id: String { rawValue }

    var toolID: ToolID {
        switch self {
        case .gridPointer: return .gridPointer
        case .virtualKeyboard: return .virtualKeyboard
        case .toolPalette: return .toolPalette
        case .appSwitcher: return .appSwitcher
        }
    }

    var title: String {
        switch self {
        case .gridPointer: return L10n.tr("toolsTab.subtab.gridPointer")
        case .virtualKeyboard: return L10n.tr("toolsTab.subtab.virtualKeyboard")
        case .toolPalette: return L10n.tr("toolsTab.subtab.toolPalette")
        case .appSwitcher: return L10n.tr("toolsTab.subtab.appSwitcher")
        }
    }

    var symbolName: String {
        KeymoteIconCatalog.defaultToolIcon(for: toolID)
    }

    init?(toolID: ToolID) {
        switch toolID {
        case .gridPointer: self = .gridPointer
        case .virtualKeyboard: self = .virtualKeyboard
        case .toolPalette: self = .toolPalette
        case .appSwitcher: self = .appSwitcher
        default: return nil
        }
    }
}

enum PaletteEditorMode: String, CaseIterable, Identifiable {
    case pages
    case params

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pages: return L10n.tr("paletteEditor.mode.pages")
        case .params: return L10n.tr("paletteEditor.mode.params")
        }
    }
}

enum VKEditorMode: String, CaseIterable, Identifiable {
    case matrix
    case params

    var id: String { rawValue }

    var title: String {
        switch self {
        case .matrix: return L10n.tr("vkEditor.mode.matrix")
        case .params: return L10n.tr("vkEditor.mode.params")
        }
    }
}

enum VKNewPageTemplate: String, CaseIterable, Identifiable {
    case withModifiers
    case blank
    case cloneCurrent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .withModifiers: return L10n.tr("vkEditor.page.templateWithMods")
        case .blank: return L10n.tr("vkEditor.page.templateBlank")
        case .cloneCurrent: return L10n.tr("vkEditor.page.templateCloneCurrent")
        }
    }
}

enum AutoSaveStatus: Equatable {
    case idle
    case pendingDebounce
    case saved(Date)
    case blockedByValidation(Int)
    case blockedByLoadError
    case awaitingBackupConsent
    case externalConflict
    case failed(String)

    var label: String {
        switch self {
        case .idle:
            return L10n.tr("autosave.idle")
        case .pendingDebounce:
            return L10n.tr("autosave.saving")
        case .saved:
            return L10n.tr("autosave.saved")
        case .blockedByValidation(let count):
            return L10n.tr("autosave.blockedValidation", count)
        case .blockedByLoadError:
            return L10n.tr("autosave.blockedDiskError")
        case .awaitingBackupConsent:
            return L10n.tr("autosave.awaitingBackup")
        case .externalConflict:
            return L10n.tr("autosave.externalConflict")
        case .failed(let msg):
            return L10n.tr("autosave.failed", msg)
        }
    }

    var isWarning: Bool {
        switch self {
        case .idle, .pendingDebounce, .saved:
            return false
        case .blockedByValidation, .blockedByLoadError, .awaitingBackupConsent, .externalConflict, .failed:
            return true
        }
    }
}

/// Central `@MainActor` state store for the Keymote GUI Settings window.
/// Implements instant debounced auto-save (280 ms) with in-memory Undo/Redo,
/// Last-Known-Good / hand-authored comment backup guards, external reload reconciliation,
/// and live RC003 physical-key capture while editing.
@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .layersAndKeys
    @Published var isLayersSectionExpanded: Bool = true
    @Published var isToolsSectionExpanded: Bool = true
    @Published var draft: KeymoteProfile
    @Published var selectedLayerID: LayerID
    @Published var selectedKeyID: KeyID = .ok
    @Published var diagnostics: [ProfileDiagnostic] = []
    @Published var autoSaveStatus: AutoSaveStatus = .idle
    @Published var livePressedRemoteKey: KeyID?
    @Published var isRemotePickEnabled: Bool = true
    @Published var isShortcutRecordingActive: Bool = false
    @Published var isWindowKey: Bool = false
    @Published var lastBackupURL: URL?
    @Published var pendingExternalProfile: KeymoteProfile?

    // Transient UI state (hosted on ObservableObject for CLT-only Swift 6 compatibility without SwiftUIMacros)
    @Published var showNewLayerSheet: Bool = false
    @Published var showLayerSettingsPopover: Bool = false
    @Published var newLayerName: String = ""
    @Published var newLayerIcon: String? = nil
    @Published var newLayerInCycle: Bool = true
    @Published var selectedIconCategory: KeymoteIconCategory = .workspace
    @Published var showToolIdentityPopover: Bool = false
    @Published var showPaletteItemIconPicker: Bool = false
    @Published var pendingDeleteLayerID: LayerID?
    @Published var pendingDeleteRefs: [String] = []
    @Published var manualBundleInputs: [Int: String] = [:]
    @Published var wizardToggleChord: KeyChord = DefaultKeymap.defaultVoiceToggleChord
    @Published var wizardToggleTapCount: Int = DefaultKeymap.defaultVoiceToggleTapCount
    @Published var wizardPTTChord: KeyChord = DefaultKeymap.defaultVoicePushToTalkChord
    @Published var wizardDoubleTapCyclesMic: Bool = true
    @Published var wizardAppliedFlash: Bool = false
    @Published var showResetConfirm: Bool = false
    @Published var copiedPatchToast: Bool = false

    // Tools tab transient UI state
    @Published var selectedToolsSubtab: ToolsSubtab = .gridPointer
    @Published var selectedGridLevelIndex: Int = 0
    @Published var gridPreviewEngine: GridPointerEngine = GridPointerEngine(
        config: .rc003Default(),
        initialRegion: GridRegion(x: 0, y: 0, width: 1000, height: 625)
    )
    @Published var gridPreviewLeafReached: Bool = false
    @Published var vkEditorMode: VKEditorMode = .matrix
    @Published var selectedVKPageID: String = "input"
    @Published var selectedVKRow: Int = 2
    @Published var selectedVKCol: Int = 4
    @Published var vkPreviewShift: Bool = false
    @Published var vkPreviewChinese: Bool = false
    @Published var vkCopiedCell: VirtualKeyboardCell?
    @Published var showVKPageSettingsPopover: Bool = false
    @Published var showVKNewPageSheet: Bool = false
    @Published var newVKPageName: String = ""
    @Published var newVKPageRows: Int = 5
    @Published var newVKPageCols: Int = 10
    @Published var newVKPageTemplate: VKNewPageTemplate = .withModifiers
    @Published var pendingDeleteVKPageID: String?

    // Tool Palette editor transient UI state
    @Published var paletteEditorMode: PaletteEditorMode = .pages
    @Published var selectedPalettePageID: String = "system"
    @Published var selectedPaletteItemIndex: Int = 0
    @Published var showPalettePageSettingsPopover: Bool = false
    @Published var showPaletteNewPageSheet: Bool = false
    @Published var newPalettePageName: String = ""
    @Published var newPalettePageColumns: Int = 3
    @Published var pendingDeletePalettePageID: String?

    let appViewModel: AppViewModel

    private var lastSyncedProfile: KeymoteProfile
    private var undoStack: [KeymoteProfile] = []
    private var redoStack: [KeymoteProfile] = []
    private var lastCoalesceKey: String?
    private var lastCoalesceAt: Date = .distantPast
    private var debounceTask: Task<Void, Never>?
    private var cancellable: AnyCancellable?
    private var langCancellable: AnyCancellable?

    private var userConfirmedHandAuthoredOverwrite = false
    private var userConfirmedLoadErrorOverwrite = false
    private var needsOneTimeBackup = false

    private static let maxUndoDepth = 50
    private static let debounceNanoseconds: UInt64 = 280_000_000

    init(appViewModel: AppViewModel) {
        self.appViewModel = appViewModel
        let initial = appViewModel.runtime.currentProfile
        self.draft = initial
        self.lastSyncedProfile = initial
        self.selectedLayerID = initial.keymap.allOrderedLayerIDs.first ?? initial.keymap.baseLayerID
        self.selectedVKPageID = initial.virtualKeyboard.pages.first?.id ?? "input"
        self.selectedVKRow = initial.virtualKeyboard.initialRow
        self.selectedVKCol = initial.virtualKeyboard.initialCol
        self.selectedPalettePageID = initial.toolPalette.pages.first?.id ?? "system"
        self.selectedPaletteItemIndex = 0
        self.gridPreviewEngine = GridPointerEngine(
            config: initial.gridPointer,
            initialRegion: Self.gridPreviewBaseRegion
        )
        refreshDiagnostics()

        cancellable = appViewModel.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snap in
                self?.handleRuntimeSnapshotUpdate(snap)
            }

        langCancellable = appViewModel.$resolvedLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshLocalization()
            }
    }

    func refreshLocalization() {
        refreshDiagnostics()
        objectWillChange.send()
    }

    func focusIconCategory(for symbol: String, fallback: KeymoteIconCategory = .workspace) {
        selectedIconCategory = KeymoteIconCatalog.category(containing: symbol) ?? fallback
    }

    var snapshot: RuntimeStateSnapshot {
        appViewModel.snapshot
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var validationErrors: [ProfileDiagnostic] {
        diagnostics.filter { $0.severity == .error }
    }

    var validationWarnings: [ProfileDiagnostic] {
        diagnostics.filter { $0.severity == .warning }
    }

    var isDirty: Bool {
        draft != lastSyncedProfile
    }

    var currentLayer: Layer? {
        draft.keymap.layers[selectedLayerID]
    }

    var currentVKPageIndex: Int? {
        draft.virtualKeyboard.pages.firstIndex { $0.id == selectedVKPageID }
    }

    var currentVKPage: VirtualKeyboardPageSpec? {
        guard let idx = currentVKPageIndex else { return draft.virtualKeyboard.pages.first }
        return draft.virtualKeyboard.pages[idx]
    }

    var currentPalettePageIndex: Int? {
        draft.toolPalette.pages.firstIndex { $0.id == selectedPalettePageID }
    }

    var currentPalettePage: ToolPalettePageSpec? {
        guard let idx = currentPalettePageIndex else { return draft.toolPalette.pages.first }
        return draft.toolPalette.pages[idx]
    }

    var patchJSONPreview: String {
        let useFull = snapshot.config.sourceMetadata.usesExtendsNone
        return (try? ProfilePatchEncoder.exportPatchJSON(profile: draft, preserveFullExport: useFull))
            ?? L10n.tr("settings.previewError")
    }

    // MARK: - Window & Hardware Capture Lifecycle

    func setWindowKey(_ isKey: Bool) {
        isWindowKey = isKey
        if !isKey {
            livePressedRemoteKey = nil
        }
        syncKeyCaptureHandler()
    }

    func setRemotePickEnabled(_ enabled: Bool) {
        isRemotePickEnabled = enabled
        if !enabled {
            livePressedRemoteKey = nil
        }
        syncKeyCaptureHandler()
    }

    func setShortcutRecordingActive(_ active: Bool) {
        isShortcutRecordingActive = active
        syncKeyCaptureHandler()
    }

    func syncKeyCaptureHandler() {
        let shouldCapture = isWindowKey && (isShortcutRecordingActive || (selectedTab == .layersAndKeys && isRemotePickEnabled))
        guard shouldCapture else {
            appViewModel.runtime.setKeyCaptureHandler(nil)
            return
        }
        appViewModel.runtime.setKeyCaptureHandler { [weak self] edge in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if edge.kind == .down {
                    self.livePressedRemoteKey = edge.key
                    if !self.isShortcutRecordingActive && self.selectedTab == .layersAndKeys {
                        self.selectedKeyID = edge.key
                    }
                } else if self.livePressedRemoteKey == edge.key {
                    self.livePressedRemoteKey = nil
                }
            }
            return true
        }
    }

    func prepareForWindowOpen() {
        let latest = appViewModel.runtime.currentProfile
        if !isDirty {
            draft = latest
            lastSyncedProfile = latest
            ensureValidSelectedLayer()
            refreshDiagnostics()
            updateBlockedStatusIfNeeded()
        }
        setWindowKey(true)
    }

    func navigate(to target: OverviewTarget) {
        switch target {
        case .layer(let layerID):
            selectedTab = .layersAndKeys
            isLayersSectionExpanded = true
            if draft.keymap.layers[layerID] != nil {
                selectedLayerID = layerID
            } else {
                ensureValidSelectedLayer()
            }
        case .tool(let toolID):
            selectedTab = .tools
            isToolsSectionExpanded = true
            if let subtab = ToolsSubtab(toolID: toolID) {
                selectedToolsSubtab = subtab
            }
        }
        syncKeyCaptureHandler()
    }

    func handleWindowWillClose() {
        setWindowKey(false)
        appViewModel.runtime.setKeyCaptureHandler(nil)
        flushPendingSaveImmediately()
    }

    // MARK: - Profile Mutation, Undo / Redo & Debounced Auto-Save

    func mutate(coalesceKey: String? = nil, _ transform: (inout KeymoteProfile) -> Void) {
        var next = draft
        transform(&next)
        guard next != draft else { return }

        let now = Date()
        let shouldCoalesce = (coalesceKey != nil && coalesceKey == lastCoalesceKey && now.timeIntervalSince(lastCoalesceAt) < 0.85)
        if !shouldCoalesce {
            undoStack.append(draft)
            if undoStack.count > Self.maxUndoDepth {
                undoStack.removeFirst(undoStack.count - Self.maxUndoDepth)
            }
            redoStack.removeAll()
        }
        lastCoalesceKey = coalesceKey
        lastCoalesceAt = now

        draft = next
        ensureValidSelectedLayer()
        refreshDiagnostics()
        scheduleAutoSave()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(draft)
        lastCoalesceKey = nil
        draft = previous
        ensureValidSelectedLayer()
        refreshDiagnostics()
        scheduleAutoSave()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(draft)
        lastCoalesceKey = nil
        draft = next
        ensureValidSelectedLayer()
        refreshDiagnostics()
        scheduleAutoSave()
    }

    /// Confirms first-time overwrite of a hand-commented / templated file (creates `.bak`) and saves immediately.
    func confirmBackupAndEnableAutoSave() {
        userConfirmedHandAuthoredOverwrite = true
        needsOneTimeBackup = true
        commitSaveNow()
    }

    /// Confirms overwriting a broken disk file (`hasLoadErrors == true`) with current valid draft (creates `.bak`).
    func confirmOverwriteBrokenFileWithBackup() {
        userConfirmedLoadErrorOverwrite = true
        userConfirmedHandAuthoredOverwrite = true
        needsOneTimeBackup = true
        commitSaveNow()
    }

    /// Discards local unsaved/conflicting draft and reloads the active profile from disk.
    func adoptExternalProfile() {
        debounceTask?.cancel()
        let latest = pendingExternalProfile ?? appViewModel.runtime.currentProfile
        pendingExternalProfile = nil
        undoStack.append(draft)
        redoStack.removeAll()
        draft = latest
        lastSyncedProfile = latest
        ensureValidSelectedLayer()
        refreshDiagnostics()
        autoSaveStatus = .idle
    }

    /// Keeps current GUI draft when external file changed and writes it back to disk immediately.
    func overwriteExternalWithDraft() {
        pendingExternalProfile = nil
        commitSaveNow()
    }

    func resetToBuiltinDefault() {
        mutate { profile in
            profile = KeymoteProfile.builtinDefault()
        }
    }

    func flushPendingSaveImmediately() {
        guard debounceTask != nil else { return }
        debounceTask?.cancel()
        debounceTask = nil
        commitSaveNow()
    }

    // MARK: - Internal Save Pipeline

    private func scheduleAutoSave() {
        debounceTask?.cancel()

        if !validationErrors.isEmpty {
            autoSaveStatus = .blockedByValidation(validationErrors.count)
            return
        }
        if snapshot.config.hasLoadErrors && !userConfirmedLoadErrorOverwrite {
            autoSaveStatus = .blockedByLoadError
            return
        }
        if snapshot.config.sourceMetadata.requiresOverwriteNotice && !userConfirmedHandAuthoredOverwrite {
            autoSaveStatus = .awaitingBackupConsent
            return
        }

        autoSaveStatus = .pendingDebounce
        debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.debounceTask = nil
            self?.commitSaveNow()
        }
    }

    private func commitSaveNow() {
        refreshDiagnostics()
        if !validationErrors.isEmpty {
            autoSaveStatus = .blockedByValidation(validationErrors.count)
            return
        }
        if snapshot.config.hasLoadErrors && !userConfirmedLoadErrorOverwrite {
            autoSaveStatus = .blockedByLoadError
            return
        }
        if snapshot.config.sourceMetadata.requiresOverwriteNotice && !userConfirmedHandAuthoredOverwrite {
            autoSaveStatus = .awaitingBackupConsent
            return
        }

        let previousPillPosition = lastSyncedProfile.hud.pillPosition
        let result = appViewModel.runtime.saveProfile(
            draft,
            announceHUD: false,
            createBackup: needsOneTimeBackup,
            forceOverwriteOnLoadError: userConfirmedLoadErrorOverwrite
        )

        if result.succeeded {
            if let bak = result.backupFileURL {
                lastBackupURL = bak
            }
            needsOneTimeBackup = false
            userConfirmedLoadErrorOverwrite = false
            lastSyncedProfile = draft
            pendingExternalProfile = nil
            autoSaveStatus = .saved(Date())

            if draft.hud.pillPosition != previousPillPosition {
                appViewModel.runtime.flashHUDNotice(L10n.tr("hud.pill.positionPreview", draft.hud.pillPosition.displayLabel))
            }
        } else {
            autoSaveStatus = .failed(result.errorMessage ?? L10n.tr("settings.saveFailedFallback"))
        }
    }

    private func handleRuntimeSnapshotUpdate(_ snap: RuntimeStateSnapshot) {
        refreshDiagnostics()

        let runtimeProfile = appViewModel.runtime.currentProfile
        if runtimeProfile != lastSyncedProfile {
            if !isDirty {
                draft = runtimeProfile
                lastSyncedProfile = runtimeProfile
                pendingExternalProfile = nil
                ensureValidSelectedLayer()
                refreshDiagnostics()
                autoSaveStatus = .idle
            } else {
                pendingExternalProfile = runtimeProfile
                autoSaveStatus = .externalConflict
            }
        } else {
            updateBlockedStatusIfNeeded()
        }
    }

    private func updateBlockedStatusIfNeeded() {
        if !validationErrors.isEmpty {
            autoSaveStatus = .blockedByValidation(validationErrors.count)
        } else if snapshot.config.hasLoadErrors && !userConfirmedLoadErrorOverwrite {
            autoSaveStatus = .blockedByLoadError
        } else if isDirty && snapshot.config.sourceMetadata.requiresOverwriteNotice && !userConfirmedHandAuthoredOverwrite {
            autoSaveStatus = .awaitingBackupConsent
        }
    }

    private func refreshDiagnostics() {
        diagnostics = ProfileValidator.validate(
            profile: draft,
            allowExternalCommands: snapshot.config.allowExternalCommands
        )
    }

    static let gridPreviewBaseRegion = GridRegion(x: 0, y: 0, width: 1000, height: 625)

    func resetGridPreview() {
        gridPreviewEngine = GridPointerEngine(
            config: draft.gridPointer,
            initialRegion: Self.gridPreviewBaseRegion
        )
        gridPreviewLeafReached = false
    }

    private func ensureValidSelectedLayer() {
        if draft.keymap.layers[selectedLayerID] == nil {
            selectedLayerID = draft.keymap.allOrderedLayerIDs.first ?? draft.keymap.baseLayerID
        }
        if draft.gridPointer.levels.isEmpty {
            selectedGridLevelIndex = 0
        } else {
            selectedGridLevelIndex = max(0, min(selectedGridLevelIndex, draft.gridPointer.levels.count - 1))
        }
        if !draft.virtualKeyboard.pages.contains(where: { $0.id == selectedVKPageID }) {
            selectedVKPageID = draft.virtualKeyboard.pages.first?.id ?? ""
        }
        if let page = currentVKPage {
            selectedVKRow = max(0, min(selectedVKRow, max(0, page.rows - 1)))
            selectedVKCol = max(0, min(selectedVKCol, max(0, page.cols - 1)))
        } else {
            selectedVKRow = 0
            selectedVKCol = 0
        }
        if !draft.toolPalette.pages.contains(where: { $0.id == selectedPalettePageID }) {
            selectedPalettePageID = draft.toolPalette.pages.first?.id ?? ""
        }
        if let palettePage = currentPalettePage, !palettePage.items.isEmpty {
            selectedPaletteItemIndex = max(0, min(selectedPaletteItemIndex, palettePage.items.count - 1))
        } else {
            selectedPaletteItemIndex = 0
        }
    }
}
