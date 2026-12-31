# Keymote — Agent Guide

macOS native host engine turning a **Xiaomi Bluetooth Remote 2 Pro (`RC003`)** into a ZMK-inspired one-handed, eyes-free wireless controller (Swift, MIT).

## Current Phase (Gate)
- **Hardware recon complete**: `Tools/HIDProbe` has validated the physical `RC003` unit on macOS 27.
- **Current stage**: **`v1.0.0` Release Ready (Phase 1–2 Complete)**: Core 1KRO engine with out-of-the-box 3-layer default preset (`Window / Tab / Media` / `窗口 / 标签 / 影音`), zero-mode one-shot app-entry auto-switching (mainstream browsers → `tab`, mainstream media apps incl. Apple Music → `media`, unmatched apps keep the currently selected layer), configurable 5-position HUD pill (`hud.pillPosition`: `top/bottom/left/right/center`, default `bottom`), 4 built-in interactive tools: Grid Pointer (`ToolID.gridPointer`), Virtual Keyboard (`ToolID.virtualKeyboard`, dynamic grid sizing + persistent dock position memory defaulting to `bottom`), **D-Pad Tool Palette (`ToolID.toolPalette`, 4-group categorized action cards for System / Window / Apps / Audio & IME on `TV` double-tap with stay-open repeat & live overlay preview)**, and interactive native `⌘Tab` App Switcher (`ToolID.appSwitcher`), Voice Microphone Source & BLE ATVV (`Drivers/KeymoteMic`, pre-built & bundled inside `Keymote.app/Contents/Resources/Drivers/`), custom RC003+Pointer vector App Icon (`AppIcon.icns`) & monochrome menu bar mark (`keymote-mark.svg`), **Centralized Icon Catalog (`KeymoteIconCatalog`) + User-Customizable Layer & Tool Names & Icons** (6-category × 12-symbol monochrome SF Symbol picker shared across Layers, Tools, and Tool Palette cards, zero-collision chrome icons, lossless JSONC/Schema/Diff support, live projection into Settings sidebar/headers, Overview, HUD pill, menu bar, and App Switcher pill), **100%-Complete External Declarative JSONC Config + Directory-Level Hot-Reload + JSON Schema + `--validate-config` / `--print-schema` / `--version` CLI + External Command Security Gate**, **Native CrAnE GUI Settings Window** (3-group sidebar with expandable **Layers & Keys** and **Tools** submenus, plus App Rules, Feel & Timing, Voice, General & Appearance, Config & Security; Overview `Menu` key deep-links straight to the highlighted Layer or Tool in Settings; single-row 52pt content headers; monochrome `bolt.fill` battery readout & unified 13 canonical `rc003-*.svg` icons incl. solid D-pad triangles; Dock & `⌘Tab` visible while open, `⌘W` returns to menu bar background, `⌘Q` quits; custom token-driven floating scrollbar; instant 280ms debounced auto-save; minimal incremental Diff writeback via `ProfilePatchEncoder`; 50-step Undo/Redo), **Full Internationalization (i18n)** (`System Default / 简体中文 / English` with strict English fallback, zero-dependency pure-Swift `L10n` engine + centralized JSON catalogs `en.json`/`zh-Hans.json` + `{en,zh-Hans}.lproj/InfoPlist.strings`, `UserDefaults`-persisted instant live switching without touching `config.jsonc`, and language-independent canonical built-in presets), **Programmatic Bilingual WebP Showcase Pipeline** (`--render-showcase` + `scripts/generate-showcase.sh`), and **GitHub Actions CI/CD + Release + Homebrew Tap** (`.github/workflows/{ci,release}.yml`, `scripts/{package-release,render-homebrew-cask}.sh`; `SwiftPM` package: `KeymoteCore` + `KeymoteMac` + `KeymoteApp` + `Drivers/KeymoteMic` + 102 Swift Testing unit tests).
- **Post-`1.0.0` stability policy**: Preserve backward compatibility for external `config.jsonc` schema and CLI flags within `1.x.y`; any breaking external schema/CLI change requires explicit user confirmation and a MAJOR bump (`2.0.0`).
- Do **not** scaffold remaining unrequested Phase 3 features (Windows/Linux ports) without explicit user confirmation.

## Documentation Truth Hierarchy
1. **Verified Hardware Ground Truth (DO NOT contradict)**:
   - [docs/hardware-dossier.md](docs/hardware-dossier.md) — `RC003` SoC (`OM6623`/`OM662x`), 13-key Usage Page `0x07` map, 86-byte HID descriptor, 9 GATT services, ATVV limits, charge-only USB-C.
   - [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md) — Redacted probe report (`13/13` single-key pass, `0/22` 2KRO = strict `1KRO`, Report IDs `6/7/8` = 0 hits).
