# DualSenseTrackpad

A native macOS menu bar app (Swift, macOS 14+) that turns a PlayStation 5 **DualSense** controller's touchpad into a smooth, MacBook-like trackpad — including macOS-style pointer acceleration, smooth phased pixel scrolling with inertia, pinch-to-zoom, Smart Zoom, and **live finger-following Mission Control / App Exposé / Space switching**.

Zero third-party dependencies. Zero telemetry or network access. No kernel extensions, no DriverKit entitlements, and no disabling SIP.

---

## Features

- **MacBook-style pointing**: Relative cursor movement with an isotropic physical-millimeter acceleration curve (precision damping at low speeds, smooth boost on fast flicks), plus an optional **Absolute Mode** mapping the full pad directly to the active display (`L3 + R3` or Settings).
- **Clicks & drags**: Tap-to-click, double-tap, tap-and-drag, physical pad click-and-drag, and two-finger tap or physical two-finger click for right-click.
- **Smooth trackpad scrolling**: Two-axis continuous pixel scrolling with real macOS `CGScrollPhase` and `CGMomentumScrollPhase` inertia so rubber-banding, momentum coasting, and Safari/Chrome/Finder swipe-between-pages behave like an Apple trackpad. Respects macOS Natural Scrolling automatically.
- **Pinch-to-zoom & Smart Zoom**: Native magnification gestures (plus two-finger double-tap Smart Zoom) with public keyboard-shortcut fallbacks.
- **Emulated 3-finger gestures with live animations**: Hold **L1** (configurable) + 2 fingers to drive Mission Control (up), App Exposé (down), and Space switching (left/right) with live finger-following animations — or hold **R1** (configurable) + 2 fingers horizontally to scrub through open apps like `Cmd+Tab` and release to select.
- **Clean menu bar UI & persistent settings**: Adjust sensitivity, acceleration, scroll speed, momentum friction, tap-to-click, absolute mode, modifier buttons, gesture backend, and pause state; persisted via `UserDefaults`.

---

## Requirements

- **macOS 14.0 (Sonoma)** or later (Apple Silicon or Intel)
- **Swift 5.9+** (Command Line Tools or Xcode 15+)
- **PS5 DualSense Wireless Controller** connected via Bluetooth or USB-C *(DualShock 4 touchpads are also supported via the same `GameController` touchpad API)*

---

## Build & Run

### Option 1: Build a `.app` bundle (Recommended)

Building an ad-hoc signed `.app` bundle lets macOS Accessibility permissions persist cleanly across launches and keeps the app out of the Dock (`LSUIElement = true`).

```bash
./scripts/bundle-app.sh
open dist/DualSenseTrackpad.app
```

### Option 2: Run directly with Swift Package Manager

```bash
swift build -c release
swift run -c release DualSenseTrackpad
```

### Option 3: Open in Xcode

```bash
open Package.swift
```

Select the `DualSenseTrackpad` scheme targeting **My Mac** and press **Run (`Cmd+R`)**.

### Running Unit Tests (macOS or Linux, no controller required)

The gesture engine, acceleration curve, and momentum physics live in the pure Swift `TrackpadCore` library with zero AppKit or GameController dependencies, so tests run anywhere Swift is installed:

```bash
swift test
```

---

## Permissions Setup

DualSenseTrackpad injects pointer movement, clicks, scrolling, and gestures via CoreGraphics (`CGEvent`), which requires macOS **Accessibility** permission:

1. Launch **DualSenseTrackpad**. If Accessibility is not yet granted, the app displays the system prompt and shows an orange warning banner in its menu bar popover.
2. Open **System Settings → Privacy & Security → Accessibility**.
3. Enable **DualSenseTrackpad** (or your terminal app if launching via `swift run`).
4. The menu bar icon automatically turns active as soon as permission is granted — no restart required.

> **Tip**: If you rebuild via `swift run`, macOS TCC may require toggling Accessibility off and back on because the binary signature changes. Using `./scripts/bundle-app.sh` gives the app a stable bundle ID (`com.aayanrahman.DualSenseTrackpad`).

