import Foundation
import KeymoteCore
import Testing

@Suite("ToolPaletteEngine 快捷工具盘引擎与配置")
struct ToolPaletteEngineTests {
    private func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

    @Test("D-Pad 网格导航支持行内环绕、跨行记忆列位与不全行钳制，Vol± 切页循环")
    func gridNavigationAndPageSwitching() {
        let customPage = ToolPalettePageSpec(
            id: "partial",
            name: "Partial",
            columns: 3,
            items: [
                ToolPaletteItem(id: "i0", title: "A", action: .os(.missionControl)),
                ToolPaletteItem(id: "i1", title: "B", action: .os(.showDesktop)),
                ToolPaletteItem(id: "i2", title: "C", action: .os(.appExpose)),
                ToolPaletteItem(id: "i3", title: "D", action: .os(.launchpad)),
                // Row 1 only has 1 item (index 3)
            ]
        )
        let secondPage = ToolPalettePageSpec(
            id: "second",
            name: "Second",
            columns: 2,
            items: [
                ToolPaletteItem(id: "s0", title: "S0", action: .mediaKey(.mute)),
                ToolPaletteItem(id: "s1", title: "S1", action: .mediaKey(.playPause)),
            ]
        )
        var engine = ToolPaletteEngine(config: ToolPaletteConfig(pages: [customPage, secondPage]))
        #expect(engine.selectedIndex == 0)

        // Move left wraps to end of row 0 (index 2)
        _ = engine.handle(.keyEdge(.init(key: .left, kind: .down, timestampNs: ms(10))))
        #expect(engine.selectedIndex == 2)

        // Move down into partial row 1 clamps to index 3 while remembering preferredCol = 2
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(20))))
        #expect(engine.selectedIndex == 3)

        // Move down again wraps back to row 0 at remembered preferredCol = 2
        _ = engine.handle(.keyEdge(.init(key: .down, kind: .down, timestampNs: ms(30))))
        #expect(engine.selectedIndex == 2)

        // Vol- switches to second page and clamps selection
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(40))))
        #expect(engine.pageIndex == 1)
        #expect(engine.selectedIndex == 1)

        // Vol+ wraps back to page 0
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(50))))
        #expect(engine.pageIndex == 0)
    }

    @Test("OK 按条目 dismissAfterTrigger 自动关闭或保持打开连发，Home 强制保持打开执行")
    func triggerDismissKeepOpenAndRepeat() {
        var engine = ToolPaletteEngine(config: .rc003Default())

        // Page 0 Item 0 ("Mission Control") has dismissAfterTrigger == true.
        // Press Home (keepOpenTriggerKey): executes without dismissing.
        let keepOut = engine.handle(.keyEdge(.init(key: .home, kind: .down, timestampNs: ms(100))))
        #expect(keepOut.effects == [.performAction(.os(.missionControl))])
        #expect(!engine.isDone)
        _ = engine.handle(.keyEdge(.init(key: .home, kind: .up, timestampNs: ms(140))))

        // Switch to page 3 ("Audio & IME"), Item 0 ("Vol -", dismissAfterTrigger == false)
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: ms(200))))
        #expect(engine.pageIndex == 3)
        #expect(engine.snapshot.items[0].id == "vol_down")

        // OK down triggers volumeDown immediately & schedules repeat
        let okDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(300))))
        #expect(okDown.effects == [
            .performAction(.mediaKey(.volumeDown)),
            .scheduleRepeat(fireAtNs: ms(580)),
        ])
        #expect(!engine.isDone)

        // Repeat timer fires
        let rep = engine.handle(.repeatTimerFired(atNs: ms(580)))
        #expect(rep.effects == [
            .performAction(.mediaKey(.volumeDown)),
            .scheduleRepeat(fireAtNs: ms(675)),
        ])

        // OK up cancels repeat
        let okUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: ms(620))))
        #expect(okUp.effects == [.cancelRepeat])
        #expect(!engine.isDone)

        // Switch back to page 0 Item 0 and press OK: dismisses first, then executes action
        _ = engine.handle(.keyEdge(.init(key: .volDown, kind: .down, timestampNs: ms(700))))
        #expect(engine.pageIndex == 0)
        let dismissRun = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: ms(800))))
        #expect(dismissRun.effects == [.dismissed, .performAction(.os(.missionControl))])
        #expect(engine.isDone)
    }

    @Test("Menu 多屏切换与 Back/TV 关闭，KeymoteEngine 总览自动收录工具盘且支持绑定启动")
    func multiMonitorDismissAndEngineIntegration() {
        var engine = ToolPaletteEngine(config: .rc003Default(), monitorIndex: 0, monitorCount: 2)
        let sw = engine.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: ms(10))))
        #expect(sw.effects == [.switchMonitor(nextIndex: 1)])

        let close = engine.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: ms(20))))
        #expect(close.effects == [.dismissed])
        #expect(engine.isDone)

        // Verify KeymoteEngine includes toolPalette in Overview & handles open/forward/fallback
        var profile = KeymoteProfile.builtinDefault()
        profile.keymap.layers[.window]?.bindings[.menu]?.doubleTap = .openTool(.toolPalette)
        var core = KeymoteEngine(profile: profile)
        #expect(core.hudSnapshot.availableTools.contains { $0.id == .toolPalette })

        let opened = core.handle(.performEngineAction(.openTool(.toolPalette), atNs: ms(100)))
        #expect(opened.hud.activeToolID == .toolPalette)
        #expect(opened.effects.contains(.openTool(.toolPalette)))

        // Fallback key (.power) still bypasses toolPalette to base layer
        let powerDown = core.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: ms(200))))
        #expect(!powerDown.effects.contains {
            if case .forwardToTool = $0 { return true }
            return false
        })
    }

    @Test("tools.toolPalette 支持 JSONC 增量覆盖、外部命令扫描、层引用级联与 ProfilePatchEncoder 无损往返")
    func configCodecValidationAndPatchRoundTrip() throws {
        var profile = KeymoteProfile.builtinDefault()

        // Customize built-in page, hide built-in page, add custom page with runCommand & setLayer
        profile.toolPalette.pages.removeAll { $0.id == "audio" }
        profile.toolPalette.pages[0].columns = 2
        profile.toolPalette.pages[0].items.append(
            ToolPaletteItem(
                id: "tile_left",
                title: "Tile Left",
                subtitle: "filmwm",
                symbolName: "rectangle.lefthalf.filled",
                action: .os(.runCommand(CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "left"], label: "左窗"))),
                dismissAfterTrigger: false
            )
        )
        let customPageID = profile.toolPalette.nextAvailablePageID(suggestedName: "Quick Layers")
        profile.toolPalette.pages.append(
            ToolPalettePageSpec(
                id: customPageID,
                name: "Quick Layers",
                columns: 2,
                items: [
                    ToolPaletteItem(
                        id: "go_media",
                        title: "Go Media",
                        action: .setLayer(.media),
                        dismissAfterTrigger: true
                    )
                ]
            )
        )
        profile.toolPalette.pages.swapAt(0, 1)
        profile.toolPalette.rememberLastSelection = false
        profile.toolPalette.keepOpenTriggerKey = nil
        profile.toolPalette.repeatDelayMs = 200
        profile.toolFallbackKeys[.toolPalette] = [.power]

        // External command scanner detects command inside Tool Palette
        #expect(profile.externalCommands().contains { $0.executable == "/usr/local/bin/filmwmctl" })

        // Layer reference detection & rename cascade into Tool Palette cards
        #expect(profile.referencesToLayer(.media).contains { $0.contains("Go Media") })
        let renamed = profile.renameLayerID(from: .media, to: LayerID("cinema"))
        #expect(renamed)
        #expect(profile.toolPalette.pages.last?.items.first?.action == .setLayer(LayerID("cinema")))

        // Semantic validation passes with zero errors
        let diags = ProfileValidator.validate(profile: profile, allowExternalCommands: true)
        #expect(diags.filter { $0.severity == .error }.isEmpty, "Unexpected validation errors: \(diags)")

        // Lossless minimal patch round-trip
        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"toolPalette\""))
        #expect(patchJSON.contains("\"audio\" : null"))
        #expect(patchJSON.contains("\"quick_layers\""))
        #expect(patchJSON.contains("\"pageOrder\""))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid, "Reload errors: \(reloaded.errors)")
        #expect(reloaded.profile == profile)

        // Localization round-trip for built-in titles produces zero spurious diffs
        L10n.withLanguage(.zhHans) {
            #expect(ToolPaletteLocalization.displayPageName(id: "system", rawName: "System") == "系统")
            #expect(ToolPaletteLocalization.canonicalPageNameIfMatchingDefault(id: "system", displayInput: "系统") == "System")
            #expect(ToolPaletteLocalization.displayItemTitle("Mission Control") == "调度中心")
            #expect(ToolPaletteLocalization.canonicalItemTitleIfMatchingDefault("调度中心") == "Mission Control")
        }
    }
}