2. **Active Design Baseline**:
   - [docs/v1-architecture-spec.md](docs/v1-architecture-spec.md) — Converged SwiftPM module boundaries & Mermaid architecture diagrams, strict terminology (`Layer` / `Action` / `Tool` / `Overview`, Grid `Level`, OSK `Page`), unified 4-category `Action` taxonomy (`EngineAction` / `InputAction` / `OSAction` / `MacroAction`) vs tool-private controls, 4-tier routing (`Tool > Overview > Transient > Current Layer` with one-shot app-entry triggers) + 30s `overlayIdle`, `DefaultKeymap`, and Phase 2/3 evolution boundaries for open user config & multi-platform (macOS / Windows / Linux).
   - [docs/voice-mic-spec.md](docs/voice-mic-spec.md) — Voice microphone source selection (`systemDefault` / `remoteMic` / `audioDevice`), scoped default input switching with guaranteed restore, `CoreBluetooth` ATVV 16 kHz IMA-ADPCM + `2A19`/`2BED` battery pipeline, HTT/60s guards, and clean-room MIT `KeymoteMic.driver` HAL architecture.
   - [docs/config-spec.md](docs/config-spec.md) — External declarative JSONC config (`~/.config/keymote/config.jsonc` / `KEYMOTE_CONFIG`), flat action & chord DSL, `builtin:default` incremental override + `templates`, auto-exported `keymote.schema.json`, parent-directory atomic-save hot-reload with Last-Known-Good rollback, static-vs-`UserDefaults` voice boundary, and `runCommand` security gate.
   - [docs/architecture-and-ideas.md](docs/architecture-and-ideas.md) — Path A decision, usage profiles, 1KRO state machine, input division, Phase 1–3 plan.
3. **Inspiration / Archive ONLY (DO NOT auto-implement as requirements)**:
   - [docs/brainstorm-ideas.md](docs/brainstorm-ideas.md) — Uncommitted idea vault (opt-in only).
   - [docs/community-references.md](docs/community-references.md) — Community `RC003` survey (inspiration only).
   - `docs/notes/*.md` ([2026-12-21-hardware-recon.md](docs/notes/2026-12-21-hardware-recon.md), [2026-12-23-v1-mvp-and-grid-pointer.md](docs/notes/2026-12-23-v1-mvp-and-grid-pointer.md), [2026-12-25-virtual-keyboard-tool.md](docs/notes/2026-12-25-virtual-keyboard-tool.md)) — Chronological discussion & milestone archive (read-only).

## Frozen Non-Negotiable Constraints
1. **Path A only**: Zero disassembly, zero firmware flashing; macOS Swift host engine (`IOHIDManager` + `CoreBluetooth`). Paths B (BLE dongle) and C (SWD reflashing) are deferred.
2. **Verified `RC003` (`FW 2671`) limits**:
   - **Strict `1KRO`**: Firmware never reports concurrent keys (`0/22` pairs; only `Home + Menu` triggers BLE pairing). Never design around physical `&combo`, `&mo`, `&lt`, or `&mt` holds — use modal layers (`&to`), `&osl`/Leader prefixes, single-key tap/double-tap/hold/repeat, app-aware auto-layers, and non-activating HUDs.
   - **Charge-only USB-C**: BLE only, zero USB/serial enumeration. Never blind-write Xiaomi service `8A7A0001-...` or OTA `0xFE59`; ATVV is HTT-only with ~60s cap.
3. **macOS HID suppression**: Cannot seize keyboard HID on macOS 27+. Suppress native keys via `hidutil UserKeyMapping` scoped to `RC003` (`VID=0x2717`, `PID=0x32B8`) with **automatic restore on exit** (see [HIDMonitor.swift](Tools/HIDProbe/Sources/HIDMonitor.swift)); requires Input Monitoring.
4. **Input division**: Third-party voice dictation is primary, supporting multi-source mic selection (`systemDefault` / `remoteMic` / specific physical mics with scoped default input switching + guaranteed restore, `Voice` double-tap cycling, and clean-room MIT `KeymoteMic.driver` + `CoreBluetooth` ATVV 16 kHz IMA-ADPCM + `2A19`/`2BED` battery); built-in pure-Swift Grid Pointer Tool (`ToolID.gridPointer`, 6-level quadtree) is live and **decoupled from external Clickey**; built-in non-activating D-Pad Virtual Keyboard (`ToolID.virtualKeyboard`, 5-page 10×5 orthographic layout with smart-skip spacers, live Chinese/English conditional punctuation rendering, top-row `digit1–0`, auto-centering paired symbol macros, dedicated native `Keypad`, editing shortcuts, combined `F1–F20` + native macOS system page, stackable `p31n`-mirrored left/right sticky/locked modifiers with `Back/Home/Vol+/Vol-` hold shortcuts for Left `⌥/⌘/⇧/⌃`, and `Menu` hold IME switch) is live on default layer `TV`; full-takeover `Overview` (`总览`) browses and activates all layers and tools.
5. **Privacy**: Never commit personal MAC addresses (`C0:5D:39:XX:XX:XX`), unique serials, or hardcoded home paths; export redacted reports only.

