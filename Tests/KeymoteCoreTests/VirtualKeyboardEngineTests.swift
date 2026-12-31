import Foundation
import Testing
@testable import KeymoteCore

@Suite("VirtualKeyboardEngine 虚拟键盘引擎")
struct VirtualKeyboardEngineTests {
    private func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

    @Test("默认 5 页 10×5 正交布局：输入顶排数字、成对符号宏、Keypad 小键盘、导航编辑快捷与 F1–F20/原生系统合并页")
    func defaultFivePageTenByFiveLayout() throws {
        let config = VirtualKeyboardConfig.rc003Default()
        #expect(config.pages.count == 5)
        #expect(config.pages.map(\.name) == ["Type", "Nav", "Sym", "Num", "Sys"])
        L10n.withLanguage(.zhHans) {
            #expect(VirtualKeyboardEngine(config: config).snapshot.pageNames == ["输入", "导航", "符号", "数字", "系统"])
        }
        L10n.withLanguage(.en) {
            #expect(VirtualKeyboardEngine(config: config).snapshot.pageNames == ["Type", "Nav", "Sym", "Num", "Sys"])
        }
        for page in config.pages {
            #expect(page.rows == 5)
            #expect(page.cols == 10)
            #expect(page.cells.count == 50)
            // Bottom Row 4: p31n outer-to-inner mirror + fn / 清饰 in center (tool-private controls)
            #expect(page.cell(row: 4, col: 0)?.kind == .control(.modifier(.leftOption)))
            #expect(page.cell(row: 4, col: 1)?.kind == .control(.modifier(.leftCommand)))
            #expect(page.cell(row: 4, col: 2)?.kind == .control(.modifier(.leftShift)))
            #expect(page.cell(row: 4, col: 3)?.kind == .control(.modifier(.leftControl)))
            #expect(page.cell(row: 4, col: 4)?.kind == .control(.modifier(.fn)))
            #expect(page.cell(row: 4, col: 5)?.kind == .control(.clearModifiers))
            #expect(page.cell(row: 4, col: 6)?.kind == .control(.modifier(.rightControl)))
            #expect(page.cell(row: 4, col: 7)?.kind == .control(.modifier(.rightShift)))
            #expect(page.cell(row: 4, col: 8)?.kind == .control(.modifier(.rightCommand)))
            #expect(page.cell(row: 4, col: 9)?.kind == .control(.modifier(.rightOption)))
        }

        // Page 0 (输入): Row 0 has standard top-row digits 1..0; Row 2 Col 9 has Shuangpin `;`
        let input = config.pages[0]
        #expect(input.cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(key: .digit1)), absorbsModifiers: true))
        #expect(input.cell(row: 0, col: 9)?.kind == .action(.keyChord(KeyChord(key: .digit0)), absorbsModifiers: true))
        let semi = input.cell(row: 2, col: 9)
        #expect(semi?.label == ";")
        #expect(semi?.shiftedLabel == ":")
        #expect(semi?.kind == .action(.keyChord(KeyChord(key: .semicolon)), absorbsModifiers: true))

        // Page 1 (导航): Left 5×4 custom nav + `` ` `` / Return / dual Space; Right 4×4 editing shortcuts
        let nav = config.pages[1]
        #expect(nav.cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(key: .escape)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 1)?.isEmpty == true)
        #expect(nav.cell(row: 0, col: 2)?.kind == .action(.keyChord(KeyChord(key: .pageUp)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 3)?.isEmpty == true)
        #expect(nav.cell(row: 0, col: 4)?.kind == .action(.keyChord(KeyChord(key: .forwardDelete)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 0)?.kind == .action(.keyChord(KeyChord(key: .grave)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 1)?.kind == .action(.keyChord(KeyChord(key: .home)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 2)?.kind == .action(.keyChord(KeyChord(key: .pageDown)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 3)?.kind == .action(.keyChord(KeyChord(key: .end)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 4)?.kind == .action(.keyChord(KeyChord(key: .delete)), absorbsModifiers: true))
        #expect(nav.cell(row: 2, col: 0)?.kind == .action(.keyChord(KeyChord(key: .tab)), absorbsModifiers: true))
        #expect(nav.cell(row: 2, col: 2)?.kind == .action(.keyChord(KeyChord(key: .upArrow)), absorbsModifiers: true))
        #expect(nav.cell(row: 2, col: 4)?.kind == .action(.keyChord(KeyChord(key: .return)), absorbsModifiers: true))
        #expect(nav.cell(row: 3, col: 0)?.kind == .action(.keyChord(KeyChord(key: .space)), absorbsModifiers: true))
        #expect(nav.cell(row: 3, col: 1)?.kind == .action(.keyChord(KeyChord(key: .leftArrow)), absorbsModifiers: true))
        #expect(nav.cell(row: 3, col: 2)?.kind == .action(.keyChord(KeyChord(key: .downArrow)), absorbsModifiers: true))
        #expect(nav.cell(row: 3, col: 3)?.kind == .action(.keyChord(KeyChord(key: .rightArrow)), absorbsModifiers: true))
        #expect(nav.cell(row: 3, col: 4)?.kind == .action(.keyChord(KeyChord(key: .space)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 6)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .a)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 7)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .c)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 8)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .v)), absorbsModifiers: true))
        #expect(nav.cell(row: 0, col: 9)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .x)), absorbsModifiers: true))
        #expect(nav.cell(row: 1, col: 8)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .f)), absorbsModifiers: true))
        #expect(nav.cell(row: 2, col: 8)?.kind == .action(.os(.switchInputSource), absorbsModifiers: false))

        // Page 2 (符号): Row 3 has paired auto-center macros () [] {} <> | "" '' ``
        let symbols = config.pages[2]
        #expect(symbols.cell(row: 3, col: 0)?.label == "()")
        #expect(symbols.cell(row: 3, col: 4)?.isEmpty == true)
        #expect(symbols.cell(row: 3, col: 5)?.label == "\"\"")
        #expect(symbols.cell(row: 3, col: 7)?.label == "``")

        // Page 3 (数字): Centered Cols 3..7 pure macOS Keypad keycodes (18/18 Keypad keys)
        let keypad = config.pages[3]
        #expect(keypad.cell(row: 1, col: 0)?.isEmpty == true)
        #expect(keypad.cell(row: 0, col: 3)?.kind == .action(.keyChord(KeyChord(key: .keypadClear)), absorbsModifiers: true))
        #expect(keypad.cell(row: 0, col: 4)?.kind == .action(.keyChord(KeyChord(key: .keypadEquals)), absorbsModifiers: true))
        #expect(keypad.cell(row: 0, col: 7)?.kind == .action(.keyChord(KeyChord(key: .keypadEnter)), absorbsModifiers: true))
        #expect(keypad.cell(row: 1, col: 4)?.kind == .action(.keyChord(KeyChord(key: .keypad7)), absorbsModifiers: true))
        #expect(keypad.cell(row: 3, col: 3)?.kind == .action(.keyChord(KeyChord(key: .keypad0)), absorbsModifiers: true))
        #expect(keypad.cell(row: 3, col: 7)?.kind == .action(.keyChord(KeyChord(key: .keypadDecimal)), absorbsModifiers: true))

        // Page 4 (系统): Left 5×4 F1–F20 + Right 5×4 native OS APIs, keyboard-synthesized shortcuts, macros, media & private OSK controls
        let system = config.pages[4]
        #expect(system.cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(key: .f1)), absorbsModifiers: true))
        #expect(system.cell(row: 1, col: 4)?.kind == .action(.keyChord(KeyChord(key: .f10)), absorbsModifiers: true))
        #expect(system.cell(row: 2, col: 0)?.kind == .action(.keyChord(KeyChord(key: .f11)), absorbsModifiers: true))
        #expect(system.cell(row: 3, col: 4)?.kind == .action(.keyChord(KeyChord(key: .f20)), absorbsModifiers: true))
        #expect(system.cell(row: 0, col: 5)?.kind == .action(.os(.missionControl), absorbsModifiers: false))
        #expect(system.cell(row: 0, col: 6)?.kind == .action(.os(.showDesktop), absorbsModifiers: false))
        #expect(system.cell(row: 0, col: 7)?.kind == .action(.os(.appExpose), absorbsModifiers: false))
        #expect(system.cell(row: 0, col: 8)?.kind == .action(.os(.launchpad), absorbsModifiers: false))
        #expect(system.cell(row: 0, col: 9)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftControl, .leftCommand], key: .q)), absorbsModifiers: true))
        #expect(system.cell(row: 1, col: 5)?.kind == .action(.os(.screenshotToolbar), absorbsModifiers: false))
        #expect(system.cell(row: 1, col: 9)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftOption, .leftCommand], key: .escape)), absorbsModifiers: true))
        #expect(system.cell(row: 2, col: 7)?.kind == .action(.mediaKey(.volumeUp), absorbsModifiers: false))
        #expect(system.cell(row: 2, col: 9)?.kind == .control(.switchMonitor))
        #expect(system.cell(row: 3, col: 8)?.kind == .action(.os(.switchInputSource), absorbsModifiers: false))
        #expect(system.cell(row: 3, col: 9)?.kind == .control(.dismiss))
        #expect(!system.cells.contains { $0.kind == .action(.mediaKey(.brightnessUp), absorbsModifiers: false) || $0.kind == .action(.mediaKey(.brightnessDown), absorbsModifiers: false) })

        // Codable round-trip verification
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(VirtualKeyboardConfig.self, from: data)
        #expect(decoded == config)
    }

