import SwiftUI

struct ContentView: View {
    @ObservedObject var store: ProbeStore

    var body: some View {
        VStack(spacing: 0) {
            topStatusBar
            Divider()
            HStack(spacing: 0) {
                leftRemoteColumn
                    .frame(width: 256)
                    .background(Color(nsColor: .underPageBackgroundColor))
                Divider()
                rightWorkflowColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            rawReportFooter
        }
        .frame(minWidth: 960, minHeight: 680)
    }

    // MARK: - Top status bar

    private var topStatusBar: some View {
        HStack(spacing: 12) {
            // Connection badge
            HStack(spacing: 6) {
                Circle()
                    .fill(store.device != nil ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                if let dev = store.device {
                    Text("\(dev.modelNumber) · FW \(dev.firmwareRevision)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                } else {
                    Text("等待 RC003")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.secondary.opacity(0.12)))

            // Input Monitoring permission badge
            if store.permissionGranted {
                Label("输入监控已授权", systemImage: "checkmark.shield.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button {
                    store.requestPermission()
                } label: {
                    Label("需要「输入监控」权限（点此授权）", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }

            Toggle(isOn: Binding(
                get: { store.shieldEnabled },
                set: { store.toggleShield($0) }
            )) {
                Text("防误触屏蔽原生键")
                    .font(.system(size: 11, weight: .medium))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .help("开启后仅对 RC003 临时屏蔽 Power/音量/回车/TV/F5 的系统动作，退出自动恢复")

            Spacer()

            // Max rollover & vendor report indicators
            HStack(spacing: 10) {
                statPill(title: "实测最高并发", value: "\(store.maxObservedRollover)KRO", tint: store.maxObservedRollover >= 2 ? .green : .secondary)
                let extraCount = store.nonKeyboardReportIDCounts.values.reduce(0, +)
                statPill(title: "Report 6/7/8", value: "\(extraCount)", tint: extraCount > 0 ? .purple : .secondary)
                Button("重连") { store.restartMonitor() }
                    .controlSize(.small)
                Button("重置") { store.resetAllTests() }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func statPill(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.10)))
    }

    // MARK: - Left column: live RC003 schematic

    private var leftRemoteColumn: some View {
        VStack(spacing: 10) {
            RemoteSchematicView(store: store)
            Text(store.statusLine)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.horizontal, 12)
            if !store.shieldStatus.isEmpty {
                Text(store.shieldStatus)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 14)
    }

    // MARK: - Right column: 4-stage interactive workflow

    private var rightWorkflowColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("测试阶段", selection: $store.stage) {
                ForEach(ProbeStage.allCases) { st in
                    Text(st.title).tag(st)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let banner = store.guidedFeedbackBanner {
                HStack {
                    Text(banner)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("清除") { store.guidedFeedbackBanner = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.14)))
            }

            switch store.stage {
            case .singleKey:
                singleKeyStageView
            case .pairMatrix:
                pairStageView
            case .tripletGhost:
                tripletStageView
            case .summaryExport:
                summaryStageView
            }
        }
        .padding(14)
    }

    // MARK: - Stage 1: Single key test

    private var singleKeyStageView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("阶段 1：13 键单键体检（\(store.singleKeyPassedCount) / 13）")
                        .font(.headline)
                    Text("按任意顺序逐个按下并松开全部 13 颗按键（左侧脉冲高亮的是下一颗未测键），确认每颗键都能稳定收到 Down + Up 边沿。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.singleKeyPassedCount == RC003Button.allCases.count {
                    Button("进入双键 2KRO 测试 →") {
                        store.stage = .pairMatrix
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            ProgressView(value: Double(store.singleKeyPassedCount), total: Double(RC003Button.allCases.count))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
                ForEach(RC003Button.allCases) { btn in
                    let st = store.singleKeyStats[btn] ?? SingleKeyStat()
                    let pressed = store.activeButtons.contains(btn)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(btn.shortLabel)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(btn.hexUsage)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Text("↓\(st.downCount) ↑\(st.upCount)" + (st.lastPressMs.map { " · \($0)ms" } ?? ""))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: st.passed ? "checkmark.circle.fill" : (pressed ? "record.circle" : "circle"))
                            .foregroundStyle(st.passed ? Color.green : (pressed ? Color.accentColor : Color.secondary.opacity(0.5)))
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(pressed ? Color.green.opacity(0.18) : (st.passed ? Color.green.opacity(0.08) : Color.secondary.opacity(0.07)))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(pressed ? Color.green : Color.clear, lineWidth: 1.5)
                    )
                }
            }
            Spacer()
        }
    }

    // MARK: - Stage 2: Guided 2KRO + live 13x13 matrix

    private var pairStageView: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left: Guided prompt card + list
            VStack(alignment: .leading, spacing: 10) {
                if let item = store.currentGuidedPair {
                    let holdingFirst = store.activeButtons.contains(item.pair.first)
                    let holdingSecond = store.activeButtons.contains(item.pair.second)
                    let holdingBoth = holdingFirst && holdingSecond

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("引导第 \(store.guidedPairIndex + 1) / \(ProbeCurriculum.guidedPairs.count) 组 · \(item.group)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("已完成 \(store.guidedPairsCompletedCount)/\(ProbeCurriculum.guidedPairs.count)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Text("同时按住：\(item.pair.first.shortLabel) + \(item.pair.second.shortLabel)")
                            .font(.system(size: 18, weight: .bold))

                        Text(item.hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            stepBadge("1. 按住 \(item.pair.first.shortLabel)", active: holdingFirst)
                            Image(systemName: "plus")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            stepBadge("2. 叠加按 \(item.pair.second.shortLabel)", active: holdingSecond)
                            if holdingBoth {
                                Label("并发命中！松手切下一组", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.green)
                            }
                        }

                        if let hint = store.replacementHintForCurrentPair {
                            Text("⚠️ \(hint)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                        }

                        HStack(spacing: 8) {
                            Button("无法同时触发（标为冲突）") {
                                store.markCurrentPairBlocked(kind: .blocked, note: "按住 A 叠加按 B 未出现并发帧")
                            }
                            .controlSize(.small)
                            Button("后者顶替前者（1KRO）") {
                                store.markCurrentPairBlocked(kind: .replaced, note: "叠加按第二键时第一键消失")
                            }
                            .controlSize(.small)
                            Spacer()
                            Button("上一组") {
                                store.selectGuidedPair(index: max(0, store.guidedPairIndex - 1))
                            }
                            .controlSize(.small)
                            .disabled(store.guidedPairIndex == 0)
                            Button("下一组") {
                                store.selectGuidedPair(index: min(ProbeCurriculum.guidedPairs.count - 1, store.guidedPairIndex + 1))
                            }
                            .controlSize(.small)
                            .disabled(store.guidedPairIndex >= ProbeCurriculum.guidedPairs.count - 1)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
                }

                // Warning about Home+Menu
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.yellow)
                    Text("已自动跳过「主页 + 菜单」（原厂长按会触发蓝牙重配对）。其余任意双键你也可以随时自由同按，右侧矩阵会自动记录。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                // Scrollable curated list
                List {
                    ForEach(Array(ProbeCurriculum.guidedPairs.enumerated()), id: \.offset) { idx, item in
                        let rec = store.pairResults[item.pair]
                        HStack {
                            Text(pairEmoji(rec?.kind))
                            Text(item.pair.displayName)
                                .font(.system(size: 12, weight: idx == store.guidedPairIndex ? .bold : .regular))
                            Spacer()
                            Text(item.group)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectGuidedPair(index: idx)
                        }
                        .listRowBackground(idx == store.guidedPairIndex ? Color.accentColor.opacity(0.18) : Color.clear)
                    }
                }
                .listStyle(.bordered)
            }
            .frame(minWidth: 320, maxWidth: 380)

            // Right: Live 13x13 symmetric heatmap
            VStack(alignment: .leading, spacing: 6) {
                Text("13×13 实时并发矩阵（任意两键同按即自动点绿）")
                    .font(.system(size: 12, weight: .semibold))
                MatrixHeatmapView(store: store)
                HStack(spacing: 12) {
                    legendDot(.green, "2KRO 通过")
                    legendDot(.red, "不可并发/冲突")
                    legendDot(.orange, "顶替(1KRO)")
                    legendDot(.yellow, "固件保留")
                    legendDot(.secondary.opacity(0.25), "未测")
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func stepBadge(_ text: String, active: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.green.opacity(0.25) : Color.secondary.opacity(0.12)))
            .foregroundStyle(active ? Color.green : Color.primary)
    }

    private func pairEmoji(_ kind: PairResultKind?) -> String {
        switch kind {
        case .passed: return "✅"
        case .blocked: return "❌"
        case .replaced: return "⚠️"
        case .reserved: return "🔒"
        case nil: return "⬜"
        }
    }

    // MARK: - Stage 3: Triplet & Ghosting

    private var tripletStageView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("阶段 3：三键并发（3KRO）与 L 形矩阵鬼影探测")
                .font(.headline)
            Text("重点测试下排 3×2 区的 L 形三顶点：如果 PCB 没焊二极管，按下三个角时可能吞掉第 3 键，或者凭空冒出第 4 个「鬼键」（程序会自动抓取并报警）。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let step = store.currentGuidedTriplet {
                VStack(alignment: .leading, spacing: 8) {
                    Text("当前目标（\(store.guidedTripletIndex + 1) / \(ProbeCurriculum.guidedTriplets.count)）：\(step.displayName)")
                        .font(.system(size: 17, weight: .bold))
                    Text(step.reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(step.buttons) { btn in
                            stepBadge(btn.shortLabel, active: store.activeButtons.contains(btn))
                        }
                        Spacer()
                        Text("本组最高命中：\(store.tripletBestObservedCount) / 3")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    }

                    HStack(spacing: 8) {
                        Button("第 3 键按不出来（标为受限/吞键）") {
                            store.markCurrentTripletBlocked()
                        }
                        .controlSize(.small)
                        Spacer()
                        Button("下一组") {
                            store.selectGuidedTriplet(index: min(ProbeCurriculum.guidedTriplets.count - 1, store.guidedTripletIndex + 1))
                        }
                        .controlSize(.small)
                        .disabled(store.guidedTripletIndex >= ProbeCurriculum.guidedTriplets.count - 1)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
            }

            List {
                ForEach(Array(ProbeCurriculum.guidedTriplets.enumerated()), id: \.element.id) { idx, step in
                    let rec = store.tripletResults[step.id]
                    HStack {
                        Text(tripletEmoji(rec?.kind))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.displayName)
                                .font(.system(size: 12.5, weight: idx == store.guidedTripletIndex ? .bold : .medium))
                            Text(rec?.note ?? step.reason)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let rec {
                            Text("max=\(rec.observedMaxButtons)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture { store.selectGuidedTriplet(index: idx) }
                    .listRowBackground(idx == store.guidedTripletIndex ? Color.accentColor.opacity(0.18) : Color.clear)
                }
            }
            .listStyle(.bordered)

            if !store.ghostSuspectEvents.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("⚠️ 捕获到的异常 / 疑似鬼影事件（\(store.ghostSuspectEvents.count)）")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.orange)
                    ForEach(store.ghostSuspectEvents.suffix(4), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10.5, design: .monospaced))
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }
        }
    }

    private func tripletEmoji(_ kind: TripletResultKind?) -> String {
        switch kind {
        case .passed: return "✅"
        case .blocked: return "❌"
        case .ghostDetected: return "⚠️"
        case nil: return "⬜"
        }
    }

    // MARK: - Stage 4: Summary & export

    private var summaryStageView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("阶段 4：测试结论汇总与脱敏导出")
                        .font(.headline)
                    Text("导出文件不含 MAC 地址和设备唯一标识，可直接提交到 keymote 仓库的 docs/experiments/ 目录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("导出脱敏报告到 docs/experiments/") {
                    store.exportToRepoExperiments()
                }
                .buttonStyle(.borderedProminent)
            }

            if let msg = store.lastExportMessage {
                Text(msg)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.12)))
            }

            ScrollView {
                Text(store.buildMarkdownReport())
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    // MARK: - Bottom raw HID report inspector

    private var rawReportFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("原始 HID 报文实时监控（共 \(store.totalReports) 条）")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                if let latest = store.latestReport {
                    Text("最新: ID=\(latest.reportID) via=\(latest.sourcePath) Δ\(latest.deltaMs)ms [\(latest.hexString)]")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(store.reportLog.prefix(8)) { r in
                        HStack(spacing: 8) {
                            Text("#\(r.id)")
                                .frame(width: 44, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            Text("+\(r.deltaMs)ms")
                                .frame(width: 56, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            Text("ID:\(r.reportID)")
                                .frame(width: 34, alignment: .leading)
                                .foregroundStyle(r.reportID == 1 ? Color.primary : Color.purple)
                            Text(r.sourcePath)
                                .frame(width: 54, alignment: .leading)
                                .foregroundStyle(.secondary)
                            Text(r.hexString)
                                .frame(width: 190, alignment: .leading)
                            Text(r.buttons.isEmpty ? "(释放)" : r.buttons.map(\.shortLabel).joined(separator: " + "))
                                .foregroundStyle(r.buttons.isEmpty ? Color.secondary : Color.green)
                            Spacer()
                        }
                        .font(.system(size: 10.5, design: .monospaced))
                    }
                }
            }
            .frame(height: 82)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

struct MatrixHeatmapView: View {
    @ObservedObject var store: ProbeStore
    private let buttons = RC003Button.allCases
    private let cellSize: CGFloat = 21

    var body: some View {
        VStack(spacing: 2) {
            // Column headers
            HStack(spacing: 2) {
                Color.clear.frame(width: 30, height: 18)
                ForEach(buttons) { col in
                    Text(col.matrixLabel)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .frame(width: cellSize, height: 18)
                        .foregroundStyle(store.activeButtons.contains(col) ? Color.green : Color.secondary)
                }
            }

            ForEach(Array(buttons.enumerated()), id: \.element.id) { rIdx, row in
                HStack(spacing: 2) {
                    Text(row.matrixLabel)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .frame(width: 30, height: cellSize, alignment: .trailing)
                        .foregroundStyle(store.activeButtons.contains(row) ? Color.green : Color.secondary)

                    ForEach(Array(buttons.enumerated()), id: \.element.id) { cIdx, col in
                        if rIdx == cIdx {
                            let singleOk = store.singleKeyStats[row]?.passed ?? false
                            RoundedRectangle(cornerRadius: 3)
                                .fill(singleOk ? Color.green.opacity(0.35) : Color.secondary.opacity(0.10))
                                .frame(width: cellSize, height: cellSize)
                                .overlay(Text("·").font(.system(size: 10)).foregroundStyle(.secondary))
                        } else {
                            let pair = ButtonPair(row, col)
                            let rec = store.pairResults[pair]
                            let isCurrent = store.currentGuidedPair?.pair == pair
                            RoundedRectangle(cornerRadius: 3)
                                .fill(cellColor(for: rec?.kind))
                                .frame(width: cellSize, height: cellSize)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .strokeBorder(isCurrent ? Color.accentColor : Color.clear, lineWidth: 1.6)
                                )
                                .help("\(pair.displayName): \(rec?.note ?? "未测")")
                        }
                    }
                }
            }
        }
    }

    private func cellColor(for kind: PairResultKind?) -> Color {
        switch kind {
        case .passed: return .green.opacity(0.8)
        case .blocked: return .red.opacity(0.75)
        case .replaced: return .orange.opacity(0.8)
        case .reserved: return .yellow.opacity(0.65)
        case nil: return .secondary.opacity(0.14)
        }
    }
}
