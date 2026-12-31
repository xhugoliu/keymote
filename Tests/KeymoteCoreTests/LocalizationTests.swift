import Foundation
import Testing
@testable import KeymoteCore

@Suite("Localization & i18n Catalogs")
struct LocalizationTests {
    @Test("Catalogs en.json and zh-Hans.json load cleanly with 100% key and placeholder parity")
    func catalogLoadingAndParity() throws {
        #expect(L10n.missingLocalizationResources().isEmpty)

        let en = L10n.rawTable(for: .en)
        let zh = L10n.rawTable(for: .zhHans)

        #expect(!en.isEmpty)
        #expect(Set(en.keys) == Set(zh.keys))

        let placeholderRegex = try NSRegularExpression(pattern: #"\{\d+\}"#)
        func placeholders(in text: String) -> Set<String> {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return Set(placeholderRegex.matches(in: text, range: range).compactMap { match in
                Range(match.range, in: text).map { String(text[$0]) }
            })
        }

        for (key, enValue) in en {
            let zhValue = try #require(zh[key], "Missing zh-Hans value for \(key)")
            #expect(!enValue.isEmpty, "Empty en value for \(key)")
            #expect(!zhValue.isEmpty, "Empty zh-Hans value for \(key)")
            #expect(
                placeholders(in: enValue) == placeholders(in: zhValue),
                "Placeholder mismatch for key \(key): en=\(enValue) vs zh=\(zhValue)"
            )
        }
    }

