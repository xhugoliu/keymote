import AppKit
import Combine
import Foundation

enum ProbeStage: Int, CaseIterable, Identifiable {
    case singleKey = 0
    case pairMatrix = 1
    case tripletGhost = 2
    case summaryExport = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .singleKey: return "1. 单键体检"
        case .pairMatrix: return "2. 双键 2KRO"
        case .tripletGhost: return "3. 三键与鬼影"
        case .summaryExport: return "4. 矩阵与导出"
        }
    }
}

@MainActor
final class ProbeStore: ObservableObject {
    @Published var stage: ProbeStage = .singleKey
    @Published var permissionGranted: Bool = RC003HIDMonitor.checkInputMonitoringPermission()
    @Published var device: DeviceSnapshot?
    @Published var statusLine: String = "准备启动 HID 监听…"
    @Published var shieldEnabled: Bool = true
    @Published var shieldStatus: String = ""

    // Live hardware state
    @Published var pulseHighlight: Bool = false
    @Published var activeSlots: [UInt16] = [0, 0, 0]
    @Published var activeButtons: Set<RC003Button> = []
    @Published var latestReport: ParsedHIDReport?
    @Published var reportLog: [ParsedHIDReport] = []
    @Published var totalReports: Int = 0
    @Published var maxObservedRollover: Int = 0
    @Published var nonKeyboardReportIDCounts: [UInt32: Int] = [:]
    @Published var unknownUsagesObserved: Set<UInt16> = []
    @Published var ghostSuspectEvents: [String] = []

    // Stage 1: Single key test
    @Published var singleKeyStats: [RC003Button: SingleKeyStat] = Dictionary(
        uniqueKeysWithValues: RC003Button.allCases.map { ($0, SingleKeyStat()) }
    )

    // Stage 2: Pair 2KRO guided + freeform matrix
    @Published var guidedPairIndex: Int = 0
    @Published var pairResults: [ButtonPair: PairTestRecord] = {
        var initMap: [ButtonPair: PairTestRecord] = [:]
        for (pair, note) in ProbeCurriculum.reservedPairs {
            initMap[pair] = PairTestRecord(kind: .reserved, note: note, sampleHex: nil)
        }
        return initMap
    }()
    @Published var pendingAdvanceAfterRelease: Bool = false
    @Published var guidedFeedbackBanner: String?
    @Published var replacementHintForCurrentPair: String?

    // Stage 3: Triplet & ghosting test
    @Published var guidedTripletIndex: Int = 0
    @Published var tripletResults: [String: TripletTestRecord] = [:]
    @Published var tripletBestObservedCount: Int = 0
    @Published var pendingTripletAdvanceAfterRelease: Bool = false

    // Export status
    @Published var lastExportMessage: String?

    private let monitor = RC003HIDMonitor()
    private let shield = NativeKeyShield()
    private var previousButtons: Set<RC003Button> = []
    private var pressStartMs: [RC003Button: Int] = [:]
    private var permissionTimer: Timer?

    var singleKeyPassedCount: Int {
        singleKeyStats.values.filter(\.passed).count
    }

    var guidedPairsCompletedCount: Int {
        ProbeCurriculum.guidedPairs.filter { pairResults[$0.pair] != nil }.count
    }

    var currentGuidedPair: (pair: ButtonPair, group: String, hint: String)? {
        guard guidedPairIndex >= 0, guidedPairIndex < ProbeCurriculum.guidedPairs.count else { return nil }
        return ProbeCurriculum.guidedPairs[guidedPairIndex]
    }

    var currentGuidedTriplet: TripletTestStep? {
        guard guidedTripletIndex >= 0, guidedTripletIndex < ProbeCurriculum.guidedTriplets.count else { return nil }
        return ProbeCurriculum.guidedTriplets[guidedTripletIndex]
    }