---

## Controller Combos

| Action | Default Input | Configurable? |
|---|---|---|
| Emulated 3-finger gestures | Hold **L1** + 2 fingers on touchpad | Yes (Settings) |
| App Switcher scrub (`Cmd+Tab`) | Hold **R1** + 2-finger horizontal drag | Yes (Settings) |
| Toggle Absolute Mode | Press **L3 + R3** together | Also in Menu Bar / Settings |
| Pause / Resume trackpad | Press **Create + Options** together | Also in Menu Bar / Settings |

---

## MacBook Trackpad Gesture Compatibility

Because the PS5 DualSense capacitive sensor and Apple's `GCDualSenseGamepad` API expose **at most 2 simultaneous touch points** (`touchpadPrimary`, `touchpadSecondary`) and a **single binary mechanical click switch** (`touchpadButton`), gestures map as follows:

| MacBook Trackpad Gesture | Status | How DualSenseTrackpad Handles It | Notes / Hardware Constraint |
|---|---|---|---|
| **1-finger pointer move** (relative + acceleration) | **Matched** | Physical mm-scaled nonlinear acceleration curve matching macOS precision-to-flick feel | Isotropically compensates for DualSense's ~52×23mm aspect ratio |
| **Absolute pad-to-screen mode** | **Extra** | Maps full pad (with configurable edge margin) directly to the active display | Toggle via `L3 + R3` or Menu Bar / Settings |
| **1-finger tap to click / double-tap** | **Matched** | Short stationary tap emits click (`clickCount` 1–3) | Toggleable in Settings |
| **Physical pad click & click-drag** | **Matched** | `touchpadButton` presses left mouse down; drag moves pointer with `.leftMouseDragged` | Full drag support across windows/text |
| **Tap-and-drag** | **Matched** | Tap then quickly touch & move (or briefly hold) drags with `.leftMouseDown` until lift | Toggleable in Settings |
| **2-finger tap / click = Right-click** | **Matched** | 2-finger tap (or physical click with 2 fingers down) sends secondary click | Physical 2-finger click is immediate (0ms delay) |
| **2-finger smooth scroll + momentum** | **Matched** | Continuous pixel `CGEvent` scroll with `scrollPhase` + 120Hz `momentumPhase` inertia | Respects macOS Natural Scrolling (`com.apple.swipescrolldirection`) |
| **2-finger horizontal swipe (Back/Forward)** | **Matched** | Smooth phased horizontal scroll drives Safari/Chrome/Finder page curtain natively; optional discrete Navigation Swipe mode (`kIOHIDEventTypeNavigationSwipe` / `Cmd+[/]`) | Selectable in Settings |
| **2-finger pinch to zoom** | **Matched** | Logarithmic separation ratio mapped to native `CGEvent` magnify (`kIOHIDEventTypeZoom`) | Public `Cmd++` / `Cmd+-` fallback in Keyboard Shortcuts mode |
| **2-finger double-tap = Smart Zoom** | **Matched** | Sends native `kIOHIDEventTypeZoomToggle` | Public `Cmd+0` fallback in Keyboard Shortcuts mode |
| **3-finger swipe up = Mission Control** | **Emulated** | Hold **L1** + 2-finger swipe up drives live DockSwipe progress; release to pick any window with 1 finger + tap | DualSense hardware reports max 2 simultaneous fingers; `Control+Up` fallback available |
| **3-finger swipe down = App Exposé** | **Emulated** | Hold **L1** + 2-finger swipe down drives live DockSwipe progress | `Control+Down` fallback available |
| **3-finger left/right = Switch Spaces** | **Emulated** | Hold **L1** + 2-finger swipe left/right drives live horizontal DockSwipe | `Control+Left/Right` fallback available |
| **3-finger App Switcher scrub (`Cmd+Tab`)** | **Emulated** | Hold **R1** (or set L1 horizontal default) + 2-finger horizontal drag holds `Cmd`, steps `Tab`/`Shift+Tab`, releases on lift | Selects highlighted app when fingers or modifier lift |
| **2-finger rotate** | **Not yet implemented** | Hardware supports 2 contacts; can be added via `kIOHIDEventTypeRotation` (`5`) | Good starter PR for contributors |
| **True unassisted 3/4/5-finger gestures** (native 3-finger drag, 4-finger Show Desktop / Launchpad pinch without modifier) | **Impossible** | Cannot be sensed without a button modifier | DualSense touchpad hardware & `GCDualSenseGamepad` report at most 2 simultaneous touch slots |
| **Force Click / Look Up / variable click pressure** | **Impossible** | Not supported | DualSense `touchpadButton` is a binary mechanical switch with no surface pressure (z-force) sensor |
| **Dead-center stationary touch at exact `(0.0, 0.0)`** | **SDK quirk** | Treated as finger-lifted until coordinates move off exact zero | `GameController` exposes no explicit "touch active" boolean — lifted fingers report `(0, 0)` |

