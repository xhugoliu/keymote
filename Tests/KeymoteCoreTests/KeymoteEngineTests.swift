import Testing
@testable import KeymoteCore

@Suite("KeymoteEngine 1KRO 状态机")
struct KeymoteEngineTests {
    private func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

    @Test("纯单击键在 keyDown 0ms 立即触发，松手不重复")
    func pureTapFiresImmediatelyOnKeyDown() {
        let keymap = Keymap(
            baseLayerID: .base,
            layers: [
                .base: Layer(id: .base, name: "默认", bindings: [.ok: KeyBehavior(tap: .mouseClick(.left))]),
            ]
        )
        var engine = KeymoteEngine(keymap: keymap)

        let downOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(100))))
        #expect(downOut.effects == [.performAction(.mouseClick(.left))])
        #expect(downOut.hud.pressedKey == .ok)

        let upOut = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(150))))
        #expect(upOut.effects.isEmpty)
        #expect(upOut.hud.pressedKey == nil)
    }

    @Test("默认层 OK 单击发左键、双击发回车、长按打开网格指针并吞掉松手")
    func defaultOKTapClicksDoubleTapReturnAndHoldOpensGridPointer() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // Short tap -> waits doubleTap window (230ms) -> left click
        let tapDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(100))))
        #expect(tapDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(340))])
        let tapUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(180))))
        #expect(tapUp.effects == [.cancelTimer(.hold), .scheduleTimer(.doubleTap, fireAtNs: ms(410))])
        let tapFire = engine.handle(.timerFired(.doubleTap, atNs: ms(410)))
        #expect(tapFire.effects == [.performAction(.mouseClick(.left))])

        // Double tap -> Return immediately on 2nd down
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(500))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(540))))
        let doubleDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(640))))
        #expect(doubleDown.effects == [.cancelTimer(.doubleTap), .performAction(.keyChord(KeyChord(key: .return)))])
        let doubleUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(680))))
        #expect(doubleUp.effects.isEmpty)

        // Hold >= 240ms -> opens Grid Pointer (with 30s idle timeout), and releasing OK does NOT leak into the tool
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(800))))
        let holdOut = engine.handle(.timerFired(.hold, atNs: ms(1040)))
        #expect(holdOut.effects == [.openTool(.gridPointer), .scheduleTimer(.overlayIdle, fireAtNs: ms(31_040))])
        #expect(holdOut.hud.activeToolID == .gridPointer)

        let holdUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1200))))
        #expect(holdUp.effects.isEmpty)
    }

    @Test("影音层 菜单键 单击下一首、双击上一首、长按播放/暂停")
    func mediaLayerMenuPlaybackControls() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        _ = engine.handle(.selectLayer(.media, atNs: ms(10)))

        // Single tap -> nextTrack after doubleTap window
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(100))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(150))))
        let nextOut = engine.handle(.timerFired(.doubleTap, atNs: ms(380)))
        #expect(nextOut.effects == [.performAction(.mediaKey(.nextTrack))])

        // Double tap -> previousTrack immediately on 2nd down
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(500))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(540))))
        let prevOut = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(640))))
        #expect(prevOut.effects == [.cancelTimer(.doubleTap), .performAction(.mediaKey(.previousTrack))])
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(680))))

        // Hold >= 260ms -> playPause
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(800))))
        let pauseOut = engine.handle(.timerFired(.hold, atNs: ms(1060)))
        #expect(pauseOut.effects == [.performAction(.mediaKey(.playPause))])
        let pauseUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(1150))))
        #expect(pauseUp.effects.isEmpty)
    }

    @Test("窗口层（底座层）：同应用切窗/应用窗口/调度中心、菜单切应用与空间切换")
    func defaultWindowLayerBindings() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        #expect(engine.hudSnapshot.activeLayerID == .window)

        // Back: tap -> Cmd+`, doubleTap -> Launchpad, hold (420ms) -> Cmd+Q
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(100))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(150))))
        let backTap = engine.handle(.timerFired(.doubleTap, atNs: ms(380)))
        #expect(backTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .grave)))])

        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(500))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(540))))
        let backDouble = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(640))))
        #expect(backDouble.effects.contains(.performAction(.os(.launchpad))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(680))))

        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(800))))
        let backHold = engine.handle(.timerFired(.hold, atNs: ms(1220)))
        #expect(backHold.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .q)))])
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(1260))))

        // Home: tap -> Esc, doubleTap -> Cmd+H, hold -> Mission Control
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1300))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1350))))
        let homeTap = engine.handle(.timerFired(.doubleTap, atNs: ms(1580)))
        #expect(homeTap.effects == [.performAction(.keyChord(KeyChord(key: .escape)))])

        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1700))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1740))))
        let homeDouble = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1840))))
        #expect(homeDouble.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .h)))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1880))))

        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(2000))))
        let homeHold = engine.handle(.timerFired(.hold, atNs: ms(2280)))
        #expect(homeHold.effects == [.performAction(.os(.missionControl))])
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(2350))))

        // Menu: tap -> Cmd+Tab (after doubleTap window), doubleTap -> Cmd+Shift+Tab, hold (260ms) -> Cmd+Space (Spotlight)
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2380))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2430))))
        let menuTap = engine.handle(.timerFired(.doubleTap, atNs: ms(2660)))
        #expect(menuTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .tab)))])

        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2700))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2740))))
        let menuDouble = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2820))))
        #expect(menuDouble.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .tab))),
        ])
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2850))))

        // Vol+ / Vol-: tap -> Ctrl+Left/Right (Spaces), doubleTap -> Show Desktop / App Expose, hold -> smooth scroll
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(3000))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(3050))))
        let volUpTap = engine.handle(.timerFired(.doubleTap, atNs: ms(3280)))
        #expect(volUpTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftControl], key: .leftArrow)))])

        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(3400))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(3440))))
        let volUpDouble = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(3540))))
        #expect(volUpDouble.effects.contains(.performAction(.os(.showDesktop))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(3580))))

        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(3700))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(3740))))
        let volDownDouble = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(3840))))
        #expect(volDownDouble.effects.contains(.performAction(.os(.appExpose))))
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(3880))))

        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(4000))))
        let volDownHold = engine.handle(.timerFired(.hold, atNs: ms(4200)))
        #expect(volDownHold.effects == [.beginContinuous(.smoothScroll(.down))])
        let volDownUp = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(4500))))
        #expect(volDownUp.effects == [.endContinuous(.smoothScroll(.down))])
    }

    @Test("标签层（.tab）：切标签/关页、后退/前进/页内查找、刷新/新建标签/地址栏与翻页/顶底/平滑滚屏")
    func defaultTabLayerBindings() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        _ = engine.handle(.selectLayer(.tab, atNs: ms(10)))
        #expect(engine.hudSnapshot.activeLayerID == .tab)

        // Back: tap -> Cmd+Shift+[, doubleTap -> Cmd+Shift+], hold -> Cmd+W
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(100))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(140))))
        let backTap = engine.handle(.timerFired(.doubleTap, atNs: ms(370)))
        #expect(backTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .leftBracket)))])

        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(420))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(460))))
        let backDouble = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(540))))
        #expect(backDouble.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .rightBracket)))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(580))))

        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(620))))
        let backHold = engine.handle(.timerFired(.hold, atNs: ms(940)))
        #expect(backHold.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w)))])
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(980))))

        // Home: tap -> Cmd+[, doubleTap -> Cmd+], hold -> Cmd+F (find)
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1020))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1060))))
        let homeTap = engine.handle(.timerFired(.doubleTap, atNs: ms(1290)))
        #expect(homeTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket)))])

        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1340))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1380))))
        let homeDouble = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1460))))
        #expect(homeDouble.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .rightBracket)))))
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1500))))

        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(1540))))
        let homeHold = engine.handle(.timerFired(.hold, atNs: ms(1820)))
        #expect(homeHold.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .f)))])
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(1860))))

        // Menu: tap -> Cmd+R, doubleTap -> Cmd+T, hold -> Cmd+L
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(1900))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(1940))))
        let menuTap = engine.handle(.timerFired(.doubleTap, atNs: ms(2170)))
        #expect(menuTap.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .r)))])

        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2220))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2260))))
        let menuDouble = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2340))))
        #expect(menuDouble.effects.contains(.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .t)))))
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2380))))

        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2420))))
        let menuHold = engine.handle(.timerFired(.hold, atNs: ms(2680)))
        #expect(menuHold.effects == [.performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .l)))])
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2720))))

        // Vol+ tap -> PageUp, doubleTap -> Home, Vol- hold -> smoothScroll(.down)
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(2800))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(2840))))
        let volUpTap = engine.handle(.timerFired(.doubleTap, atNs: ms(3070)))
        #expect(volUpTap.effects == [.performAction(.keyChord(KeyChord(key: .pageUp)))])

        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(3120))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(3160))))
        let volUpDouble = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(3240))))
        #expect(volUpDouble.effects.contains(.performAction(.keyChord(KeyChord(key: .home)))))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(3280))))

        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(3400))))
        let volDownHold = engine.handle(.timerFired(.hold, atNs: ms(3600)))
        #expect(volDownHold.effects == [.beginContinuous(.smoothScroll(.down))])
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(3800))))
    }

    @Test("纯持续按住键 0ms 启动、松手必停")
    func pureContinuousStartsImmediatelyAndStopsOnRelease() {
        L10n.withLanguage(.zhHans) {
            let keymap = Keymap(
                baseLayerID: .base,
                layers: [
                    .base: Layer(id: .base, name: "默认", bindings: [.up: KeyBehavior(hold: .continuous(.movePointer(.up)))]),
                ]
            )
            var engine = KeymoteEngine(keymap: keymap)

            let downOut = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(10))))
            #expect(downOut.effects == [.beginContinuous(.movePointer(.up))])
            #expect(downOut.hud.activeContinuousLabel == "指针↑")

            let upOut = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(400))))
            #expect(upOut.effects == [.endContinuous(.movePointer(.up))])
            #expect(upOut.hud.activeContinuousLabel == nil)
        }
    }

    @Test("默认层十字盘单击发方向键、长按平滑移光标")
    func defaultDPadTapArrowAndHoldPointer() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // Short tap (< 180ms) -> upArrow
        let tapDown = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(100))))
        #expect(tapDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(280))])
        let tapUp = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(160))))
        #expect(tapUp.effects == [.cancelTimer(.hold), .performAction(.keyChord(KeyChord(key: .upArrow)))])

        // Hold (>= 180ms) -> smooth pointer movement until release
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(300))))
        let holdOut = engine.handle(.timerFired(.hold, atNs: ms(480)))
        #expect(holdOut.effects == [.beginContinuous(.movePointer(.left))])
        let releaseOut = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(800))))
        #expect(releaseOut.effects == [.endContinuous(.movePointer(.left))])
    }

    @Test("语音键支持大众默认短按开关（双击 fn）、双击切换麦源与长按说话（按住 fn）")
    func voiceKeySupportsDefaultVoiceModes() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // 1. Short tap (< 220ms) schedules 200ms doubleTap window, then fires fn×2 toggle chord
        let tapDown = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(100))))
        #expect(tapDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(320))])

        let tapUp = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(200))))
        #expect(tapUp.effects == [
            .cancelTimer(.hold),
            .scheduleTimer(.doubleTap, fireAtNs: ms(400)),
        ])

        let tapFire = engine.handle(.timerFired(.doubleTap, atNs: ms(400)))
        #expect(tapFire.effects == [
            .performAction(.voiceToggle(DefaultKeymap.defaultVoiceToggleChord, tapCount: DefaultKeymap.defaultVoiceToggleTapCount)),
        ])

        // 2. Double tap within 200ms fires cycleVoiceMicSource immediately on 2nd down
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(450))))
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(500))))
        let doubleDown = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(600))))
        #expect(doubleDown.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.cycleVoiceMicSource),
        ])
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(640))))

        // 3. Long hold (>= 220ms) enters fn PTT continuous session directly (no doubleTap delay)
        let holdDown = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(800))))
        #expect(holdDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(1020))])

        let holdTick = L10n.withLanguage(.zhHans) {
            engine.handle(.timerFired(.hold, atNs: ms(1020)))
        }
        #expect(holdTick.effects == [
            .beginContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord)),
        ])
        // Pill fallback label stays clean ("语音" / "Voice", never raw left/right modifier chord), while holdChord stays side-neutral
        #expect(holdTick.hud.activeContinuousLabel == "语音")
        L10n.withLanguage(.zhHans) {
            #expect(
                ContinuousAction.voicePushToTalk(KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand])).defaultHUDLabel == "语音"
            )
        }
        L10n.withLanguage(.en) {
            #expect(
                ContinuousAction.voicePushToTalk(KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand])).defaultHUDLabel == "Voice"
            )
        }
        #expect(
            ContinuousAction.holdChord(KeyChord(modifiers: [.leftCommand, .leftShift])).defaultHUDLabel == "⌘⇧"
        )

        let holdUp = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(2200))))
        #expect(holdUp.effects == [
            .endContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord)),
        ])
    }

    @Test("双击消歧与按其他键时立即冲刷挂起单击")
    func doubleTapDisambiguationAndEagerFlush() {
        let quickLayerID = LayerID("quick")
        let keymap = Keymap(
            timing: TimingConfig(holdMs: 300, doubleTapWindowMs: 250),
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "默认",
                    bindings: [
                        .menu: KeyBehavior(
                            tap: .pushTransient(quickLayerID, timeoutMs: 1000),
                            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .w))
                        ),
                        .ok: KeyBehavior(tap: .mouseClick(.left)),
                    ]
                ),
                quickLayerID: Layer(
                    id: quickLayerID,
                    name: "快捷",
                    bindings: [
                        .ok: KeyBehavior(tap: .mouseClick(.right)),
                    ]
                ),
            ]
        )

        // A. Second tap within window fires doubleTap immediately on 2nd down
        var engineA = KeymoteEngine(keymap: keymap)
        _ = engineA.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(10))))
        let up1 = engineA.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(60))))
        #expect(up1.effects == [.scheduleTimer(.doubleTap, fireAtNs: ms(310))])

        let down2 = engineA.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(200))))
        #expect(down2.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w))),
        ])
        let up2 = engineA.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(240))))
        #expect(up2.effects.isEmpty)

        // B. Pressing another key within window flushes pending tap (pushTransient) BEFORE resolving new key
        var engineB = KeymoteEngine(keymap: keymap)
        _ = engineB.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(10))))
        _ = engineB.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(60))))

        let otherDown = engineB.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(120))))
        #expect(otherDown.effects.contains(.cancelTimer(.doubleTap)))
        #expect(otherDown.effects.contains(.performAction(.mouseClick(.right))))
        #expect(otherDown.hud.activeLayerID == .base)
    }

    @Test("按住连发（fireOnDown=true）首拍立即触发并按间隔连发")
    func repeatHoldFiresOnDownThenRepeats() {
        L10n.withLanguage(.zhHans) {
            let keymap = Keymap(
                timing: TimingConfig(repeatDelayMs: 200, repeatIntervalMs: 50),
                baseLayerID: .base,
                layers: [
                    .base: Layer(
                        id: .base,
                        name: "默认",
                        bindings: [
                            .volUp: KeyBehavior(hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true)),
                        ]
                    ),
                ]
            )

            var engine = KeymoteEngine(keymap: keymap)
            let downOut = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(100))))
            #expect(downOut.effects == [
                .performAction(.mediaKey(.volumeUp)),
                .scheduleTimer(.repeat, fireAtNs: ms(300)),
            ])
            // First fire-on-down press should not flash the continuous HUD pill until repeat actually starts
            #expect(downOut.hud.activeContinuousLabel == nil)
            #expect(downOut.hud.keySummaries[.volUp]?.tapLabel == "音量+")
            #expect(downOut.hud.keySummaries[.volUp]?.holdLabel == "音量+")
            #expect(downOut.hud.keySummaries[.volUp]?.holdMode == .repeat)

            let tick1 = engine.handle(.timerFired(.repeat, atNs: ms(300)))
            #expect(tick1.effects == [
                .performAction(.mediaKey(.volumeUp)),
                .scheduleTimer(.repeat, fireAtNs: ms(350)),
            ])
            #expect(tick1.hud.activeContinuousLabel == "音量+")

            let upOut = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(330))))
            #expect(upOut.effects == [.cancelTimer(.repeat)])
            #expect(upOut.hud.activeContinuousLabel == nil)
        }
    }

    @Test("各层完全独立（不向下穿透），且进入应用为一次性自动切层：命中切换、未命中维持原层、再进重新触发")
    func independentLayersNoFallthroughAndOneShotAppSwitching() {
        let browserLayer = LayerID("browser")
        let windowLayer = LayerID("window")

        let keymap = Keymap(
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "默认",
                    bindings: [
                        .ok: KeyBehavior(tap: .mouseClick(.left)),
                        .menu: KeyBehavior(tap: .toggleLayer(windowLayer)),
                    ]
                ),
                browserLayer: Layer(
                    id: browserLayer,
                    name: "浏览器",
                    bindings: [
                        .back: KeyBehavior(tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket))),
                        .menu: KeyBehavior(tap: .toggleLayer(windowLayer)),
                    ]
                ),
                windowLayer: Layer(
                    id: windowLayer,
                    name: "窗口",
                    bindings: [
                        .left: KeyBehavior(tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .tab))),
                        .menu: KeyBehavior(tap: .toggleLayer(windowLayer)),
                    ]
                ),
            ],
            appRules: [
                AppLayerRule(bundleIDs: ["com.apple.Safari"], layerID: browserLayer),
            ]
        )

        var engine = KeymoteEngine(keymap: keymap)

        // Switch to Safari -> Browser layer activates; `.ok` is NOT bound in Browser -> does nothing
        let safari = engine.handle(.frontmostAppChanged(bundleID: "com.apple.Safari", atNs: ms(10)))
        #expect(safari.hud.activeLayerID == browserLayer)
        #expect(safari.hud.source == .regular)
        #expect(safari.hud.source.badgeText == nil)

        let okInBrowser = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(20))))
        #expect(okInBrowser.effects.isEmpty)

        // Manually switch to Window layer while staying in Safari -> stays on Window layer
        let manualOut = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(30))))
        #expect(manualOut.hud.activeLayerID == windowLayer)
        #expect(manualOut.hud.source == .regular)
        #expect(manualOut.hud.source.badgeText == nil)

        // Redundant activation of the SAME app (e.g., dismissing Keymote menu bar) preserves temporary switch
        let sameApp = engine.handle(.frontmostAppChanged(bundleID: "com.apple.Safari", atNs: ms(35)))
        #expect(sameApp.hud.activeLayerID == windowLayer)
        #expect(sameApp.hud.source == .regular)

        // Switching to a different unmatched app (Ghostty) keeps the currently selected layer (Window)
        let switchApp = engine.handle(.frontmostAppChanged(bundleID: "com.mitchellh.ghostty", atNs: ms(40)))
        #expect(switchApp.hud.activeLayerID == windowLayer)

        // Re-entering Safari triggers Browser layer again (one-shot per app entry)
        let backToSafari = engine.handle(.frontmostAppChanged(bundleID: "com.apple.Safari", atNs: ms(50)))
        #expect(backToSafari.hud.activeLayerID == browserLayer)
        #expect(backToSafari.hud.source == .regular)
    }

    @Test("默认预设内置主流浏览器（标签层）与主流影音应用（含 Apple Music，影音层）一次性自动切层，未命中维持原选中层")
    func defaultPresetOneShotAppRulesForBrowsersAndMedia() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        #expect(engine.hudSnapshot.activeLayerID == .window)

        // 1. Entering Chrome automatically enters Tab layer
        let inChrome = engine.handle(.frontmostAppChanged(bundleID: "com.google.Chrome", atNs: ms(10)))
        #expect(inChrome.hud.activeLayerID == .tab)
        #expect(inChrome.hud.source == .regular)

        // 2. Inside Chrome, user taps Power -> switches to Media (e.g. watching web video) and stays there
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(20))))
        let chromeToMedia = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(60))))
        #expect(chromeToMedia.hud.activeLayerID == .media)
        #expect(chromeToMedia.hud.source == .regular)

        // Re-activating Chrome itself does not clobber the user's selected layer
        let stillChrome = engine.handle(.frontmostAppChanged(bundleID: "com.google.Chrome", atNs: ms(80)))
        #expect(stillChrome.hud.activeLayerID == .media)

        // 3. Switching to Finder (unmatched) preserves the currently selected layer (Media)
        let inFinderAfterMedia = engine.handle(.frontmostAppChanged(bundleID: "com.apple.finder", atNs: ms(90)))
        #expect(inFinderAfterMedia.hud.activeLayerID == .media)

        // 4. Re-entering Chrome re-triggers Tab layer automatically
        let backToChrome = engine.handle(.frontmostAppChanged(bundleID: "com.google.Chrome", atNs: ms(100)))
        #expect(backToChrome.hud.activeLayerID == .tab)

        // 5. Switching to Apple Music enters Media layer via built-in media rule
        let inMusic = engine.handle(.frontmostAppChanged(bundleID: "com.apple.Music", atNs: ms(120)))
        #expect(inMusic.hud.activeLayerID == .media)

        // 6. Inside Apple Music, user taps Power -> switches to Window layer
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(140))))
        let musicToWindow = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(180))))
        #expect(musicToWindow.hud.activeLayerID == .window)

        // 7. Switching to Finder (unmatched) preserves Window layer
        let inFinder = engine.handle(.frontmostAppChanged(bundleID: "com.apple.finder", atNs: ms(250)))
        #expect(inFinder.hud.activeLayerID == .window)

        // 8. Re-entering Apple Music re-triggers Media layer automatically
        let backToMusic = engine.handle(.frontmostAppChanged(bundleID: "com.apple.Music", atNs: ms(300)))
        #expect(backToMusic.hud.activeLayerID == .media)
    }

    @Test("临时层栈（&osl / Leader）延迟弹出前缀提示且按未绑定键自动取消")
    func transientLeaderStackPrefixHintAndUnboundDismiss() {
        let l1 = LayerID("leader_root")
        let l2 = LayerID("leader_sub")

        let keymap = Keymap(
            timing: TimingConfig(transientTimeoutMs: 1200, prefixHintDelayMs: 180),
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "默认",
                    bindings: [.menu: KeyBehavior(tap: .pushTransient(l1))]
                ),
                l1: Layer(
                    id: l1,
                    name: "快捷",
                    bindings: [.right: KeyBehavior(tap: .pushTransient(l2))]
                ),
                l2: Layer(
                    id: l2,
                    name: "窗口尺寸",
                    bindings: [.ok: KeyBehavior(tap: .mouseClick(.right))]
                ),
            ]
        )

        var engine = KeymoteEngine(keymap: keymap)

        let push1 = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(100))))
        #expect(push1.hud.activeLayerID == l1)
        #expect(!push1.hud.showOverview)
        #expect(push1.effects.contains(.scheduleTimer(.prefixHint, fireAtNs: ms(280))))

        let showHint = engine.handle(.timerFired(.prefixHint, atNs: ms(280)))
        #expect(showHint.hud.showOverview)
        #expect(!showHint.hud.isOverviewInteractive)

        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(300))))
        let push2 = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(320))))
        #expect(push2.hud.activeLayerID == l2)
        #expect(push2.hud.source == .transient(depth: 2))
        L10n.withLanguage(.zhHans) {
            #expect(push2.hud.source.badgeText == "前缀×2")
        }
        L10n.withLanguage(.en) {
            #expect(push2.hud.source.badgeText == "Prefix ×2")
        }
        #expect(push2.hud.showOverview)

        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(340))))
        let dismiss = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(360))))
        #expect(dismiss.hud.activeLayerID == .base)
        #expect(!dismiss.hud.showOverview)
        #expect(dismiss.effects.contains(.cancelTimer(.prefixHint)))
        #expect(dismiss.effects.contains(.cancelTimer(.transientTimeout)))
    }

    @Test("蓝牙断连自动结束持续按住态（防卡键）")
    func disconnectEndsContinuousHold() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(100))))
        _ = engine.handle(.timerFired(.hold, atNs: ms(320)))

        let disconnect = engine.handle(.deviceDisconnected(atNs: ms(800)))
        #expect(disconnect.effects == [
            .endContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord)),
        ])
        #expect(disconnect.hud.pressedKey == nil)
        #expect(disconnect.hud.activeContinuousLabel == nil)
    }

    @Test("交互工具（Tool）接管物理按键并吞掉入口键释放，关闭后恢复正常层")
    func toolInterceptsKeyEdgesUntilClosed() {
        let keymap = Keymap(
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "默认",
                    bindings: [.home: KeyBehavior(tap: .openTool(.gridPointer))]
                ),
            ]
        )

        var engine = KeymoteEngine(keymap: keymap)
        let openOut = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(10))))
        #expect(openOut.effects == [.openTool(.gridPointer), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_010))])
        #expect(openOut.hud.activeToolID == .gridPointer)

        // Release of the entry key itself must NOT leak into the tool
        let entryUp = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(30))))
        #expect(entryUp.effects.isEmpty)

        let edge = PhysicalKeyEdge(key: .up, kind: .down, timestampNs: ms(50))
        let fwdOut = engine.handle(.keyEdge(edge))
        #expect(fwdOut.effects == [.forwardToTool(toolID: .gridPointer, edge: edge), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_050))])

        let closeOut = engine.handle(.closeTool(atNs: ms(100)))
        #expect(closeOut.effects == [.closeTool(.gridPointer), .cancelTimer(.overlayIdle)])
        #expect(closeOut.hud.activeToolID == nil)
    }

    @Test("全层 TV 键单击打开虚拟键盘、双击打开工具盘、长按 220ms 打开应用切换并吞掉松手，断连自动关闭工具")
    func defaultTVTapOpensVirtualKeyboardDoubleTapOpensPaletteAndHoldOpensAppSwitcher() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        let tvDown = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(100))))
        #expect(tvDown.effects == [.scheduleTimer(.hold, fireAtNs: ms(320))])
        #expect(tvDown.hud.activeToolID == nil)

        // Short release schedules 200ms doubleTap window; firing opens Virtual Keyboard
        let tvUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(150))))
        #expect(tvUp.effects == [.cancelTimer(.hold), .scheduleTimer(.doubleTap, fireAtNs: ms(350))])
        let tvTap = engine.handle(.timerFired(.doubleTap, atNs: ms(350)))
        #expect(tvTap.effects == [.openTool(.virtualKeyboard), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_350))])
        #expect(tvTap.hud.activeToolID == .virtualKeyboard)

        // Subsequent key edges forward directly to Virtual Keyboard & refresh 30s idle timer
        let arrowEdge = PhysicalKeyEdge(key: .right, kind: .down, timestampNs: ms(400))
        let fwd = engine.handle(.keyEdge(arrowEdge))
        #expect(fwd.effects == [.forwardToTool(toolID: .virtualKeyboard, edge: arrowEdge), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_400))])

        // Disconnect closes active tool automatically to prevent stuck timers/modifiers
        let disc = engine.handle(.deviceDisconnected(atNs: ms(500)))
        #expect(disc.effects == [.closeTool(.virtualKeyboard), .cancelTimer(.overlayIdle)])
        #expect(disc.hud.activeToolID == nil)

        // Double-tap TV opens Tool Palette immediately on second press & swallows second release
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(550))))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(580))))
        let tvDouble = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(640))))
        #expect(tvDouble.effects == [.cancelTimer(.doubleTap), .openTool(.toolPalette), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_640))])
        #expect(tvDouble.hud.activeToolID == .toolPalette)
        let tvDoubleUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(660))))
        #expect(tvDoubleUp.effects.isEmpty)
        _ = engine.handle(.closeTool(atNs: ms(680)))

        // Hold TV (>= 220ms) on Tab layer opens App Switcher & swallows release
        _ = engine.handle(.selectLayer(.tab, atNs: ms(700)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(750))))
        let tvHold = engine.handle(.timerFired(.hold, atNs: ms(970)))
        #expect(tvHold.effects == [.openTool(.appSwitcher), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_970))])
        #expect(tvHold.hud.activeToolID == .appSwitcher)
        let tvHoldUp = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(1010))))
        #expect(tvHoldUp.effects.isEmpty)
    }

    @Test("电源键在默认 3 层（窗口→标签→影音）下松手即切零双击延迟，支持 appRules 下停留同应用切到底座层及逆向循环")
    func powerTapCyclesDefaultThreeLayersImmediatelyAndOverridesWithinApp() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        #expect(engine.hudSnapshot.activeLayerID == .window)
        #expect(engine.hudSnapshot.availableLayers.map(\.id) == [.window, .tab, .media])

        // 1. Default 3-layer preset: Power tap fires immediately on release (no 230ms doubleTap wait)
        L10n.withLanguage(.zhHans) {
            let down1 = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(100))))
            #expect(down1.effects == [.scheduleTimer(.hold, fireAtNs: ms(360))])
            let toTab = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(150))))
            #expect(toTab.effects == [.cancelTimer(.hold)])
            #expect(toTab.hud.activeLayerID == .tab)
            #expect(toTab.hud.activeLayerName == "标签")
            #expect(toTab.hud.source == .regular)

            _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(220))))
            let toMedia = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(260))))
            #expect(toMedia.hud.activeLayerID == .media)
            #expect(toMedia.hud.activeLayerName == "影音")
            #expect(toMedia.hud.source == .regular)
        }

        // Single tap on Media wraps straight back to Window (baseLayer)
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(320))))
        let backToWindow = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(360))))
        #expect(backToWindow.effects == [.cancelTimer(.hold)])
        #expect(backToWindow.hud.activeLayerID == .window)
        #expect(backToWindow.hud.source == .regular)

        // 2. With built-in Safari -> tab rule, cycling inside Safari reaches Media and Window without snapping back
        var appEngine = KeymoteEngine(keymap: DefaultKeymap.make())

        let inSafari = appEngine.handle(.frontmostAppChanged(bundleID: "com.apple.Safari", atNs: ms(10)))
        #expect(inSafari.hud.activeLayerID == .tab)
        #expect(inSafari.hud.source == .regular)

        _ = appEngine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(50))))
        let safariToMedia = appEngine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(90))))
        #expect(safariToMedia.hud.activeLayerID == .media)
        #expect(safariToMedia.hud.source == .regular)

        _ = appEngine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(150))))
        let safariToWindow = appEngine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(190))))
        #expect(safariToWindow.hud.activeLayerID == .window)
        #expect(safariToWindow.hud.source == .regular)

        // Cycling back onto Tab completes the 3-layer cycle
        _ = appEngine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(250))))
        let safariBackTab = appEngine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(290))))
        #expect(safariBackTab.hud.activeLayerID == .tab)
        #expect(safariBackTab.hud.source == .regular)

        // 3. Custom 3-layer config still supports both forward (+1) and reverse (-1) cycleLayer
        let l2 = LayerID("custom2")
        let l3 = LayerID("custom3")
        let cycleBoth = KeyBehavior(
            tap: .cycleLayer(step: 1),
            doubleTap: .cycleLayer(step: -1)
        )
        let multiKeymap = Keymap(
            baseLayerID: .base,
            layerOrder: [.base, l2, l3],
            layers: [
                .base: Layer(id: .base, name: "默认", bindings: [.power: cycleBoth]),
                l2: Layer(id: l2, name: "层 2", bindings: [.power: cycleBoth]),
                l3: Layer(id: l3, name: "层 3", bindings: [.power: cycleBoth]),
            ]
        )
        var multi = KeymoteEngine(keymap: multiKeymap)
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(100))))
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(140))))
        let m2 = multi.handle(.timerFired(.doubleTap, atNs: ms(370)))
        #expect(m2.hud.activeLayerID == l2)

        // Double tap from l2 -> reverse to Base; double tap from Base -> reverse wraps to l3
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(500))))
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(540))))
        let revBase = multi.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(640))))
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(680))))
        #expect(revBase.hud.activeLayerID == .base)

        _ = multi.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(800))))
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(840))))
        let revL3 = multi.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(940))))
        _ = multi.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(980))))
        #expect(revL3.hud.activeLayerID == l3)
    }

    @Test("影音层（.media）：0ms 系统音量与快退快进连发、播停/全屏/退全屏、静音/字幕与平滑滚屏")
    func mediaLayerBindingsAndZeroLagRepeat() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        _ = engine.handle(.selectLayer(.media, atNs: ms(10)))
        #expect(engine.hudSnapshot.activeLayerID == .media)

        // Vol+ / Vol- fire system volume at 0ms on keyDown and repeat on hold
        let volUpDown = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(100))))
        #expect(volUpDown.effects == [
            .performAction(.mediaKey(.volumeUp)),
            .scheduleTimer(.repeat, fireAtNs: ms(340)),
        ])
        #expect(volUpDown.hud.activeContinuousLabel == nil)
        let volUpRep = L10n.withLanguage(.zhHans) {
            engine.handle(.timerFired(.repeat, atNs: ms(340)))
        }
        #expect(volUpRep.effects == [
            .performAction(.mediaKey(.volumeUp)),
            .scheduleTimer(.repeat, fireAtNs: ms(420)),
        ])
        #expect(volUpRep.hud.activeContinuousLabel == "音量+")
        let volUpRel = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: ms(450))))
        #expect(volUpRel.effects == [.cancelTimer(.repeat)])

        // Left / Right fire arrow seek at 0ms on keyDown and repeat on hold
        let rightDown = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(500))))
        #expect(rightDown.effects == [
            .performAction(.keyChord(KeyChord(key: .rightArrow))),
            .scheduleTimer(.repeat, fireAtNs: ms(740)),
        ])
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(560))))

        // Up / Down: short tap -> arrow, hold >= 180ms -> smoothScroll
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(700))))
        let downHold = engine.handle(.timerFired(.hold, atNs: ms(880)))
        #expect(downHold.effects == [.beginContinuous(.smoothScroll(.down))])
        let downRel = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(980))))
        #expect(downRel.effects == [.endContinuous(.smoothScroll(.down))])

        // OK: tap -> Space (after doubleTap window), doubleTap -> F, hold -> Grid Pointer
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1100))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1150))))
        let okTap = engine.handle(.timerFired(.doubleTap, atNs: ms(1380)))
        #expect(okTap.effects == [.performAction(.keyChord(KeyChord(key: .space)))])

        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1500))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1540))))
        let okDouble = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1640))))
        #expect(okDouble.effects == [.cancelTimer(.doubleTap), .performAction(.keyChord(KeyChord(key: .f)))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1680))))

        // Back: tap -> Esc, doubleTap -> Cmd+[, hold -> Cmd+W
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(1800))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(1850))))
        let backTap = engine.handle(.timerFired(.doubleTap, atNs: ms(2080)))
        #expect(backTap.effects == [.performAction(.keyChord(KeyChord(key: .escape)))])

        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(2200))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(2240))))
        let backDouble = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(2340))))
        #expect(backDouble.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket))),
        ])
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(2380))))

        // Home: tap -> M, doubleTap -> C, hold -> system mute
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(2500))))
        let homeHold = engine.handle(.timerFired(.hold, atNs: ms(2760)))
        #expect(homeHold.effects == [.performAction(.mediaKey(.mute))])
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(2820))))

        // Global anchors: TV tap opens Virtual Keyboard, doubleTap opens Tool Palette, hold opens App Switcher
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(3000))))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(3040))))
        let tvOpen = engine.handle(.timerFired(.doubleTap, atNs: ms(3240)))
        #expect(tvOpen.effects == [.openTool(.virtualKeyboard), .scheduleTimer(.overlayIdle, fireAtNs: ms(33_240))])
    }

    @Test("总览全量接管：支持十字盘/音±浏览层与工具、↑↓跳组、OK 切层或启动工具、返回/电源关闭不漏键")
    func powerHoldOverviewFullTakeoverBrowsesLayersAndTools() {
        L10n.withLanguage(.zhHans) {
            var engine = KeymoteEngine(keymap: DefaultKeymap.make())
            #expect(!engine.hudSnapshot.showOverview)
            #expect(engine.hudSnapshot.availableTools.map(\.id) == [.gridPointer, .virtualKeyboard, .toolPalette, .appSwitcher])

            // 1. Long press Power -> enters interactive Overview takeover on active layer (.window)
            let downOut = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(100))))
            #expect(downOut.effects == [.scheduleTimer(.hold, fireAtNs: ms(360))])
            #expect(!downOut.hud.showOverview)

            let holdOn = engine.handle(.timerFired(.hold, atNs: ms(360)))
            #expect(holdOn.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(30_360))])
            #expect(holdOn.hud.showOverview)
            #expect(holdOn.hud.isOverviewInteractive)
            #expect(holdOn.hud.overviewTarget == .layer(.window))
            #expect(holdOn.hud.activeLayerID == .window)
            #expect(holdOn.hud.keySummaries[.power]?.tapLabel == "下一层")
            #expect(holdOn.hud.keySummaries[.power]?.doubleTapLabel == nil)
            #expect(holdOn.hud.keySummaries[.power]?.doubleTapMs == nil)
            #expect(holdOn.hud.keySummaries[.power]?.holdLabel == "总览")
            #expect(holdOn.hud.keySummaries[.power]?.holdMs == 260)
            #expect(holdOn.hud.keySummaries[.back]?.tapLabel == "⌘`")
            #expect(holdOn.hud.keySummaries[.back]?.doubleTapLabel == "应用启动台")
            #expect(holdOn.hud.keySummaries[.back]?.doubleTapMs == 230)
            #expect(holdOn.hud.keySummaries[.back]?.holdLabel == "⌘Q")
            #expect(holdOn.hud.keySummaries[.back]?.holdMs == 420)
            #expect(holdOn.hud.keySummaries[.home]?.tapLabel == "Esc")
            #expect(holdOn.hud.keySummaries[.home]?.doubleTapLabel == "⌘H")
            #expect(holdOn.hud.keySummaries[.menu]?.tapLabel == "⌘⇥")
            #expect(holdOn.hud.keySummaries[.menu]?.doubleTapLabel == "⌘⇧⇥")
            #expect(holdOn.hud.keySummaries[.menu]?.doubleTapMs == 230)
            #expect(holdOn.hud.keySummaries[.menu]?.holdLabel == "⌘Space")
            #expect(holdOn.hud.keySummaries[.menu]?.holdMs == 260)
            #expect(holdOn.hud.keySummaries[.voice]?.doubleTapMs == 200)
            #expect(holdOn.hud.keySummaries[.voice]?.holdMs == 220)
            #expect(holdOn.hud.keySummaries[.tv]?.tapLabel == "虚拟键盘")
            #expect(holdOn.hud.keySummaries[.tv]?.doubleTapLabel == "工具盘")
            #expect(holdOn.hud.keySummaries[.tv]?.doubleTapMs == 200)
            #expect(holdOn.hud.keySummaries[.tv]?.holdLabel == "应用切换")
            #expect(holdOn.hud.keySummaries[.tv]?.holdMs == 220)

            // Release Power -> swallowed, Overview stays open
            let upOn = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(500))))
            #expect(upOn.effects.isEmpty)
            #expect(upOn.hud.showOverview)

            // 2. Non-navigation keys (e.g. Home / Voice / TV) are intercepted with zero OS effects (only refreshes idle timer)
            let strayHome = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(600))))
            #expect(strayHome.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(30_600))])
            #expect(strayHome.hud.pressedKey == .home)
            _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(640))))

            // 3. Right / Vol- cycles through layers -> tools (Window -> Tab -> Media -> GridPointer -> VirtualKeyboard -> AppSwitcher)
            let toTab = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(660))))
            #expect(toTab.hud.overviewTarget == .layer(.tab))
            #expect(toTab.hud.activeLayerID == .window) // Previewing does not alter underlying layer until OK
            #expect(toTab.hud.keySummaries[.back]?.tapLabel == "⌘⇧[")
            #expect(toTab.hud.keySummaries[.back]?.doubleTapLabel == "⌘⇧]")
            #expect(toTab.hud.keySummaries[.back]?.holdLabel == "⌘W")
            #expect(toTab.hud.keySummaries[.back]?.holdMs == 320)
            #expect(toTab.hud.keySummaries[.home]?.tapLabel == "⌘[")
            #expect(toTab.hud.keySummaries[.menu]?.tapLabel == "⌘R")
            #expect(toTab.hud.keySummaries[.menu]?.doubleTapLabel == "⌘T")
            #expect(toTab.hud.keySummaries[.menu]?.holdLabel == "⌘L")
            #expect(toTab.hud.keySummaries[.menu]?.holdMs == 260)
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(680))))

            let toMedia = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(700))))
            #expect(toMedia.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(30_700))])
            #expect(toMedia.hud.overviewTarget == .layer(.media))
            #expect(toMedia.hud.activeLayerID == .window)
            #expect(toMedia.hud.keySummaries[.volUp]?.tapLabel == "音量+")
            #expect(toMedia.hud.keySummaries[.volUp]?.holdMode == .repeat)
            #expect(toMedia.hud.keySummaries[.volUp]?.holdMs == 240)
            #expect(toMedia.hud.keySummaries[.left]?.tapLabel == "←")
            #expect(toMedia.hud.keySummaries[.ok]?.tapLabel == "Space")
            #expect(toMedia.hud.keySummaries[.ok]?.doubleTapLabel == "F")
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(730))))

            let toGrid = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(800))))
            #expect(toGrid.hud.overviewTarget == .tool(.gridPointer))
            #expect(toGrid.hud.keySummaries[.ok]?.tapLabel == "点击中心")
            #expect(toGrid.hud.keySummaries[.ok]?.holdLabel == "退出工具")
            #expect(toGrid.hud.keySummaries[.ok]?.holdMs == 240)
            _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .up, timestampNs: ms(830))))

            // TV entry + Overview tool pages reflect side-neutral modifier labels, ms thresholds, and Power/Voice fallbacks
            let toVK = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(900))))
            #expect(toVK.hud.overviewTarget == .tool(.virtualKeyboard))
            #expect(toVK.hud.keySummaries[.tv]?.tapLabel == "退出键盘")
            #expect(toVK.hud.keySummaries[.tv]?.holdLabel == "移位(下上左右)")
            #expect(toVK.hud.keySummaries[.tv]?.holdMs == 240)
            #expect(toVK.hud.keySummaries[.back]?.tapLabel == "退格 ⌫")
            #expect(toVK.hud.keySummaries[.back]?.holdLabel == "⌥(单/锁)")
            #expect(toVK.hud.keySummaries[.back]?.holdMs == 220)
            #expect(toVK.hud.keySummaries[.home]?.holdLabel == "⌘(单/锁)")
            #expect(toVK.hud.keySummaries[.volUp]?.holdLabel == "⇧(单/锁)")
            #expect(toVK.hud.keySummaries[.volDown]?.holdLabel == "⌃(单/锁)")
            #expect(toVK.hud.keySummaries[.menu]?.holdLabel == "切换中英")
            #expect(toVK.hud.keySummaries[.power]?.holdLabel == "总览")
            #expect(toVK.hud.keySummaries[.voice]?.tapLabel == "双击fn")
            #expect(toVK.hud.keySummaries[.voice]?.doubleTapLabel == "切换麦源")
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(930))))

            // 4. Up/Down jumps from Tool group back to active layer, and back to Tool group
            let jumpBackToLayer = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(1100))))
            #expect(jumpBackToLayer.hud.overviewTarget == .layer(.window))
            _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(1130))))

            let jumpToTools = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(1200))))
            #expect(jumpToTools.hud.overviewTarget == .tool(.gridPointer))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(1230))))

            // 5. Back dismisses Overview without changing active layer, cancels idle timer, and swallows Back release
            let backClose = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(1300))))
            #expect(backClose.effects == [.cancelTimer(.overlayIdle)])
            #expect(!backClose.hud.showOverview)
            #expect(backClose.hud.activeLayerID == .window)
            let backUp = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(1340))))
            #expect(backUp.effects.isEmpty)

            // 6. Reopen Overview -> browse right twice to Media -> press OK -> switches to Media & closes Overview
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(1500))))
            _ = engine.handle(.timerFired(.hold, atNs: ms(1760)))
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(1800))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(1830))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(1850))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(1870))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(1890))))
            let confirmLayer = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(1920))))
            #expect(confirmLayer.effects == [.cancelTimer(.overlayIdle)])
            #expect(!confirmLayer.hud.showOverview)
            #expect(confirmLayer.hud.activeLayerID == .media)
            #expect(confirmLayer.hud.source == .regular)
            #expect(confirmLayer.hud.source.badgeText == nil)
            let okLayerUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(1960))))
            #expect(okLayerUp.effects.isEmpty)

            // 7. Reopen Overview -> jump to Tools -> navigate to VirtualKeyboard -> press OK -> launches VirtualKeyboard directly
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(2100))))
            _ = engine.handle(.timerFired(.hold, atNs: ms(2360)))
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(2400))))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(2450))))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(2480))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(2520))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(2550))))
            let launchTool = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(2600))))
            #expect(launchTool.effects == [.openTool(.virtualKeyboard), .scheduleTimer(.overlayIdle, fireAtNs: ms(32_600))])
            #expect(!launchTool.hud.showOverview)
            #expect(launchTool.hud.activeToolID == .virtualKeyboard)
            // Releasing OK must NOT leak into the newly opened VirtualKeyboard tool
            let okToolUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(2640))))
            #expect(okToolUp.effects.isEmpty)

            // 8. Menu inside Overview closes Overview and emits .openSettings for the highlighted Layer or Tool without mutating activeLayerID
            _ = engine.handle(.closeTool(atNs: ms(2700)))
            _ = engine.handle(.performEngineAction(.toggleOverview, atNs: ms(2750)))
            // Active layer is .media; navigate right -> .gridPointer tool -> left -> .media -> left -> .tab layer
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(2800))))
            _ = engine.handle(.keyEdge(.init(key: .left, kind: .up, timestampNs: ms(2820))))
            let editLayer = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(2850))))
            #expect(editLayer.effects == [.openSettings(.layer(.tab)), .cancelTimer(.overlayIdle)])
            #expect(!editLayer.hud.showOverview)
            #expect(editLayer.hud.activeLayerID == .media)
            let editLayerUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(2890))))
            #expect(editLayerUp.effects.isEmpty)

            // Reopen Overview -> jump to Tools -> navigate to ToolPalette -> Menu opens Settings directly on ToolPalette
            _ = engine.handle(.performEngineAction(.toggleOverview, atNs: ms(2950)))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(3000))))
            _ = engine.handle(.keyEdge(.init(key: .down, kind: .up, timestampNs: ms(3020))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(3050))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(3070))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(3100))))
            _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(3120))))
            let editTool = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(3160))))
            #expect(editTool.effects == [.openSettings(.tool(.toolPalette)), .cancelTimer(.overlayIdle)])
            #expect(!editTool.hud.showOverview)
            #expect(editTool.hud.activeToolID == nil)
            let editToolUp = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(3200))))
            #expect(editToolUp.effects.isEmpty)
        }
    }

    @Test("跨层与工具内电源/语音一致行为（影音层与工具内语音正常生效，工具内电源松手即切层或直达工具总览）")
    func sharedPowerAndVoiceAcrossLayersAndTools() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // 1. Media layer carries Voice tap, doubleTap & PTT hold identically to Base
        _ = engine.handle(.selectLayer(.media, atNs: ms(10)))
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(50))))
        let mediaVoiceUp = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(120))))
        #expect(mediaVoiceUp.effects == [
            .cancelTimer(.hold),
            .scheduleTimer(.doubleTap, fireAtNs: ms(320)),
        ])
        let mediaVoiceTap = engine.handle(.timerFired(.doubleTap, atNs: ms(320)))
        #expect(mediaVoiceTap.effects == [
            .performAction(.voiceToggle(DefaultKeymap.defaultVoiceToggleChord, tapCount: DefaultKeymap.defaultVoiceToggleTapCount)),
        ])

        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(400))))
        let mediaVoiceHold = engine.handle(.timerFired(.hold, atNs: ms(620)))
        #expect(mediaVoiceHold.effects == [.beginContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord))])
        let mediaVoiceRel = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(850))))
        #expect(mediaVoiceRel.effects == [.endContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord))])

        // 2. Inside Virtual Keyboard: Voice tap & doubleTap mic-switch work WITHOUT closing the tool
        _ = engine.handle(.selectLayer(.window, atNs: ms(900)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(950))))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(990))))
        _ = engine.handle(.timerFired(.doubleTap, atNs: ms(1190)))
        #expect(engine.activeToolID == .virtualKeyboard)

        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(1250))))
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(1300))))
        let vkVoiceDouble = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(1380))))
        #expect(vkVoiceDouble.effects == [
            .cancelTimer(.doubleTap),
            .performAction(.cycleVoiceMicSource),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(31_380)),
        ])
        #expect(vkVoiceDouble.hud.activeToolID == .virtualKeyboard)
        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(1420))))

        // 3. Inside Virtual Keyboard: Power hold closes tool and opens Overview right on VirtualKeyboard tab (resets 30s idle)
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(1500))))
        let vkPowerHold = engine.handle(.timerFired(.hold, atNs: ms(1760)))
        #expect(vkPowerHold.effects == [.closeTool(.virtualKeyboard), .scheduleTimer(.overlayIdle, fireAtNs: ms(31_760))])
        #expect(vkPowerHold.hud.activeToolID == nil)
        #expect(vkPowerHold.hud.showOverview)
        #expect(vkPowerHold.hud.overviewTarget == .tool(.virtualKeyboard))
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(1820))))

        // 4. Inside Grid Pointer: Power tap closes tool and switches straight to Tab (next layer after Window) on release
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(1900))))
        _ = engine.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: ms(1940))))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(2000))))
        _ = engine.handle(.timerFired(.hold, atNs: ms(2240)))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(2300))))
        #expect(engine.activeToolID == .gridPointer)

        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(2400))))
        let gridPowerTap = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(2460))))
        #expect(gridPowerTap.effects == [.cancelTimer(.hold), .closeTool(.gridPointer), .cancelTimer(.overlayIdle)])
        #expect(gridPowerTap.hud.activeToolID == nil)
        #expect(gridPowerTap.hud.activeLayerID == .tab)
    }

    @Test("总览 / 网格指针 / 虚拟键盘统一 30 秒无操作自动退出，按键续期且按住语音不误退")
    func unifiedThirtySecondOverlayIdleAutoDismiss() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())
        #expect(engine.keymap.timing.overlayIdleTimeoutMs == 30_000)

        // 1. Overview: opens -> 30s timer -> key press refreshes 30s -> idle timeout dismisses cleanly
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(100))))
        let ovOpen = engine.handle(.timerFired(.hold, atNs: ms(360)))
        #expect(ovOpen.hud.showOverview)
        #expect(ovOpen.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(30_360))])
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: ms(420))))

        let ovNav = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(10_000))))
        #expect(ovNav.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(40_000))])
        _ = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(10_040))))

        let ovIdle = engine.handle(.timerFired(.overlayIdle, atNs: ms(40_000)))
        #expect(ovIdle.effects.isEmpty)
        #expect(!ovIdle.hud.showOverview)

        // 2. Grid Pointer: opens via OK hold -> D-pad refreshes 30s -> idle timeout emits .closeTool(.gridPointer)
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(50_000))))
        let gpOpen = engine.handle(.timerFired(.hold, atNs: ms(50_240)))
        #expect(gpOpen.effects == [.openTool(.gridPointer), .scheduleTimer(.overlayIdle, fireAtNs: ms(80_240))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(50_280))))

        let gpStep = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: ms(60_000))))
        #expect(gpStep.effects == [
            .forwardToTool(toolID: .gridPointer, edge: .init(key: .up, kind: .down, timestampNs: ms(60_000))),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(90_000)),
        ])
        _ = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: ms(60_040))))

        let gpIdle = engine.handle(.timerFired(.overlayIdle, atNs: ms(90_000)))
        #expect(gpIdle.effects == [.closeTool(.gridPointer)])
        #expect(gpIdle.hud.activeToolID == nil)

        // 3. Virtual Keyboard: opens via TV tap -> holding Voice PTT defers idle timeout -> releasing Voice refreshes 30s -> timeout closes OSK
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(100_000))))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(100_040))))
        let vkOpen = engine.handle(.timerFired(.doubleTap, atNs: ms(100_240)))
        #expect(vkOpen.effects == [.openTool(.virtualKeyboard), .scheduleTimer(.overlayIdle, fireAtNs: ms(130_240))])

        _ = engine.handle(.keyEdge(.init(key: .voice, kind: .down, timestampNs: ms(110_000))))
        _ = engine.handle(.timerFired(.hold, atNs: ms(110_220)))
        // Firing overlayIdle while Voice PTT is still held must defer instead of closing mid-speech
        let deferred = engine.handle(.timerFired(.overlayIdle, atNs: ms(140_000)))
        #expect(deferred.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(170_000))])
        #expect(deferred.hud.activeToolID == .virtualKeyboard)

        // Releasing Voice ends continuous hold and refreshes a full 30s window
        let voiceEnd = engine.handle(.keyEdge(.init(key: .voice, kind: .up, timestampNs: ms(142_000))))
        #expect(voiceEnd.effects == [
            .endContinuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord)),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(172_000)),
        ])

        // 30s later with no further input -> auto-closes Virtual Keyboard
        let vkIdle = engine.handle(.timerFired(.overlayIdle, atNs: ms(172_000)))
        #expect(vkIdle.effects == [.closeTool(.virtualKeyboard)])
        #expect(vkIdle.hud.activeToolID == nil)
    }

    @Test("统一 Action 抽象：物理层可直接绑定 OS 切输入法与序列宏，工具也可通过引擎动作切层")
    func unifiedActionAbstractionAcrossLayerAndTool() {
        let pairMacro = MacroAction.chordSequence(
            [KeyChord(key: .leftBracket), KeyChord(key: .rightBracket), KeyChord(key: .leftArrow)],
            stepDelayMs: 16,
            label: "[]"
        )
        let keymap = Keymap(
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "默认",
                    bindings: [
                        .menu: KeyBehavior(tap: .os(.switchInputSource)),
                        .ok: KeyBehavior(tap: .macro(pairMacro)),
                    ]
                ),
                .media: Layer(id: .media, name: "影音", bindings: [:]),
            ]
        )

        var engine = KeymoteEngine(keymap: keymap)
        let imeOut = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(10))))
        #expect(imeOut.effects == [.performAction(.os(.switchInputSource))])
        _ = engine.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: ms(30))))

        let macroOut = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(50))))
        #expect(macroOut.effects == [.performAction(.macro(pairMacro))])
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(70))))

        // EngineAction dispatched back from a tool switches layer seamlessly, and resetLayer returns to base
        let switched = engine.handle(.performEngineAction(.setLayer(.media), atNs: ms(100)))
        #expect(switched.hud.activeLayerID == .media)
        #expect(switched.hud.source == .regular)

        let reset = engine.handle(.performEngineAction(.resetLayer, atNs: ms(120)))
        #expect(reset.hud.activeLayerID == .base)
        #expect(reset.hud.source == .regular)
    }

    @Test("浮窗空闲倒计时检查点严格覆盖 10/5/4/3/2/1 秒并适配自定义超时")
    func overlayIdleCountdownCheckpointsAcrossTimeouts() {
        let base = ms(1_000)

        let cp30 = OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base + ms(30_000))
        #expect(cp30.map(\.remainingSeconds) == [10, 5, 4, 3, 2, 1])
        #expect(cp30.map(\.fireAtNs) == [
            base + ms(20_000),
            base + ms(25_000),
            base + ms(26_000),
            base + ms(27_000),
            base + ms(28_000),
            base + ms(29_000),
        ])

        let cp60 = OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base + ms(60_000))
        #expect(cp60.map(\.remainingSeconds) == [10, 5, 4, 3, 2, 1])
        #expect(cp60.first?.fireAtNs == base + ms(50_000))

        // 10s timeout omits 10s so opening the overlay never flashes immediately at t = 0
        let cp10 = OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base + ms(10_000))
        #expect(cp10.map(\.remainingSeconds) == [5, 4, 3, 2, 1])
        #expect(cp10.first?.fireAtNs == base + ms(5_000))

        let cp5 = OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base + ms(5_000))
        #expect(cp5.map(\.remainingSeconds) == [4, 3, 2, 1])

        #expect(OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base + ms(1_000)).isEmpty)
        #expect(OverlayIdleCountdown.checkpoints(startNs: base, deadlineNs: base).isEmpty)
    }

    @Test("工具盘与应用切换纳入统一 30 秒空闲退出，且按住工具内按键时延后退出、松手续期")
    func overlayIdleCoversPaletteAndAppSwitcherAndDefersToolKeyHold() {
        var engine = KeymoteEngine(keymap: DefaultKeymap.make())

        // 1. Tool Palette (TV double-tap): holding right arrow defers idle timeout; releasing refreshes 30s; idle closes it
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(100))))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(130))))
        let palOpen = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(180))))
        #expect(palOpen.effects == [.cancelTimer(.doubleTap), .openTool(.toolPalette), .scheduleTimer(.overlayIdle, fireAtNs: ms(30_180))])
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(210))))

        let holdRight = engine.handle(.keyEdge(.init(key: .right, kind: .down, timestampNs: ms(5_000))))
        #expect(holdRight.effects == [
            .forwardToTool(toolID: .toolPalette, edge: .init(key: .right, kind: .down, timestampNs: ms(5_000))),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(35_000)),
        ])
        #expect(engine.isActivelyHoldingAnyKey)

        // Firing overlayIdle while tool key is still held must defer instead of closing mid-navigation
        let deferred = engine.handle(.timerFired(.overlayIdle, atNs: ms(35_000)))
        #expect(deferred.effects == [.scheduleTimer(.overlayIdle, fireAtNs: ms(65_000))])
        #expect(deferred.hud.activeToolID == .toolPalette)

        // Releasing the deferred tool key restarts a fresh 30s window from release time
        let releaseRight = engine.handle(.keyEdge(.init(key: .right, kind: .up, timestampNs: ms(36_000))))
        #expect(releaseRight.effects == [
            .forwardToTool(toolID: .toolPalette, edge: .init(key: .right, kind: .up, timestampNs: ms(36_000))),
            .scheduleTimer(.overlayIdle, fireAtNs: ms(66_000)),
        ])
        #expect(!engine.isActivelyHoldingAnyKey)

        let palIdle = engine.handle(.timerFired(.overlayIdle, atNs: ms(66_000)))
        #expect(palIdle.effects == [.closeTool(.toolPalette)])
        #expect(palIdle.hud.activeToolID == nil)

        // 2. App Switcher (TV hold): schedules 30s idle timer and closes cleanly on timeout
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: ms(70_000))))
        let asOpen = engine.handle(.timerFired(.hold, atNs: ms(70_220)))
        #expect(asOpen.effects == [.openTool(.appSwitcher), .scheduleTimer(.overlayIdle, fireAtNs: ms(100_220))])
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: ms(70_260))))

        let asIdle = engine.handle(.timerFired(.overlayIdle, atNs: ms(100_220)))
        #expect(asIdle.effects == [.closeTool(.appSwitcher)])
        #expect(asIdle.hud.activeToolID == nil)
    }
}