    /// Buttons the UI should pulse-highlight on the remote schematic right now.
    var guidedTargetButtons: Set<RC003Button> {
        switch stage {
        case .singleKey:
            let remaining = RC003Button.allCases.filter { !(singleKeyStats[$0]?.passed ?? false) }
            return remaining.first.map { [$0] } ?? []
        case .pairMatrix:
            return currentGuidedPair?.pair.buttonSet ?? []
        case .tripletGhost:
            return currentGuidedTriplet?.buttonSet ?? []
        case .summaryExport:
            return []
        }
    }

    func start() {
        permissionGranted = RC003HIDMonitor.checkInputMonitoringPermission()
        if shieldEnabled {
            let res = shield.enable()
            shieldStatus = res.detail
        }

        monitor.onConnectionChanged = { [weak self] snap in
            Task { @MainActor in
                self?.device = snap
            }
        }
        monitor.onStatusMessage = { [weak self] msg in
            Task { @MainActor in
                self?.statusLine = msg
            }
        }
        monitor.onReport = { [weak self] report in
            Task { @MainActor in
                self?.ingest(report)
            }
        }
        monitor.start()

        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.pulseHighlight.toggle()
                let nowGranted = RC003HIDMonitor.checkInputMonitoringPermission()
                if nowGranted != self.permissionGranted {
                    self.permissionGranted = nowGranted
                    if nowGranted {
                        self.monitor.start()
                    }
                }
            }
        }
    }

    func shutdown() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        monitor.stop()
        shield.disable()
    }

    func toggleShield(_ enabled: Bool) {
        shieldEnabled = enabled
        if enabled {
            let res = shield.enable()
            shieldStatus = res.detail
        } else {
            let res = shield.disable()
            shieldStatus = res.detail
        }
    }

    func requestPermission() {
        RC003HIDMonitor.requestInputMonitoringPermission()
        permissionGranted = RC003HIDMonitor.checkInputMonitoringPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func restartMonitor() {
        permissionGranted = RC003HIDMonitor.checkInputMonitoringPermission()
        monitor.start()
    }

    func resetAllTests() {
        singleKeyStats = Dictionary(uniqueKeysWithValues: RC003Button.allCases.map { ($0, SingleKeyStat()) })
        guidedPairIndex = 0
        pairResults = Dictionary(uniqueKeysWithValues: ProbeCurriculum.reservedPairs.map {
            ($0.key, PairTestRecord(kind: .reserved, note: $0.value, sampleHex: nil))
        })
        guidedTripletIndex = 0
        tripletResults = [:]
        tripletBestObservedCount = 0
        pendingAdvanceAfterRelease = false
        pendingTripletAdvanceAfterRelease = false
        guidedFeedbackBanner = nil
        replacementHintForCurrentPair = nil
        maxObservedRollover = 0
        nonKeyboardReportIDCounts = [:]
        unknownUsagesObserved = []
        ghostSuspectEvents = []
        reportLog = []
        totalReports = 0
    }

    // MARK: - Guided navigation controls

    func markCurrentPairBlocked(kind: PairResultKind = .blocked, note: String = "人工确认无法同时触发") {
        guard let item = currentGuidedPair else { return }
        pairResults[item.pair] = PairTestRecord(
            kind: kind,
            note: note,
            sampleHex: latestReport?.hexString
        )
        guidedFeedbackBanner = "已标记 \(item.pair.displayName) 为 \(kind == .replaced ? "顶替(1KRO)" : "不可并发")"
        replacementHintForCurrentPair = nil
        advanceGuidedPairIndex()
    }

    func selectGuidedPair(index: Int) {
        guard index >= 0, index < ProbeCurriculum.guidedPairs.count else { return }
        guidedPairIndex = index
        pendingAdvanceAfterRelease = false
        replacementHintForCurrentPair = nil
    }

    func markCurrentTripletBlocked() {
        guard let step = currentGuidedTriplet else { return }
        tripletResults[step.id] = TripletTestRecord(
            id: step.id,
            buttons: step.buttons.map(\.rawValue),
            kind: .blocked,
            observedMaxButtons: tripletBestObservedCount,
            note: "最多观察到 \(tripletBestObservedCount) 键同时上报，第 3 键被吞或无法叠加",
            sampleHex: latestReport?.hexString
        )
        guidedFeedbackBanner = "已标记三键 \(step.displayName) 受限（最高 \(tripletBestObservedCount) 键）"
        tripletBestObservedCount = 0
        advanceGuidedTripletIndex()
    }

    func selectGuidedTriplet(index: Int) {
        guard index >= 0, index < ProbeCurriculum.guidedTriplets.count else { return }
        guidedTripletIndex = index
        tripletBestObservedCount = 0
        pendingTripletAdvanceAfterRelease = false
    }

    private func advanceGuidedPairIndex() {
        if let next = ProbeCurriculum.guidedPairs.indices.first(where: {
            $0 > guidedPairIndex && pairResults[ProbeCurriculum.guidedPairs[$0].pair] == nil
        }) {
            guidedPairIndex = next
        } else if let anyRemaining = ProbeCurriculum.guidedPairs.indices.first(where: {
            pairResults[ProbeCurriculum.guidedPairs[$0].pair] == nil
        }) {
            guidedPairIndex = anyRemaining
        } else {
            guidedFeedbackBanner = "🎉 精选双键测试全部完成！可继续自由补测或进入「3. 三键与鬼影」"
        }
    }

    private func advanceGuidedTripletIndex() {
        if let next = ProbeCurriculum.guidedTriplets.indices.first(where: {
            $0 > guidedTripletIndex && tripletResults[ProbeCurriculum.guidedTriplets[$0].id] == nil
        }) {
            guidedTripletIndex = next
        } else if let anyRemaining = ProbeCurriculum.guidedTriplets.indices.first(where: {
            tripletResults[ProbeCurriculum.guidedTriplets[$0].id] == nil
        }) {
            guidedTripletIndex = anyRemaining
        } else {
            guidedFeedbackBanner = "🎉 三键与鬼影测试全部完成！可前往「4. 矩阵与导出」保存报告"
        }
    }

    // MARK: - Core report ingestion

    private func ingest(_ report: ParsedHIDReport) {
        totalReports += 1
        latestReport = report
        reportLog.insert(report, at: 0)
        if reportLog.count > 80 {
            reportLog.removeLast(reportLog.count - 80)
        }

        if report.reportID != 1 {
            nonKeyboardReportIDCounts[report.reportID, default: 0] += 1
            return
        }

        for u in report.unknownUsages {
            unknownUsagesObserved.insert(u)
            ghostSuspectEvents.append(
                "t=\(report.uptimeMs)ms 出现未知 Usage \(String(format: "0x%04X", u)) raw=[\(report.hexString)]"
            )
        }

        activeSlots = report.slots.count >= 3 ? Array(report.slots.prefix(3)) : report.slots + Array(repeating: 0, count: max(0, 3 - report.slots.count))
        let nowButtons = report.buttonSet
        let pressed = nowButtons.subtracting(previousButtons)
        let released = previousButtons.subtracting(nowButtons)

        if nowButtons.count > maxObservedRollover {
            maxObservedRollover = nowButtons.count
        }

        // Single-key edge tracking (always active across all stages!)
        for btn in pressed {
            var st = singleKeyStats[btn] ?? SingleKeyStat()
            st.downCount += 1
            pressStartMs[btn] = report.uptimeMs
            singleKeyStats[btn] = st
        }
        for btn in released {
            var st = singleKeyStats[btn] ?? SingleKeyStat()
            st.upCount += 1
            if let start = pressStartMs.removeValue(forKey: btn) {
                st.lastPressMs = max(0, report.uptimeMs - start)
            }
            singleKeyStats[btn] = st
        }

        // Universal passive 2KRO recorder: ANY time >= 2 keys appear together in one report,
        // mark every observed unordered pair as passed in the 13x13 matrix!
        if nowButtons.count >= 2 {
            let list = Array(nowButtons)
            for i in 0..<list.count {
                for j in (i + 1)..<list.count {
                    let pair = ButtonPair(list[i], list[j])
                    if pairResults[pair]?.kind != .reserved {
                        pairResults[pair] = PairTestRecord(
                            kind: .passed,
                            note: "实测同帧并发（并发数 \(nowButtons.count)）",
                            sampleHex: report.hexString
                        )
                    }
                }
            }
        }

        // Detect suspicious instant multi-key jump or unexpected extra key during triplet test.
        if stage == .tripletGhost, let step = currentGuidedTriplet {
            let unexpected = nowButtons.subtracting(step.buttonSet)
            if !unexpected.isEmpty, nowButtons.count >= 2, !nowButtons.isDisjoint(with: step.buttonSet) {
                let names = unexpected.map(\.shortLabel).sorted().joined(separator: ",")
                let msg = "测三键[\(step.displayName)]时冒出未按按键[\(names)] raw=[\(report.hexString)]"
                if !ghostSuspectEvents.contains(msg) {
                    ghostSuspectEvents.append(msg)
                }
                tripletResults[step.id] = TripletTestRecord(
                    id: step.id,
                    buttons: step.buttons.map(\.rawValue),
                    kind: .ghostDetected,
                    observedMaxButtons: nowButtons.count,
                    note: "⚠️ 疑似鬼影：目标外冒出 [\(names)]",
                    sampleHex: report.hexString
                )
                guidedFeedbackBanner = "⚠️ 捕获疑似鬼键：\(names)！"
            }
        }

        // Stage-specific guidance automation
        switch stage {
        case .singleKey:
            if singleKeyPassedCount == RC003Button.allCases.count {
                guidedFeedbackBanner = "✅ 13 颗单键全部通过 Down/Up 体检！可切换至「2. 双键 2KRO」"
            }

        case .pairMatrix:
            if let item = currentGuidedPair {
                let target = item.pair.buttonSet
                if target.isSubset(of: nowButtons) {
                    guidedFeedbackBanner = "✅ \(item.pair.displayName) 并发通过！松手自动进入下一组"
                    replacementHintForCurrentPair = nil
                    pendingAdvanceAfterRelease = true
                } else if previousButtons.count == 1,
                          nowButtons.count == 1,
                          let prev = previousButtons.first,
                          let cur = nowButtons.first,
                          prev != cur,
                          target == [prev, cur],
                          report.deltaMs < 600 {
                    // Direct A -> B jump without seeing empty 000000 report in between suggests
                    // firmware slot replacement (1KRO) instead of additive 2KRO!
                    replacementHintForCurrentPair = "观察到 \(prev.shortLabel) 直接被 \(cur.shortLabel) 顶替（未出现并发帧），疑似此组合不支持同时按下"
                }

                if pendingAdvanceAfterRelease && nowButtons.isEmpty {
                    pendingAdvanceAfterRelease = false
                    advanceGuidedPairIndex()
                }
            }

        case .tripletGhost:
            if let step = currentGuidedTriplet {
                let overlapCount = nowButtons.intersection(step.buttonSet).count
                if overlapCount > tripletBestObservedCount {
                    tripletBestObservedCount = overlapCount
                }
                if step.buttonSet.isSubset(of: nowButtons) {
                    if tripletResults[step.id]?.kind != .ghostDetected {
                        tripletResults[step.id] = TripletTestRecord(
                            id: step.id,
                            buttons: step.buttons.map(\.rawValue),
                            kind: .passed,
                            observedMaxButtons: nowButtons.count,
                            note: "3 键全部同帧上报，无鬼影",
                            sampleHex: report.hexString
                        )
                        guidedFeedbackBanner = "✅ 三键 \(step.displayName) 并发通过！松手自动进入下一组"
                    }
                    pendingTripletAdvanceAfterRelease = true
                }
                if pendingTripletAdvanceAfterRelease && nowButtons.isEmpty {
                    pendingTripletAdvanceAfterRelease = false
                    tripletBestObservedCount = 0
                    advanceGuidedTripletIndex()
                }
            }

        case .summaryExport:
            break
        }

        previousButtons = nowButtons
        activeButtons = nowButtons
    }

    // MARK: - Sanitized report generation & export

    func buildMarkdownReport() -> String {
        let iso = ISO8601DateFormatter().string(from: Date())
        let model = device?.modelNumber ?? "RC003"
        let fw = device?.firmwareRevision ?? "unknown"
        let hw = device?.hardwareRevision ?? "unknown"
        let intervalStr = device?.reportIntervalMicros.map { "\($0) µs" } ?? "unknown"

        var md: [String] = []
        md.append("# RC003 13 键并发与鬼影矩阵实测报告（已脱敏）")
        md.append("")
        md.append("- 测试时间：`\(iso)`")
        md.append("- 设备型号：`\(model)`（HW `\(hw)` / FW `\(fw)` / ReportInterval `\(intervalStr)`）")
        md.append("- 累计捕获 HID 报文：`\(totalReports)` 条")
        md.append("- **实测最高并发键数（Max Rollover）**：**`\(maxObservedRollover)` 键**")
        md.append("- 非键盘 Report ID（如 `6/7/8`）命中：\(nonKeyboardReportIDCounts.isEmpty ? "无（0 次）" : nonKeyboardReportIDCounts.sorted(by: { $0.key < $1.key }).map { "ID \($0.key): \($0.value)次" }.joined(separator: ", "))")
        md.append("- 未知 Usage：\(unknownUsagesObserved.isEmpty ? "无" : unknownUsagesObserved.sorted().map { String(format: "0x%04X", $0) }.joined(separator: ", "))")
        md.append("- 疑似鬼影事件：\(ghostSuspectEvents.isEmpty ? "无" : "\(ghostSuspectEvents.count) 条")")
        md.append("")

        md.append("## 1. 13 键单键边沿体检（\(singleKeyPassedCount)/13）")
        md.append("")
        md.append("| 按键 | Usage | Down | Up | 状态 |")
        md.append("| --- | --- | --- | --- | --- |")
        for btn in RC003Button.allCases {
            let st = singleKeyStats[btn] ?? SingleKeyStat()
            md.append("| \(btn.shortLabel) (`\(btn.rawValue)`) | `\(btn.hexUsage)` | \(st.downCount) | \(st.upCount) | \(st.passed ? "✅" : "⬜") |")
        }
        md.append("")

        let passedPairs = pairResults.filter { $0.value.kind == .passed }.count
        let blockedPairs = pairResults.filter { $0.value.kind == .blocked || $0.value.kind == .replaced }.count
        md.append("## 2. 双键 2KRO 实测结果（通过 \(passedPairs) 对，受限 \(blockedPairs) 对）")
        md.append("")
        md.append("| 组合 | 分组 | 结果 | 样本报文 | 备注 |")
        md.append("| --- | --- | --- | --- | --- |")
        for item in ProbeCurriculum.guidedPairs {
            let rec = pairResults[item.pair]
            let badge: String
            switch rec?.kind {
            case .passed: badge = "✅ 2KRO"
            case .blocked: badge = "❌ 不可并发"
            case .replaced: badge = "⚠️ 顶替(1KRO)"
            case .reserved: badge = "🔒 保留"
            case nil: badge = "⬜ 未测"
            }
            md.append("| \(item.pair.displayName) | \(item.group) | \(badge) | `\(rec?.sampleHex ?? "-")` | \(rec?.note ?? item.hint) |")
        }

        // Also include any freeform extra pairs tested outside the curated list.
        let curatedSet = Set(ProbeCurriculum.guidedPairs.map(\.pair))
        let extras = pairResults
            .filter { !curatedSet.contains($0.key) && $0.value.kind != .reserved }
            .sorted { $0.key.id < $1.key.id }
        if !extras.isEmpty {
            md.append("")
            md.append("### 额外自由探索双键（\(extras.count) 对）")
            md.append("")
            md.append("| 组合 | 结果 | 样本报文 |")
            md.append("| --- | --- | --- |")
            for (pair, rec) in extras {
                md.append("| \(pair.displayName) | \(rec.kind.rawValue) | `\(rec.sampleHex ?? "-")` |")
            }
        }
        md.append("")

        md.append("## 3. 三键并发与鬼影测试")
        md.append("")
        md.append("| 组合 | 结果 | 最高同帧数 | 样本报文 | 说明 |")
        md.append("| --- | --- | --- | --- | --- |")
        for step in ProbeCurriculum.guidedTriplets {
            let rec = tripletResults[step.id]
            let badge: String
            switch rec?.kind {
            case .passed: badge = "✅ 3KRO 无鬼影"
            case .blocked: badge = "❌ 受限/吞键"
            case .ghostDetected: badge = "⚠️ 疑似鬼影"
            case nil: badge = "⬜ 未测"
            }
            md.append("| \(step.displayName) | \(badge) | \(rec.map { "\($0.observedMaxButtons)" } ?? "-") | `\(rec?.sampleHex ?? "-")` | \(rec?.note ?? step.reason) |")
        }

        if !ghostSuspectEvents.isEmpty {
            md.append("")
            md.append("## 4. 异常 / 疑似鬼影原始记录")
            md.append("")
            for line in ghostSuspectEvents {
                md.append("- \(line)")
            }
        }
        md.append("")
        return md.joined(separator: "\n")
    }

    func buildJSONData() throws -> Data {
        let payload = SanitizedExportPayload(
            generatedAtISO8601: ISO8601DateFormatter().string(from: Date()),
            model: device?.modelNumber ?? "RC003",
            firmwareRevision: device?.firmwareRevision ?? "unknown",
            hardwareRevision: device?.hardwareRevision ?? "unknown",
            reportIntervalMicros: device?.reportIntervalMicros,
            maxObservedRollover: maxObservedRollover,
            totalReportsObserved: totalReports,
            nonKeyboardReportIDCounts: Dictionary(uniqueKeysWithValues: nonKeyboardReportIDCounts.map { ("\($0.key)", $0.value) }),
            unknownUsagesObserved: unknownUsagesObserved.sorted().map { String(format: "0x%04X", $0) },
            ghostSuspectEvents: ghostSuspectEvents,
            singleKeyStats: Dictionary(uniqueKeysWithValues: singleKeyStats.map { ($0.key.rawValue, $0.value) }),
            pairResults: Dictionary(uniqueKeysWithValues: pairResults.map { ($0.key.id, $0.value) }),
            tripletResults: ProbeCurriculum.guidedTriplets.compactMap { tripletResults[$0.id] }
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(payload)
    }

    func exportToRepoExperiments() {
        let defaultDir = Bundle.main.object(forInfoDictionaryKey: "ProbeExportDirectory") as? String
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path
        let dirURL = URL(fileURLWithPath: defaultDir, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            let datePrefix = df.string(from: Date())
            let mdURL = dirURL.appendingPathComponent("\(datePrefix)-hid-matrix-report.md")
            let jsonURL = dirURL.appendingPathComponent("\(datePrefix)-hid-matrix-report.json")
            try buildMarkdownReport().write(to: mdURL, atomically: true, encoding: .utf8)
            try buildJSONData().write(to: jsonURL, options: .atomic)
            lastExportMessage = "✅ 已导出脱敏报告：\n\(mdURL.path)\n\(jsonURL.path)"
        } catch {
            lastExportMessage = "❌ 导出失败：\(error.localizedDescription)"
        }
    }
}