## Task-to-Doc Routing
| Task | Read |
| --- | --- |
| Hardware specs, HID Usages, GATT UUIDs, ATVV | [docs/hardware-dossier.md](docs/hardware-dossier.md) |
| Verified 1KRO & single-key probe data | [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md) |
| v1 SwiftPM architecture diagrams, Action taxonomy, Tool sessions & multi-platform/config boundaries | [docs/v1-architecture-spec.md](docs/v1-architecture-spec.md) |
| Voice microphone source selection, BLE ATVV audio, & MIT HAL driver | [docs/voice-mic-spec.md](docs/voice-mic-spec.md) |
| External declarative JSONC config, hot-reload, Schema, & command security | [docs/config-spec.md](docs/config-spec.md) |
| Path A architecture, 1KRO state machine, Phase 1–3 | [docs/architecture-and-ideas.md](docs/architecture-and-ideas.md) |
| macOS 27 `IOHIDManager` + `hidutil` reference | [HIDMonitor.swift](Tools/HIDProbe/Sources/HIDMonitor.swift) |
| Opt-in ideas / historical archive (read-only) | [brainstorm-ideas.md](docs/brainstorm-ideas.md), [community-references.md](docs/community-references.md), `docs/notes/*.md` |

## Code Map & Build
```text
Package.swift                    # SwiftPM manifest (Swift 6, macOS 14+, Swift Testing)
Sources/
├── KeymoteCore/                 # Pure Foundation: KeymoteVersion, AppUpdateModel, Localization/L10n + Resources/Localization/{en,zh-Hans}.json,
│                                # KeyID/LayerID/ToolID (CodingKeyRepresentable),
│                                # Action/KeyChord, Keymap (cycleLayerIDs/allOrderedLayerIDs),
│                                # VoiceSource, DefaultKeymap, Config/{KeymoteProfile, JSONCPreprocessor,
│                                # KeyChordDSL, ProfileCodec, ProfilePatchEncoder, ProfileEditingHelpers,
│                                # ProfileValidator, ProfileJSONSchema},
│                                # RC003ReportParser + HIDEdgeTracker, ATVVProtocol + IMAADPCMDecoder,
│                                # KeymoteEngine (1KRO state machine), Tools/{GridPointer,VirtualKeyboard,ToolPalette,AppSwitcher}Engine
├── KeymoteMac/                  # macOS drivers: Permissions (HID/AX/BT), NativeKeyShield (hidutil),
│                                # RC003HIDSource, FrontmostAppMonitor, CGEventKeySynthesizer, KeyChordRecorderCodec,
│                                # ContinuousMotionDriver (120Hz pointer + CGScrollPhase scroll),
│                                # InputSourceManager (Carbon TIS), Config/ConfigStore (+ ConfigFileWatcher + save),
│                                # Audio/{AudioInputDeviceManager, VirtualMicOutput, RC003BLEAudioSource,
│                                # VoiceSessionCoordinator}, ActionExecutor (ToolRouter/command gate), AppUpdater, KeymoteRuntime
└── KeymoteApp/                  # Menu bar app (LSUIElement, 3+ layer dropdown, config/security controls,
                                 # voice mic picker & battery), full-takeover Overview (cycle/on-demand/tools),
                                 # Settings/{SettingsWindowController,SettingsViewModel,SettingsRootView,
                                 # SettingsControls,KeyChordRecorderView,ActionEditorView,LayersAndKeysTabView,
                                 # AppRulesTabView,ToolsTabView,GridPointerToolEditorView,VirtualKeyboardToolEditorView,
                                 # ToolPaletteToolEditorView,GeneralAndAppearanceTabView,InputAndTimingTabView,VoiceSettingsTabView,ConfigAndSecurityTabView},
                                 # Showcase/{ShowcaseRenderer,ShowcaseAnimatedScenes} (headless --render-showcase WebP asset generator),
                                 # HUDWindowController, ToolCoordinator, GridPointerController, VirtualKeyboardController,
                                 # ToolPaletteController, AppSwitcherController
Drivers/KeymoteMic/              # Clean-room MIT CoreAudio HAL virtual mic plugin (KeymoteMic.driver)
Tests/
├── KeymoteCoreTests/            # 81 Swift Testing unit tests across 12 suites (CLT-only safe, no XCTest)
└── KeymoteMacTests/             # 23 Swift Testing unit tests across 5 suites (Config/Save/Recorder/Audio/Voice/Shield/Glide)
.github/workflows/
├── ci.yml                       # PR/main CI: invariants, 102 tests (-warnings-as-errors), bundle/smoke checks, DMG/ZIP & Cask lint
└── release.yml                  # Tag v*.*.* Release: version sync, optional Developer ID/notary, GitHub Release & xhugoliu/tap Cask push
scripts/
├── build-app.sh                 # Tests, builds release KeymoteApp + KeymoteMic.driver, bundles l10n/Drivers, generates AppIcon.icns, signs & installs
├── build-icon.sh                # Headlessly renders keymote-app-icon.svg -> HIG-padded AppIcon.icns via AppKit + CoreGraphics + iconutil
├── package-release.sh           # Packages Keymote DMG, ZIP, standalone KeymoteMic ZIP & SHA256SUMS.txt (+ optional DMG signing/notary)
├── render-homebrew-cask.sh      # Generates Casks/keymote.rb for xhugoliu/homebrew-tap
├── generate-showcase.sh         # Headlessly renders all 12 bilingual README WebP showcases via Keymote --render-showcase + cwebp/img2webp
├── build-mic-driver.sh          # Compiles & signs dist/KeymoteMic.driver (-Wall -Wextra -Werror)
├── install-mic-driver.sh        # Installs KeymoteMic.driver (bundled or built) to /Library/Audio/Plug-Ins/HAL/ & restarts coreaudiod
├── uninstall-mic-driver.sh      # Removes KeymoteMic.driver & restarts coreaudiod
└── setup-codesign.sh            # One-time local self-signed Code Signing cert ("Keymote Local Dev")
Tools/HIDProbe/                  # Standalone RC003 1KRO/ghosting hardware probe
docs/
├── hardware-dossier.md          # Verified hardware & protocol ground truth
├── v1-architecture-spec.md      # Active data model, Tool sessions, & default keymap spec
├── voice-mic-spec.md            # Active voice mic source, BLE ATVV audio/battery, & MIT HAL driver spec
├── config-spec.md               # Active external declarative JSONC config, hot-reload, & command security spec
├── architecture-and-ideas.md    # Active Path A design baseline & roadmap
├── experiments/2026-12-21-hid-matrix-report.{md,json}  # Verified redacted probe report
├── brainstorm-ideas.md, community-references.md        # Inspiration only (non-binding)
└── notes/                       # Chronological archive (2026-12-21 recon, 2026-12-23 v1 MVP, 2026-12-25 OSK)
```

