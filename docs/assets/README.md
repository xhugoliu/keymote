# README Showcase Assets (Programmatically Rendered)

All 12 bilingual showcase assets in this directory (`zh-Hans` + `-en` English pairs) are **programmatically rendered offscreen** by driving the real `KeymoteCore` engines and rendering the real `KeymoteApp` SwiftUI views (`OverviewOverlayView`, `GridPointerOverlayView`, `VirtualKeyboardOverlayView`, `ToolPaletteOverlayView`, `SettingsRootView`, `MenuBarPopoverView`, and `LayerPillRootView`).

## Regenerating Assets

Prerequisite: `brew install webp` (provides `cwebp` and `img2webp`).

```sh
# Rebuild release Keymote.app and render all 12 bilingual WebP assets
./scripts/generate-showcase.sh

# Fast re-render without rebuilding, or render a subset / dump PNG keyframes for QA
./scripts/generate-showcase.sh --skip-build --lang zh-Hans --only grid-pointer
./scripts/generate-showcase.sh --skip-build --dump-samples /tmp/keymote-samples
```

## Asset Inventory

| ZH Asset | EN Asset | Type | Subject |
| --- | --- | --- | --- |
| `overview.webp` | `overview-en.webp` | Static WebP (`2560×1440`) | Full-screen Overview (`总览`) showing centered `RC003`, 13 expanded 3-gesture Bézier cards, layer/tool icons, and footer legend |
| `grid-pointer.webp` | `grid-pointer-en.webp` | Animated WebP (`1200×675`) | Real `GridPointerEngine` 6-level `3+2+1` quadtree: precision left-click, right-click context menu, and two-stage smooth drag & drop |
| `virtual-keyboard.webp` | `virtual-keyboard-en.webp` | Animated WebP (`1200×675`) | Real `VirtualKeyboardEngine` 5-page 10×5 ortho panel: non-activating typing, live CN/EN IME punctuation morph, auto-centering pair macro, sticky `L⌘`, Keypad & System pages |
| `tool-palette.webp` | `tool-palette-en.webp` | Animated WebP (`1200×675`) | Real `ToolPaletteEngine` 4-group action cards (`System / Window / Apps / Audio & IME`), D-Pad navigation, paging, and stay-open `Vol +` hold-repeat with live Volume OSD |
| `settings.webp` | `settings-en.webp` | Static WebP (`2320×1520`) | Native CrAnE Settings window (`1080×700`) with expandable **Layers & Keys** & **Tools** sidebar, wireframe brand mark, and paper `RC003` stage |
| `menubar-voice.webp` | `menubar-voice-en.webp` | Static WebP (`1920×1256`) | macOS menu bar icon + live `MenuBarPopoverView` (`RC003 · 90% ⚡`, layer switcher, Remote Mic / multi-source routing) + floating HUD pill |
