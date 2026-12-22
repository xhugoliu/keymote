# Keymote — Agent Guide

macOS native host engine turning a **Xiaomi Bluetooth Remote 2 Pro (`RC003`)** into a ZMK-inspired one-handed, eyes-free wireless controller (Swift, MIT).

## Current Phase (Gate)
- **Hardware recon complete**: `Tools/HIDProbe` has validated the physical `RC003` unit on macOS 27.
- **Current stage**: Design & architecture convergence **before** formal Phase 1 Swift implementation starts.
- Do **not** scaffold Phase 2/3 features or auto-implement brainstorm ideas without explicit user confirmation of the Phase 1 spec.

## Documentation Truth Hierarchy
1. **Verified Hardware Ground Truth (DO NOT contradict)**:
   - [docs/hardware-dossier.md](docs/hardware-dossier.md) — `RC003` SoC (`OM6623`/`OM662x`), 13-key Usage Page `0x07` map, 86-byte HID descriptor, 9 GATT services, ATVV limits, charge-only USB-C.
   - [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md) — Redacted probe report (`13/13` single-key pass, `0/22` 2KRO = strict `1KRO`, Report IDs `6/7/8` = 0 hits).
2. **Active Design Baseline**:
   - [docs/architecture-and-ideas.md](docs/architecture-and-ideas.md) — Path A decision, usage profiles, 1KRO state machine, input division, Phase 1–3 plan.
3. **Inspiration / Archive ONLY (DO NOT auto-implement as requirements)**:
   - [docs/brainstorm-ideas.md](docs/brainstorm-ideas.md) — Uncommitted idea vault (opt-in only).
   - [docs/community-references.md](docs/community-references.md) — Community `RC003` survey (inspiration only).
   - `docs/notes/*.md` ([2026-12-21-hardware-recon.md](docs/notes/2026-12-21-hardware-recon.md)) — Chronological discussion archive (read-only).

## Frozen Non-Negotiable Constraints
1. **Path A only**: Zero disassembly, zero firmware flashing; macOS Swift host engine (`IOHIDManager` + `CoreBluetooth`). Paths B (BLE dongle) and C (SWD reflashing) are deferred.
2. **Verified `RC003` (`FW 2671`) limits**:
   - **Strict `1KRO`**: Firmware never reports concurrent keys (`0/22` pairs; only `Home + Menu` triggers BLE pairing). Never design around physical `&combo`, `&mo`, `&lt`, or `&mt` holds — use modal layers (`&to`), `&osl`/Leader prefixes, single-key tap/double-tap/hold/repeat, app-aware auto-layers, and non-activating HUDs.
   - **Charge-only USB-C**: BLE only, zero USB/serial enumeration. Never blind-write Xiaomi service `8A7A0001-...` or OTA `0xFE59`; ATVV is HTT-only with ~60s cap.
3. **macOS HID suppression**: Cannot seize keyboard HID on macOS 27+. Suppress native keys via `hidutil UserKeyMapping` scoped to `RC003` (`VID=0x2717`, `PID=0x32B8`) with **automatic restore on exit** (see [HIDMonitor.swift](Tools/HIDProbe/Sources/HIDMonitor.swift)); requires Input Monitoring.
4. **Input division**: Third-party voice hotkey trigger is primary; non-activating D-Pad OSK (sticky/locked/released modifiers) is secondary; built-in Swift grid pointer is **low-priority (Phase 3)** and **decoupled from Clickey**.
5. **Privacy**: Never commit personal MAC addresses (`C0:5D:39:XX:XX:XX`), unique serials, or hardcoded home paths; export redacted reports only.

## Task-to-Doc Routing
| Task | Read |
| --- | --- |
| Hardware specs, HID Usages, GATT UUIDs, ATVV | [docs/hardware-dossier.md](docs/hardware-dossier.md) |
| Verified 1KRO & single-key probe data | [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md) |
| Path A architecture, 1KRO state machine, Phase 1–3 | [docs/architecture-and-ideas.md](docs/architecture-and-ideas.md) |
| macOS 27 `IOHIDManager` + `hidutil` reference | [HIDMonitor.swift](Tools/HIDProbe/Sources/HIDMonitor.swift) |
| Opt-in ideas / historical archive (read-only) | [brainstorm-ideas.md](docs/brainstorm-ideas.md), [community-references.md](docs/community-references.md), `docs/notes/*.md` |

## Code Map & Build
```text
Tools/HIDProbe/
├── build.sh                     # Compiles Swift 6 app, ad-hoc signs, runs --self-test
└── Sources/                     # HIDModel, HIDMonitor (IOHID + hidutil), ProbeStore,
                                 # RemoteSchematicView, ContentView, ProbeApp (.swift)
docs/
├── hardware-dossier.md          # Verified hardware & protocol ground truth
├── architecture-and-ideas.md    # Active Path A design baseline
├── experiments/2026-12-21-hid-matrix-report.{md,json}  # Verified redacted probe report
├── brainstorm-ideas.md, community-references.md        # Inspiration only (non-binding)
└── notes/2026-12-21-hardware-recon.md                  # Read-only archive
```

```sh
./Tools/HIDProbe/build.sh            # Build dist/Keymote HID Probe.app + run --self-test
open "dist/Keymote HID Probe.app"    # Launch interactive probe UI (needs Input Monitoring)
```