```sh
swift test --enable-swift-testing --disable-xctest   # Run all 104 unit tests (CLT-only safe)
./scripts/setup-codesign.sh                          # One-time local self-signed cert (keeps TCC permissions)
./scripts/build-app.sh --install --launch            # Test, build, sign, install /Applications/Keymote.app & launch
./scripts/generate-showcase.sh                       # Regenerate all 12 bilingual README WebP images & animations (needs webp)
./scripts/install-mic-driver.sh                      # Build & install clean-room MIT KeymoteMic.driver
./Tools/HIDProbe/build.sh                            # Build dist/Keymote HID Probe.app + run --self-test
```

## Automatic Versioning (SemVer)
After substantive code changes, automatically update the app version in `Sources/KeymoteCore/Model/KeymoteVersion.swift` (`KeymoteVersion.current`) and default build number in `scripts/build-app.sh` (`KEYMOTE_BUILD_NUMBER`) without waiting for the user to ask:
- **PATCH (`x.y.Z` +1)**: Bug fixes, HID/mapping fixes, UI/HUD polish, or internal refactors.
- **MINOR (`x.Y.0` +1, `Z` → `0`)**: New backward-compatible features, layers, tools, actions, or config options.
- **MAJOR (`X.0.0` +1, `Y`/`Z` → `0`)**: Breaking changes to external config schema or CLI after `1.0.0` — **ask the user to confirm first**.
- **Build number**: Increment default `KEYMOTE_BUILD_NUMBER` in `scripts/build-app.sh` by `+1` whenever `KeymoteVersion.current` is bumped.
- **No bump**: Docs-only (`README.md`, `AGENTS.md`, `docs/`), comments, formatting, probe archives, or test-only changes.
- **Deduplication**:
  - Once `vX.Y.Z` Git tags exist, compare against the latest tag (`git describe --tags --abbrev=0`): do not increment again while already ahead of the latest tag; if change severity upgrades (e.g., `PATCH` → `MINOR`), recompute from the latest tag instead of stacking.
  - Before the first `v*` tag exists, compare against `HEAD` (`git diff HEAD -- Sources/KeymoteCore/Model/KeymoteVersion.swift`): do not stack multiple bumps within uncommitted edits; recompute from `HEAD` if severity upgrades.
- **Safety & reporting**: Never run `git tag` unless explicitly requested. Whenever the version changes, report `Version: v<old> (build <oldB>) -> v<new> (build <newB>) (<level>: <reason>)` in your final response.
