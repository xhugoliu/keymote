import Testing
@testable import KeymoteCore

@Suite("AppSwitcherEngine 原生 ⌘Tab 交互应用切换")
struct AppSwitcherEngineTests {
    private func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

    @Test("打开会话、左右/上下/音±/菜单 0ms 步进与按住连发、主页隐藏、OK 确认切入")
    func navigationRepeatHideAndCommitFlow() {
        var sw = AppSwitcherEngine(config: AppSwitcherConfig(repeatDelayMs: 240, repeatIntervalMs: 110))
        #expect(sw.begin() == [.beginSession])
        #expect(sw.isActive && !sw.isDone)

        // Right -> immediate next step + repeat timer
        let rDown = sw.handleKeyEdge(.init(key: .right, kind: .down, timestampNs: ms(100)))
        #expect(rDown == [.step(.next), .scheduleRepeat(fireAtNs: ms(340))])

        let rTick = sw.handleRepeatTimerFired(atNs: ms(340))
        #expect(rTick == [.step(.next), .scheduleRepeat(fireAtNs: ms(450))])

        let rUp = sw.handleKeyEdge(.init(key: .right, kind: .up, timestampNs: ms(470)))
        #expect(rUp == [.cancelRepeat])

        // Left / Vol+ -> previous step; Menu -> next step
        let lDown = sw.handleKeyEdge(.init(key: .left, kind: .down, timestampNs: ms(500)))
        #expect(lDown == [.step(.previous), .scheduleRepeat(fireAtNs: ms(740))])
        _ = sw.handleKeyEdge(.init(key: .left, kind: .up, timestampNs: ms(550)))

        let mDown = sw.handleKeyEdge(.init(key: .menu, kind: .down, timestampNs: ms(600)))
        #expect(mDown == [.step(.next), .scheduleRepeat(fireAtNs: ms(840))])
        _ = sw.handleKeyEdge(.init(key: .menu, kind: .up, timestampNs: ms(630)))

        // Home -> hide selected app without closing switcher
        let hDown = sw.handleKeyEdge(.init(key: .home, kind: .down, timestampNs: ms(700)))
        #expect(hDown == [.hideSelected])
        #expect(sw.isActive && !sw.isDone)

        // OK -> commits session and marks done
        let okDown = sw.handleKeyEdge(.init(key: .ok, kind: .down, timestampNs: ms(800)))
        #expect(okDown == [.commit])
        #expect(!sw.isActive && sw.isDone)

        // External cancel after commit is a no-op (never sends spurious Esc)
        #expect(sw.cancelExternal().isEmpty)
    }

    @Test("返回键取消与外部强制关闭（电源/30s超时/断连）均发射 cancel 释放 ⌘")
    func backCancelAndExternalCancelSafety() {
        // 1. Back cancels cleanly while canceling any pending repeat timer
        var sw1 = AppSwitcherEngine()
        _ = sw1.begin()
        _ = sw1.handleKeyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(10)))
        let backOut = sw1.handleKeyEdge(.init(key: .back, kind: .down, timestampNs: ms(50)))
        #expect(backOut == [.cancelRepeat, .cancel])
        #expect(sw1.isDone)

        // 2. External cancel while active emits cancelRepeat + cancel and is idempotent
        var sw2 = AppSwitcherEngine()
        _ = sw2.begin()
        _ = sw2.handleKeyEdge(.init(key: .up, kind: .down, timestampNs: ms(10)))
        #expect(sw2.cancelExternal() == [.cancelRepeat, .cancel])
        #expect(sw2.cancelExternal().isEmpty)
    }

    @Test("引擎集成：窗口层菜单短按 Cmd+Tab、双击 Cmd+Shift+Tab、长按打开应用切换；仅电源键回退、语音键隔离防破坏 ⌘")
    func engineIntegrationWithWindowMenuAndPowerOnlyFallback() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // Short tap Menu on Window -> fires Cmd+Tab after doubleTap window
        let tapDown = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(100))))
        #expect(tapDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(320))])
        let tapUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(180))))
        #expect(tapUp.effects == [
            .cancelTimer(.hold),
            .scheduleTimer(.doubleTap, fireAtNs: ms(410)),
        ])
        let tapFire = engine.handle(.timerFired(.doubleTap, atNs: ms(410)))
        #expect(tapFire.effects == [
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .tab))),
        ])

        // Double tap Menu on Window -> fires Cmd+Shift+Tab immediately on 2nd down
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(450))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(490))))
        let doubleDown = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(560))))
        #expect(doubleDown.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .tab))),
        ])
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(600))))

        // Hold Menu (>= 220ms) -> opens ToolID.appSwitcher & schedules 30s idle guard
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(700))))
        let holdOpen = engine.handle(.timerFired(.hold, atNs: ms(920)))
        #expect(holdOpen.effects == [.openTool(.appSwitcher), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_920))])
        #expect(holdOpen.hud.activeToolID == .appSwitcher)
        // Releasing entry Menu key is swallowed
        let holdUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(980))))
        #expect(holdUp.effects.isEmpty)

        // Voice key inside appSwitcher does NOT fall back to base voice shortcut (forwarded & swallowed safely)
        let voiceEdge = PhysicalKeyEdge(key: .voice, kind: .down, timestampNs: ms(1050))
        let voiceInTool = engine.handle(.keyEdge(voiceEdge))
        #expect(voiceInTool.effects == [
            .forwardToTool(toolID: .appSwitcher, edge: voiceEdge),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(31_050)),
        ])
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(1090))))

        // Power hold inside appSwitcher closes tool and opens Overview right on the App Switcher tab
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(1150))))
        let powerHold = engine.handle(.timerFired(.hold, atNs: ms(1410)))
        #expect(powerHold.effects == [
            .closeTool(.appSwitcher),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(31_410)),
        ])
        #expect(powerHold.hud.activeToolID == nil)
        #expect(powerHold.hud.showOverview)
        #expect(powerHold.hud.overviewTarget == .tool(.appSwitcher))
        #expect(powerHold.hud.keySummaries[.ok]?.tapLabel == "切入选中应用")
        #expect(powerHold.hud.keySummaries[.right]?.holdMs == 240)
        #expect(powerHold.hud.keySummaries[.voice] == nil)
        #expect(powerHold.hud.keySummaries[.power]?.holdLabel == "总览")
        #expect(powerHold.hud.keySummaries[.power]?.holdMs == 260)
    }
}