---

## Fluid Gesture Investigation Findings

A key goal of this project was investigating whether macOS's native finger-following gesture animations (Mission Control, App Exposé, Space transitions, smooth Pinch-to-Zoom) can be driven from user space without kernel extensions or disabling SIP.

### Approaches Evaluated

1. **Virtual Multitouch Trackpad (`IOHIDUserDevice` / DriverKit `HIDDriverKit`) — Not viable for self-built open-source apps without SIP disabled**:
   - Creating a virtual HID device on macOS requires Apple's restricted `com.apple.developer.hid.virtual.device` entitlement (or DriverKit `com.apple.developer.driverkit.family.hid.device` + notarized system extension), which Apple grants only per-team on special request. Without an Apple-signed provisioning profile, macOS AMFI kills the process unless SIP is disabled.
   - Furthermore, macOS's built-in 3/4-finger gesture recognizer lives inside WindowServer's private Apple Multitouch pipeline (`MultitouchSupport`), not generic USB HID touchpads — standard HID digitizer descriptors do not unlock native Mission Control / Space swipe animations.

2. **Private User-Space `CGEvent` Gesture / DockControl Synthesis — Chosen Primary Backend**:
   - macOS routes trackpad gestures through user-space-injectable `CGEvent`s carrying undocumented field indices (documented by WebKit's `CoreGraphicsTestSPI.h` and MIT projects like `oomol-lab/dockswipe` and `Dananz/mooz`):
     - **Pinch-to-Zoom**: `CGEvent` type `29` (`NSEventTypeGesture`), field `110 = 8` (`kIOHIDEventTypeZoom`), field `113 = magnification`, field `132 = phase`.
     - **Smart Zoom**: `CGEvent` type `29`, field `110 = 22` (`kIOHIDEventTypeZoomToggle`).
     - **Navigation Swipe**: `CGEvent` type `29`, field `110 = 16` (`kIOHIDEventTypeNavigationSwipe`), field `115 = swipeMask` (`4` Back / `8` Forward), field `132 = phase`.
     - **Fluid Dock Swipes (Mission Control, App Exposé, Spaces)**: Paired companion event (type `29`, field `41 = 33231`) + DockControl event (type `30`, field `110 = 23` `kIOHIDEventTypeDockSwipe`, field `123 = axis` `1` horizontal / `2` vertical, field `124 = cumulative progress`, field `135 = Float32(progress).bitPattern`, field `129/130 = velocity`, field `132/134 = phase`, field `139 = FLT_TRUE_MIN`), posted to `.cgSessionEventTap` with an `ended`-event safety resend guard to prevent stuck Dock animations under load.
   - Works purely from user space with standard **Accessibility** permission — no driver, no kext, and SIP stays fully enabled.

3. **Public-API Keyboard Shortcut Fallback — Built-In Toggle**:
   - Because private `CGEvent` fields are undocumented and can change in future macOS releases (for example, macOS 27 betas stopped honoring the legacy `CGEvent` dock-swipe fields unless an `IOHIDEvent` is attached via private SkyLight `SLEventSetIOHIDEvent`), DualSenseTrackpad includes a **System Gesture Backend** toggle in Settings:
     - **Fluid Trackpad Gestures (Private CGEvent)** *(Default — macOS 14–26)*
     - **Keyboard Shortcuts Fallback (Public API)** *(Uses `Control+Up`, `Control+Down`, `Control+Left/Right`, `Cmd+[/]`, `Cmd++/-`, `Cmd+0`)*

---

## Architecture

```
Sources/
├── TrackpadCore/                  # Pure Swift library (zero Apple framework imports; builds & tests on macOS + Linux)
│   ├── Geometry.swift             # Normalized 2D coordinates & DualSense 52x23mm physical geometry
│   ├── TouchSample.swift          # Timestamped dual-finger & button input snapshot
│   ├── TrackpadSettings.swift     # Codable settings model
│   ├── TrackpadAction.swift       # Pure output commands (cursor, clicks, phased scroll, fluid gestures)
│   ├── AccelerationCurve.swift    # macOS-like nonlinear cursor acceleration & absolute mapping
│   ├── MomentumScroller.swift     # Exponential-decay inertial scroll physics
│   └── TrackpadEngine.swift       # Full multi-touch & gesture recognition state machine
└── DualSenseTrackpad/             # Thin macOS 14+ platform shell
    ├── DualSenseTrackpadApp.swift # SwiftUI MenuBarExtra + Settings window
    ├── AppCoordinator.swift       # Connects GameController -> TrackpadEngine -> EventInjector + 120Hz tick
    ├── ControllerManager.swift    # GCDualSenseGamepad background event monitor
    ├── EventInjector.swift        # Public CGEvent pointer, click, phased scroll, and shortcut injection
    ├── FluidGestureInjector.swift # Private CGEvent fluid DockSwipe, Magnify, SmartZoom, NavSwipe synthesis
    ├── AccessibilityManager.swift # AXIsProcessTrusted detection, prompt & live polling
    ├── SystemScrollPreferences.swift # Observes macOS com.apple.swipescrolldirection
    ├── SettingsStore.swift        # UserDefaults JSON persistence
    └── Views/
        ├── MenuBarContentView.swift
        └── SettingsView.swift
Tests/
└── TrackpadCoreTests/             # 36 XCTest unit tests covering all gestures, physics, and edge cases
```

---

## Contributing

Contributions, bug reports, hardware-tuning feedback, and PRs are very welcome!

### Getting Started

1. Fork the repository and clone it locally.
2. Run `swift test` to make sure all unit tests in `TrackpadCoreTests` pass (works on macOS and Linux — no DualSense controller needed for core engine changes!).
3. Keep gesture recognition, thresholds, and physics inside `TrackpadCore` with unit test coverage so logic remains deterministic and hardware-independent.
4. Keep `DualSenseTrackpad` thin and focused on macOS framework integration (`GameController`, `CoreGraphics`, `SwiftUI`).

### Ideas for Future Contributions

- Hardware tuning of acceleration curves, pinch sensitivity, and DockSwipe progress scale on physical DualSense hardware across different macOS versions (Sonoma / Sequoia / Tahoe).
- Two-finger rotation (`kIOHIDEventTypeRotation`) for Preview, Photos, and design apps.
- Optional macOS 27+ `SLEventSetIOHIDEvent` DockSwipe bridge with runtime `dlsym` fallback.
- Custom controller button mapping for non-touchpad buttons (e.g., D-pad media/volume, face buttons) and per-app gesture rules.

---

## Acknowledgments & License

- Private macOS `CGEvent` gesture field conventions were studied from public documentation and MIT/BSD-licensed community references including WebKit's `CoreGraphicsTestSPI.h`, [`oomol-lab/dockswipe`](https://github.com/oomol-lab/dockswipe) (MIT), [`Dananz/mooz`](https://github.com/Dananz/mooz) (MIT), and [`LinearMouse`](https://github.com/linearmouse/linearmouse) (MIT). All source code in this repository is written cleanly from scratch.
- Licensed under the **MIT License** — see [`LICENSE`](LICENSE) for details.