    @Test("System Default resolves Simplified Chinese to zh-Hans and strictly falls back to English for all other locales")
    func languageResolutionAndStrictEnglishFallback() {
        // Explicit choices ignore OS preferred languages
        #expect(ResolvedLanguage.resolve(preference: .en, preferredLanguages: ["zh-Hans-CN"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .zhHans, preferredLanguages: ["en-US"]) == .zhHans)

        // System Default: Simplified Chinese primary language -> zh-Hans
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-Hans"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-CN"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-SG"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh_CN"]) == .zhHans)

        // System Default: Traditional Chinese, English, Japanese, French, empty -> strict English fallback
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-Hant-TW", "zh-Hans-CN"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-Hant-HK"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["zh-HK"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["en-US", "zh-Hans-CN"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["ja-JP"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: ["fr-FR"]) == .en)
        #expect(ResolvedLanguage.resolve(preference: .system, preferredLanguages: []) == .en)
    }

    @Test("Placeholder interpolation, unknown key fallback, and native autonym picker labels")
    func interpolationFallbackAndPickerAutonyms() {
        L10n.withLanguage(.en) {
            #expect(L10n.tr("runtime.commandBlocked", "foo") == "Blocked command (foo) · Enable in menu bar")
            #expect(L10n.tr("nonexistent.test.key") == "nonexistent.test.key")
            #expect(AppLanguage.system.pickerLabel == "System Default")
            #expect(AppLanguage.zhHans.pickerLabel == "简体中文")
            #expect(AppLanguage.en.pickerLabel == "English")
        }

        L10n.withLanguage(.zhHans) {
            #expect(L10n.tr("runtime.commandBlocked", "foo") == "已拦截外部命令（foo）· 请在菜单栏启用")
            #expect(L10n.tr("nonexistent.test.key") == "nonexistent.test.key")
            #expect(AppLanguage.system.pickerLabel == "系统默认")
            #expect(AppLanguage.zhHans.pickerLabel == "简体中文")
            #expect(AppLanguage.en.pickerLabel == "English")
        }
    }

    @Test("Built-in data models and ProfilePatchEncoder stay language-independent with zero spurious diffs")
    func builtinModelsAndPatchEncoderAreLanguageIndependent() throws {
        let profileEn = L10n.withLanguage(.en) { KeymoteProfile.builtinDefault() }
        let profileZh = L10n.withLanguage(.zhHans) { KeymoteProfile.builtinDefault() }
        #expect(profileEn == profileZh)

        let patchEn = try L10n.withLanguage(.en) { try ProfilePatchEncoder.exportPatchJSON(profile: profileEn) }
        let patchZh = try L10n.withLanguage(.zhHans) { try ProfilePatchEncoder.exportPatchJSON(profile: profileZh) }
        #expect(patchEn == patchZh)

        // Built-in layer displayName localizes dynamically; user-renamed layer passes through verbatim
        let windowLayer = try #require(profileEn.keymap.layers[.window])
        let customNamedWindow = Layer(id: .window, name: "My Workspace", bindings: windowLayer.bindings)
        L10n.withLanguage(.en) {
            #expect(windowLayer.displayName == "Window")
            #expect(customNamedWindow.displayName == "My Workspace")
        }
        L10n.withLanguage(.zhHans) {
            #expect(windowLayer.displayName == "窗口")
            #expect(customNamedWindow.displayName == "My Workspace")
        }

        // Virtual keyboard built-in cell labels localize while ANSI keypadClear ("Clr") and custom labels stay untouched
        let navCopyKind: VirtualKeyboardKeyKind = .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .c)), absorbsModifiers: true)
        let keypadClearKind: VirtualKeyboardKeyKind = .action(.keyChord(KeyChord(key: .keypadClear)), absorbsModifiers: true)
        let leftCmdKind: VirtualKeyboardKeyKind = .control(.modifier(.leftCommand))
        L10n.withLanguage(.en) {
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("Copy", kind: navCopyKind) == "Copy")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("Clr", kind: keypadClearKind) == "Clr")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("L⌘", kind: leftCmdKind) == "L⌘")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("MyBtn", kind: navCopyKind) == "MyBtn")
        }
        L10n.withLanguage(.zhHans) {
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("Copy", kind: navCopyKind) == "复制")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("Clr", kind: keypadClearKind) == "Clr")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("L⌘", kind: leftCmdKind) == "左⌘")
            #expect(VirtualKeyboardLocalization.displayBuiltinCellLabel("MyBtn", kind: navCopyKind) == "MyBtn")
        }
    }

    @Test("Engine refreshLocalization updates HUD live, starter templates parse cleanly, and JSON Schema stays English")
    func liveEngineRefreshTemplatesAndDeterministicSchema() {
        let profile = KeymoteProfile.builtinDefault()
        var engine = L10n.withLanguage(.en) { KeymoteEngine(profile: profile) }
        #expect(engine.hudSnapshot.activeLayerName == "Window")

        let refreshedZh = L10n.withLanguage(.zhHans) {
            engine.handle(.refreshLocalization(profile: profile))
        }
        #expect(refreshedZh.hud.activeLayerName == "窗口")
        #expect(refreshedZh.hud.keySummaries[.power]?.holdLabel == "总览")

        let refreshedEn = L10n.withLanguage(.en) {
            engine.handle(.refreshLocalization(profile: profile))
        }
        #expect(refreshedEn.hud.activeLayerName == "Window")
        #expect(refreshedEn.hud.keySummaries[.power]?.holdLabel == "Overview")

        // Bilingual starter templates both parse cleanly to builtinDefault
        let starterEn = ProfileCodec.starterTemplateJSONC(for: .en)
        let starterZh = ProfileCodec.starterTemplateJSONC(for: .zhHans)
        #expect(starterEn != starterZh)
        #expect(ProfileCodec.load(jsonc: starterEn).errors.isEmpty)
        #expect(ProfileCodec.load(jsonc: starterEn).profile == profile)
        #expect(ProfileCodec.load(jsonc: starterZh).errors.isEmpty)
        #expect(ProfileCodec.load(jsonc: starterZh).profile == profile)

        // JSON Schema stays deterministically in English regardless of active UI language
        let schemaEn = L10n.withLanguage(.en) { ProfileJSONSchema.generateJSON() }
        let schemaZh = L10n.withLanguage(.zhHans) { ProfileJSONSchema.generateJSON() }
        #expect(schemaEn == schemaZh)
    }
}
