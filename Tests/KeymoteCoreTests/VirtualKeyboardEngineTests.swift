import Foundation
import Testing
@testable import KeymoteCore

@Suite("VirtualKeyboardEngine 虚拟键盘引擎")
struct VirtualKeyboardEngineTests {
    private func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

    @Test("默认 4 页 10×4 正交布局完整无缺，复刻 p31n 修饰键序、双拼分号 `;` 与九宫格数字")
    func defaultP31nAlignedFourPageLayoutAndNumpad() throws {
        let config = VirtualKeyboardConfig.rc003Default()
        #expect(config.pages.count == 4)
        #expect(config.pages.map(\.name) == ["字母", "数符", "导航", "功能"])
        for page in config.pages {
            #expect(page.rows == 4)
            #expect(page.cols == 10)
            #expect(page.cells.count == 40)
            // Bottom row: p31n outer-to-inner mirror + fn / 清饰 in center
            #expect(page.cell(row: 3, col: 0)?.kind == .modifier(.leftOption))
            #expect(page.cell(row: 3, col: 1)?.kind == .modifier(.leftCommand))
            #expect(page.cell(row: 3, col: 2)?.kind == .modifier(.leftShift))
            #expect(page.cell(row: 3, col: 3)?.kind == .modifier(.leftControl))
            #expect(page.cell(row: 3, col: 4)?.kind == .modifier(.fn))
            #expect(page.cell(row: 3, col: 5)?.kind == .clearModifiers)
            #expect(page.cell(row: 3, col: 6)?.kind == .modifier(.rightControl))
            #expect(page.cell(row: 3, col: 7)?.kind == .modifier(.rightShift))
            #expect(page.cell(row: 3, col: 8)?.kind == .modifier(.rightCommand))
            #expect(page.cell(row: 3, col: 9)?.kind == .modifier(.rightOption))
        }

        // Page 0 (字母): Row 1 Col 9 must be `;` (shifted `:`) for Microsoft Shuangpin
        let semi = config.pages[0].cell(row: 1, col: 9)
        #expect(semi?.label == ";")
        #expect(semi?.shiftedLabel == ":")
        #expect(semi?.kind == .key(.semicolon))

        // Page 1 (数符): Right 5×3 matches p31n fn3_layer numpad (+ 7 8 9 * / - 4 5 6 / / 0 1 2 3 .)
        let numSym = config.pages[1]
        #expect(numSym.cell(row: 0, col: 6)?.kind == .key(.digit7))
        #expect(numSym.cell(row: 0, col: 7)?.kind == .key(.digit8))
        #expect(numSym.cell(row: 0, col: 8)?.kind == .key(.digit9))
        #expect(numSym.cell(row: 1, col: 6)?.kind == .key(.digit4))
        #expect(numSym.cell(row: 1, col: 7)?.kind == .key(.digit5))
        #expect(numSym.cell(row: 1, col: 8)?.kind == .key(.digit6))
        #expect(numSym.cell(row: 2, col: 5)?.kind == .key(.digit0))
        #expect(numSym.cell(row: 2, col: 6)?.kind == .key(.digit1))
        #expect(numSym.cell(row: 2, col: 7)?.kind == .key(.digit2))
        #expect(numSym.cell(row: 2, col: 8)?.kind == .key(.digit3))
        #expect(numSym.cell(row: 2, col: 9)?.kind == .key(.period))

        // Codable round-trip verification
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(VirtualKeyboardConfig.self, from: data)
        #expect(decoded == config)
    }