    @Test("方向键 0ms 单步移位（带环绕与留白自动跳过）+ 长按跳半行与纵跳顶底（无回弹无死角）")
    func directionalStepSmartSkipWrapAndHoldJump() {
        var engine = VirtualKeyboardEngine()
        #expect(engine.cursorRow == 2)
        #expect(engine.cursorCol == 4)

        // Short tap right -> immediate 0ms move to col 5 ('h')
        let rDown = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(100))))
        #expect(engine.cursorCol == 5)
        #expect(rDown.effects == [.scheduleTimer(.directionHold, fireAtNs: ms(300))])
        let rUp = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(160))))
        #expect(rUp.effects == [.cancelTimer(.directionHold)])

        // Hold right >= 200ms from col 5 -> half-row (+5) wraps cleanly to col 0 ('a')
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(200))))
        #expect(engine.cursorCol == 6)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(400)))
        #expect(engine.cursorCol == 0)
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(450))))

        // Hold down from row 2 -> snaps straight to bottom modifier row (row 4)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(500))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(700)))
        #expect(engine.cursorRow == 4)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(750))))

        // Hold down while already on row 4 -> wraps cleanly to row 0 without bouncing back
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(800))))
        #expect(engine.cursorRow == 0)
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1000)))
        #expect(engine.cursorRow == 0)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1050))))

        // Switch to Page 2 (符号) via 2 Vol- taps, move to Row 3 Col 3 (`<>`), step right -> skips blank Col 4 and lands on Col 5 (`""`)!
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(1100))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(1120))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(1140))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(1160))))
        #expect(engine.pageIndex == 2)
        for i in 0..<3 {
            let t = ms(1200 + UInt64(i * 40))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: t)))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: t + ms(20))))
        }
        for i in 0..<3 {
            let t = ms(1350 + UInt64(i * 40))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: t)))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: t + ms(20))))
        }
        #expect(engine.cursorRow == 3)
        #expect(engine.cursorCol == 3) // `<>`
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(1500))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(1520))))
        #expect(engine.cursorCol == 5) // Skipped blank Col 4 -> landed on `""`!

        // Switch to Page 3 (数字 Keypad): move to Row 4 Col 1 (左⌘, where Col 1 Rows 0..3 are all blank)
        // Tapping Up must NOT dead-end — snaps cleanly into Row 3 Col 3 (`0`)!
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(1600))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(1630))))
        #expect(engine.pageIndex == 3)
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(1700))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1900)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1930))))
        #expect(engine.cursorRow == 4)
        while engine.cursorCol != 1 {
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(2000))))
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(2020))))
        }
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(2100))))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(2130))))
        #expect(engine.cursorRow == 3)
        #expect(engine.cursorCol == 3)
    }

    @Test("成对符号自动补全并左移置中、导航页编辑快捷键与系统页原生调用/音量连发")
    func pairedSymbolsEditShortcutsAndNativeSystemPage() {
        var engine = VirtualKeyboardEngine()

        // 1. Page 1 (导航): Cursor starts on Row 2 Col 4 (`↩`); jump up to Row 0 Col 4 (`Del`), step right across blank Col 5 -> Col 7 (`复制` = ⌘C)
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(10))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(30))))
        #expect(engine.pageIndex == 1)
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(50))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(250)))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(280))))
        while engine.cursorCol != 7 {
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(300))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(320))))
        }
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 7)
        let copyOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(350))))
        #expect(copyOut.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .c)))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(380))))

        // 2. Page 2 (符号): Move to Row 3 Col 0 (`()` paired macro -> emits MacroAction [Shift+9, Shift+0, LeftArrow])
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(410))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(430))))
        #expect(engine.pageIndex == 2)
        for i in 0..<3 {
            let t = ms(450 + UInt64(i * 30))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: t)))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: t + ms(15))))
        }
        while engine.cursorCol != 0 {
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(560))))
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(580))))
        }
        #expect(engine.cursorRow == 3)
        #expect(engine.cursorCol == 0)

        let pairOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(600))))
        #expect(pairOut.effects == [
            .performAction(.chordSequence([
                KeyChord(modifiers: [.leftShift], key: .digit9),
                KeyChord(modifiers: [.leftShift], key: .digit0),
                KeyChord(key: .leftArrow),
            ], stepDelayMs: 16, label: "()")),
        ])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(630))))

        // 3. Page 3 (数字): Verify Keypad keycode emission
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(680))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(700))))
        #expect(engine.pageIndex == 3)
        // Cursor auto-snapped from Row 3 Col 0 (empty) to Row 3 Col 3 (`0` = keypad0)
        #expect(engine.cursorRow == 3)
        #expect(engine.cursorCol == 3)
        let kpZero = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(730))))
        #expect(kpZero.effects.contains(.performAction(.keyChord(KeyChord(key: .keypad0)))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(760))))

        // 4. Page 4 (系统): Cursor stays at Row 3 Col 3 (`F19`); move right to Col 7 (`下曲`) then up 1 -> Row 2 Col 7 (`音+` = volumeUp hold-repeat)
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(820))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(840))))
        #expect(engine.pageIndex == 4)
        while engine.cursorCol != 7 {
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(860))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(875))))
        }
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(890))))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(905))))
        #expect(engine.cursorRow == 2)
        #expect(engine.cursorCol == 7)

        let volDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(920))))
        #expect(volDown.effects == [
            .performAction(.mediaKey(.volumeUp)),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(1180)),
        ])
        let volRepeat = engine.handle(.timerFired(.keyRepeat, atNs: ms(1180)))
        #expect(volRepeat.effects == [
            .performAction(.mediaKey(.volumeUp)),
            .scheduleTimer(.keyRepeat, fireAtNs: ms(1290)),
        ])
        let volUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1220))))
        #expect(volUp.effects == [.cancelTimer(.keyRepeat)])

        // Jump up to Row 0 Col 7, step left 1 -> Row 0 Col 6 (`桌面` = .os(.showDesktop) native system action)
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(1260))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1460)))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(1480))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1500))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1520))))
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 6)
        let desktopOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1560))))
        #expect(desktopOut.effects == [.performAction(.os(.showDesktop))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1590))))

        // Hold left from Col 6 (`桌面`) -> jumps exact -5 across midline straight into Col 1 (`F2`)!
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1620))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1820)))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1850))))
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 1)
        let f2Out = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1880))))
        #expect(f2Out.effects.contains(.performAction(.keyChord(KeyChord(key: .f2)))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1900))))
    }

    @Test("p31n 左右修饰键独立三态循环（关→粘滞→锁定→关）、自由叠加与粘滞自动消耗")
    func leftRightStackableModifiersStickyAndLocked() {
        var engine = VirtualKeyboardEngine()

        // Jump to modifier row (Row 4, Col 4 = fn), step left 3 times to Col 1 = 左⌘
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(10))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(210)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(240))))
        #expect(engine.cursorRow == 4)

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

        // Jump up to Row 0 Col 7 ('8' = digit8) -> emits [leftCommand, rightShift] + digit8
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(1100))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1300)))
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(1330))))
        #expect(engine.cursorRow == 0)
        #expect(engine.cursorCol == 7)

        let fire1 = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1400))))
        #expect(fire1.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand, .rightShift], key: .digit8)))))
        #expect(engine.modifierStates[.rightShift] == nil)
        #expect(engine.modifierStates[.leftCommand] == .locked)
        #expect(!engine.snapshot.isShiftActive)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1440))))

        // Tap OK again -> still carries locked 左⌘
        let fire2 = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1500))))
        #expect(fire2.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .digit8)))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1540))))

        // Move to Row 4 Col 5 (清饰) and tap OK -> clears locked 左⌘
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(1600))))
        _ = engine.handle(.timerFired(.directionHold, atNs: ms(1800)))
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1830))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1860))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1890))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(1920))))
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(1950))))
        #expect(engine.cursorRow == 4)
        #expect(engine.cursorCol == 5)

        let clearOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(2000))))
        #expect(clearOut.effects == [.flashHint(.modifiersCleared)])
        #expect(engine.modifierStates.isEmpty)
    }

    @Test("中英文标点条件渲染：输入页与符号页随输入法状态动态切换键帽主标与角标")
    func chineseAndEnglishConditionalSymbolRendering() {
        let config = VirtualKeyboardConfig.rc003Default()
        let input = config.pages[0]
        let symbols = config.pages[2]

        // Page 0 (输入): top-row digits shifted punctuation & bottom-right punctuation
        let digit1 = input.cell(row: 0, col: 0)!
        #expect(digit1.displayLabel(shiftActive: false, chineseMode: false) == "1")
        #expect(digit1.displayLabel(shiftActive: false, chineseMode: true) == "1")
        #expect(digit1.displayLabel(shiftActive: true, chineseMode: false) == "!")
        #expect(digit1.displayLabel(shiftActive: true, chineseMode: true) == "！")
        #expect(digit1.secondaryHintLabel(shiftActive: false, chineseMode: false) == "!")
        #expect(digit1.secondaryHintLabel(shiftActive: false, chineseMode: true) == "！")

        let semi = input.cell(row: 2, col: 9)!
        #expect(semi.displayLabel(shiftActive: false, chineseMode: false) == ";")
        #expect(semi.displayLabel(shiftActive: false, chineseMode: true) == "；")
        #expect(semi.displayLabel(shiftActive: true, chineseMode: false) == ":")
        #expect(semi.displayLabel(shiftActive: true, chineseMode: true) == "：")
        #expect(semi.secondaryHintLabel(shiftActive: false, chineseMode: true) == "：")

        let comma = input.cell(row: 3, col: 7)!
        #expect(comma.displayLabel(shiftActive: false, chineseMode: true) == "，")
        #expect(comma.displayLabel(shiftActive: true, chineseMode: true) == "《")
        let period = input.cell(row: 3, col: 8)!
        #expect(period.displayLabel(shiftActive: false, chineseMode: true) == "。")
        #expect(period.displayLabel(shiftActive: true, chineseMode: true) == "》")
        let slash = input.cell(row: 3, col: 9)!
        #expect(slash.displayLabel(shiftActive: false, chineseMode: true) == "/")
        #expect(slash.displayLabel(shiftActive: true, chineseMode: true) == "？")

        // Page 1 (符号): single symbols & paired auto-center macros
        #expect(symbols.cell(row: 1, col: 2)?.displayLabel(shiftActive: false, chineseMode: false) == "[")
        #expect(symbols.cell(row: 1, col: 2)?.displayLabel(shiftActive: false, chineseMode: true) == "【")
        #expect(symbols.cell(row: 1, col: 3)?.displayLabel(shiftActive: false, chineseMode: true) == "】")
        #expect(symbols.cell(row: 2, col: 2)?.displayLabel(shiftActive: false, chineseMode: true) == "、")

        #expect(symbols.cell(row: 3, col: 0)?.displayLabel(shiftActive: false, chineseMode: false) == "()")
        #expect(symbols.cell(row: 3, col: 0)?.displayLabel(shiftActive: false, chineseMode: true) == "（）")
        #expect(symbols.cell(row: 3, col: 1)?.displayLabel(shiftActive: false, chineseMode: false) == "[]")
        #expect(symbols.cell(row: 3, col: 1)?.displayLabel(shiftActive: false, chineseMode: true) == "【】")
        #expect(symbols.cell(row: 3, col: 2)?.displayLabel(shiftActive: false, chineseMode: true) == "{}")
        #expect(symbols.cell(row: 3, col: 3)?.displayLabel(shiftActive: false, chineseMode: true) == "《》")
        #expect(symbols.cell(row: 3, col: 5)?.displayLabel(shiftActive: false, chineseMode: true) == "“”")
        #expect(symbols.cell(row: 3, col: 6)?.displayLabel(shiftActive: false, chineseMode: true) == "‘’")
        #expect(symbols.cell(row: 3, col: 7)?.displayLabel(shiftActive: false, chineseMode: true) == "··")
    }

    @Test("物理键短按/长按：返/主/音± 长按三态切左修饰、菜单长按切中英、TV 长按移位与短按退出")
    func physicalShortcutsLeftModifierHoldsMenuIMEAndTVDock() {
        var engine = VirtualKeyboardEngine()

        // 1. Short taps: Back -> Delete, Home -> Space, Menu -> Return (each fires on release via unified Action)
        let backDown = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(100))))
        #expect(backDown.effects == [.scheduleTimer(.physicalHold, fireAtNs: ms(320))])
        let backUp = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(160))))
        #expect(backUp.effects == [.cancelTimer(.physicalHold), .performAction(.keyChord(KeyChord(key: .delete)))])

        let homeDown = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(200))))
        #expect(homeDown.effects == [.scheduleTimer(.physicalHold, fireAtNs: ms(420))])
        let homeUp = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(260))))
        #expect(homeUp.effects == [.cancelTimer(.physicalHold), .performAction(.keyChord(KeyChord(key: .space)))])

        let menuDown = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(300))))
        #expect(menuDown.effects == [.scheduleTimer(.physicalHold, fireAtNs: ms(520))])
        let menuUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(360))))
        #expect(menuUp.effects == [.cancelTimer(.physicalHold), .performAction(.keyChord(KeyChord(key: .return)))])

        // 2. Physical holds on Back / Home / Vol+ / Vol- cycle Left Option / Command / Shift / Control (same 3-state latch as OSK tiles)
        let modHolds: [(KeyID, ModifierKey)] = [
            (.back, .leftOption),
            (.home, .leftCommand),
            (.volUp, .leftShift),
            (.volDown, .leftControl),
        ]
        var now: UInt64 = 500
        for (physKey, mod) in modHolds {
            // Hold 1 -> sticky
            _ = engine.handle(.keyEdge(.init(key: physKey, kind: .down, timestampNs: ms(now))))
            let stickyOut = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 220)))
            #expect(stickyOut.effects == [.flashHint(.modifierChanged(mod, .sticky))])
            #expect(engine.modifierStates[mod] == .sticky)
            let up1 = engine.handle(.keyEdge(.init(key: physKey, kind: .up, timestampNs: ms(now + 260))))
            #expect(up1.effects.isEmpty)
            now += 320

            // Hold 2 -> locked
            _ = engine.handle(.keyEdge(.init(key: physKey, kind: .down, timestampNs: ms(now))))
            let lockedOut = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 220)))
            #expect(lockedOut.effects == [.flashHint(.modifierChanged(mod, .locked))])
            #expect(engine.modifierStates[mod] == .locked)
            _ = engine.handle(.keyEdge(.init(key: physKey, kind: .up, timestampNs: ms(now + 260))))
            now += 320
        }
        // All 4 left modifiers stacked as locked simultaneously, without changing pageIndex
        #expect(engine.pageIndex == 0)
        #expect(engine.modifierStates.count == 4)

        // Hold 3 on each -> releases back to off
        for (physKey, mod) in modHolds {
            _ = engine.handle(.keyEdge(.init(key: physKey, kind: .down, timestampNs: ms(now))))
            let offOut = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 220)))
            #expect(offOut.effects == [.flashHint(.modifierChanged(mod, .off))])
            #expect(engine.modifierStates[mod] == nil)
            _ = engine.handle(.keyEdge(.init(key: physKey, kind: .up, timestampNs: ms(now + 260))))
            now += 320
        }
        #expect(engine.modifierStates.isEmpty)

        // 3. Combining physical hold + physical tap: Hold Home (左⌘ sticky) + tap Home (Space) -> emits ⌘Space & consumes sticky
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(now))))
        _ = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 220)))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(now + 250))))
        now += 300
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(now))))
        let spotlightOut = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(now + 60))))
        #expect(spotlightOut.effects == [
            .cancelTimer(.physicalHold),
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .space))),
        ])
        #expect(engine.modifierStates.isEmpty)
        now += 200

        // 4. Menu hold >= 220ms dispatches unified .os(.switchInputSource) without firing Return on release
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(now))))
        let imeHold = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 220)))
        #expect(imeHold.effects == [.performAction(.os(.switchInputSource))])
        let imeUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(now + 280))))
        #expect(imeUp.effects.isEmpty)
        now += 400

        // 5. TV hold >= 240ms cycles dock position: bottom -> top -> left -> right -> bottom without dismissing
        #expect(engine.dockPosition == .bottom)
        let expectedCycle: [VirtualKeyboardDockPosition] = [.top, .left, .right, .bottom]
        for expectedPos in expectedCycle {
            let tvDown = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(now))))
            #expect(tvDown.effects == [.scheduleTimer(.physicalHold, fireAtNs: ms(now + 240))])
            let tvHold = engine.handle(.timerFired(.physicalHold, atNs: ms(now + 240)))
            #expect(engine.dockPosition == expectedPos)
            #expect(tvHold.effects == [.flashHint(.dockMoved(expectedPos))])
            #expect(!engine.isDone)
            let tvUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(now + 300))))
            #expect(tvUp.effects.isEmpty)
            now += 400
        }

        // 6. TV short tap (< 240ms) dismisses cleanly on keyUp
        let closeDown = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(now))))
        #expect(closeDown.effects == [.scheduleTimer(.physicalHold, fireAtNs: ms(now + 240))])
        let closeUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(now + 80))))
        #expect(closeUp.effects == [.cancelTimer(.physicalHold), .dismissed])
        #expect(engine.isDone)
    }

    @Test("虚拟键盘格子原生支持任意通用 Action（命令行 / 切 App / 引擎动作），与工具专有控制严格解耦")
    func virtualKeyboardDispatchesArbitraryGlobalActions() {
        let filmCmd = CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "right"], label: "右窗")
        let customPage = VirtualKeyboardPageSpec(
            id: "custom",
            name: "自定义",
            rows: 1,
            cols: 3,
            cells: [
                .action("右窗", .os(.runCommand(filmCmd)), absorbsModifiers: false),
                .action("Safari", .os(.activateApp(bundleID: "com.apple.Safari")), absorbsModifiers: false),
                .action("网格", .engine(.openTool(.gridPointer)), absorbsModifiers: false),
            ]
        )
        var engine = VirtualKeyboardEngine(
            config: VirtualKeyboardConfig(pages: [customPage], initialRow: 0, initialCol: 0)
        )

        let cmdOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(10))))
        #expect(cmdOut.effects == [.performAction(.os(.runCommand(filmCmd)))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(30))))

        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(50))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(70))))
        let appOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(90))))
        #expect(appOut.effects == [.performAction(.os(.activateApp(bundleID: "com.apple.Safari")))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(110))))

        _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(130))))
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(150))))
        let engineOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(170))))
        #expect(engineOut.effects == [.performAction(.engine(.openTool(.gridPointer)))])
    }
}