    @Test("方向键 0ms 单步移位（带边缘环绕）+ 长按跳半行与纵跳顶底（无回弹）")
    func directionalStepWrapAndHoldJump() {
        var engine = VirtualKeyboardEngine()
        #expect(engine.cursorRow == 1)
        #expect(engine.cursorCol == 4)

        // Short tap right -> immediate 0ms move to col 5 ('h')
        let rDown = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(100))))
        #expect(engine.cursorCol == 5)
        #expect(rDown.effects == [.scheduleTimer(.directionHold, fireAtNs: ms(300))])
        let rUp = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(160))))
        #expect(rUp.effects == [.cancelTimer(.directionHold)])
        #expect(engine.cursorCol == 5)

        // Hold right >= 200ms from col 5 -> 0ms moves to 6, hold adds +4 => col 0 (exact +5 half-row wrap)
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(200))))
        #expect(engine.cursorCol == 6)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(400)))
        #expect(engine.cursorCol == 0)
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(450))))

        // Short tap left from col 0 -> wraps to col 9 (';')
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(500))))
        #expect(engine.cursorCol == 9)
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(540))))

        // Hold down from row 1 -> snaps straight to bottom modifier row (row 3)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(600))))
        #expect(engine.cursorRow == 2)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(800)))
        #expect(engine.cursorRow == 3)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(850))))

        // Hold down while already on row 3 -> wraps cleanly to row 0 without bouncing back
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(900))))
        #expect(engine.cursorRow == 0)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1100)))
        #expect(engine.cursorRow == 0)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1150))))

        // Hold up while already on row 0 -> wraps cleanly to row 3 (modifier row) without bouncing back
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(1200))))
        #expect(engine.cursorRow == 3)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1400)))
        #expect(engine.cursorRow == 3)
    }

    @Test("p31n 左右修饰键独立三态循环（关→粘滞→锁定→关）、自由叠加与粘滞自动消耗")
    func leftRightStackableModifiersStickyAndLocked() {
        var engine = VirtualKeyboardEngine()

        // Jump to modifier row (Row 3, Col 4 = fn), step left 3 times to Col 1 = 左⌘
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(10))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(210)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(240))))
        #expect(engine.cursorRow == 3)

        for i in 0..<3 {
            let t = ms(300 + UInt64(i * 50))
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: t)))
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: t + ms(20))))
        }
        #expect(engine.cursorCol == 1) // 左⌘

        // Tap OK twice on 左⌘ -> sticky -> locked
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(500))))
        #expect(engine.modifierStates[.leftCommand] == .sticky)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(530))))

        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(600))))
        #expect(engine.modifierStates[.leftCommand] == .locked)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(630))))

        // Hold right from Col 1 -> +5 lands on Col 6 (右⌃), step right 1 -> Col 7 (右⇧)
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(700))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(900)))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(930))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(960))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(990))))
        #expect(engine.cursorCol == 7) // 右⇧

        // Tap OK once on 右⇧ -> sticky (stacked with locked 左⌘)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1020))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1050))))
        #expect(engine.modifierStates[.leftCommand] == .locked)
        #expect(engine.modifierStates[.rightShift] == .sticky)
        #expect(engine.snapshot.isShiftActive)

        // Jump up to Row 0 Col 7 ('i') and tap OK -> emits [leftCommand, rightShift] + i
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(1100))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1300)))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(1330))))
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 7)

        let fire1 = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1400))))
        #expect(fire1.effects.contains(.emitChord(KeyChord(modifiers: [.leftCommand, .rightShift], key: .i))))
        #expect(engine.modifierStates[.rightShift] == nil)
        #expect(engine.modifierStates[.leftCommand] == .locked)
        #expect(!engine.snapshot.isShiftActive)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1440))))

        // Tap OK again -> still carries locked 左⌘
        let fire2 = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1500))))
        #expect(fire2.effects.contains(.emitChord(KeyChord(modifiers: [.leftCommand], key: .i))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1540))))

        // Move to Row 3 Col 5 (清饰) and tap OK -> clears locked 左⌘
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(1600))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1800)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1830))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1860))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1890))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1920))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1950))))
        #expect(engine.cursorRow == 3)
        #expect(engine.cursorCol == 5)

        let clearOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(2000))))
        #expect(clearOut.effects == [.flashHint("已清空修饰键")])
        #expect(engine.modifierStates.isEmpty)
    }

    @Test("切页保留修饰键、符号直出 Shift 去重、导航页音量按住连发与调度中心")
    func pageSwitchShiftDedupAndNavMediaRepeat() {
        var engine = VirtualKeyboardEngine()

        // Navigate to Row 3 Col 7 (右⇧) and arm sticky
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(10))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(210)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(240))))
        for i in 0..<3 {
            let t = ms(300 + UInt64(i * 60))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: t)))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: t + ms(30))))
        }
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(500))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(530))))
        #expect(engine.modifierStates[.rightShift] == .sticky)

        // Vol- switches to Page 1 (数符), keeping 右⇧ active
        let toNumSym = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(600))))
        #expect(engine.pageIndex == 1)
        #expect(toNumSym.snapshot.pageName == "数符")
        #expect(engine.modifierStates[.rightShift] == .sticky)
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(630))))

        // Move to Row 0 Col 9 (`*` = leftShift + digit8) -> should keep rightShift without duplicating leftShift
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(700))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(900)))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(930))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(960))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(990))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(1020))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(1050))))
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 9)

        let symOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1100))))
        #expect(symOut.effects.contains(.emitChord(KeyChord(modifiers: [.rightShift], key: .digit8))))
        #expect(engine.modifierStates.isEmpty)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1130))))

        // Vol- switches to Page 2 (导航); cursor is already at Row 0 Col 9 (`音+` = volumeUp)
        let toNav = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(1200))))
        #expect(engine.pageIndex == 2)
        #expect(toNav.snapshot.pageName == "导航")
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(1230))))

        let volDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1300))))
        #expect(volDown.effects == [
            .emitMedia(.volumeUp),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(1560)),
        ])
        let volRepeat = engine.handle(.timerFired(.keyRepeat, atNs: ms(1560)))
        #expect(volRepeat.effects == [
            .emitMedia(.volumeUp),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(1670)),
        ])
        let volUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1600))))
        #expect(volUp.effects == [.cancelTimer(.keyRepeat)])
    }

    @Test("物理高频键：Back 退格连删、Home 空格、Menu 0ms 回车、TV 长按下上左右循环移位与短按退出")
    func physicalShortcutsAndTVDockCycleAndDismiss() {
        var engine = VirtualKeyboardEngine()

        // Back: immediate delete + repeat on hold
        let backDown = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(100))))
        #expect(backDown.effects == [
            .emitChord(KeyChord(key: .delete)),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(340)),
        ])
        let backRepeat = engine.handle(.timerFired(.keyRepeat, atNs: ms(340)))
        #expect(backRepeat.effects == [
            .emitChord(KeyChord(key: .delete)),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(405)),
        ])
        let backUp = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(390))))
        #expect(backUp.effects == [.cancelTimer(.keyRepeat)])

        // Home: immediate Space
        let homeDown = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(500))))
        #expect(homeDown.effects.contains(.emitChord(KeyChord(key: .space))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(540))))

        // Menu: 0ms immediate Return on keyDown (no hold delay)
        let menuDown = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(600))))
        #expect(menuDown.effects == [.emitChord(KeyChord(key: .return))])
        let menuUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(660))))
        #expect(menuUp.effects.isEmpty)

        // TV hold >= 240ms cycles dock position: bottom -> top -> left -> right -> bottom without dismissing
        #expect(engine.dockPosition == .bottom)
        let expectedCycle: [(VirtualKeyboardDockPosition, String)] = [
            (.top, "已移至顶部"),
            (.left, "已移至左侧"),
            (.right, "已移至右侧"),
            (.bottom, "已移至底部"),
        ]
        for (idx, (expectedPos, expectedHint)) in expectedCycle.enumerated() {
            let baseT = ms(900 + UInt64(idx * 400))
            let tvDown = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: baseT)))
            #expect(tvDown.effects == [.scheduleTimer(.closeHold, fireAtNs: baseT + ms(240))])
            let tvHold = engine.handle(.timerFired(.closeHold, atNs: baseT + ms(240)))
            #expect(engine.dockPosition == expectedPos)
            #expect(tvHold.effects == [.flashHint(expectedHint)])
            #expect(!engine.isDone)
            let tvUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: baseT + ms(300))))
            #expect(tvUp.effects.isEmpty)
        }

        // TV short tap (< 240ms) dismisses cleanly on keyUp
        let closeDown = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(3000))))
        #expect(closeDown.effects == [.scheduleTimer(.closeHold, fireAtNs: ms(3240))])
        let closeUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(3080))))
        #expect(closeUp.effects == [.cancelTimer(.closeHold), .dismissed])
        #expect(engine.isDone)
    }
}
