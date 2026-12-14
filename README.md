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

## Install

1. Download the latest `DualSenseTrackpad-<version>.zip` (universal Apple Silicon + Intel) from [**Releases**](https://github.com/aayanrahman/dualsense-trackpad/releases).
   - *(Optional)* Verify the checksum with `shasum -a 256 -c DualSenseTrackpad-<version>.zip.sha256`.
2. Unzip the archive and move **`DualSenseTrackpad.app`** into `/Applications`.
3. **First launch** (required because builds are currently ad-hoc signed and not yet notarized by Apple):
   - **Right-click** (or Control-click) `DualSenseTrackpad.app` in `/Applications` and choose **Open**, then click **Open** in the dialog.
   - On macOS Sequoia / Tahoe+ if macOS blocks the launch, open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to `DualSenseTrackpad`.
4. Grant **Accessibility** permission when prompted (or open **System Settings → Privacy & Security → Accessibility** and enable **DualSenseTrackpad**). The menu bar icon activates immediately once granted.

> **Updating to a new release:** Because ad-hoc signed builds receive a new code signature on each release, macOS TCC will not carry over Accessibility permission automatically. After replacing `DualSenseTrackpad.app` with a newer build, open **System Settings → Privacy & Security → Accessibility**, toggle **DualSenseTrackpad** off and back on (or remove it with `−` and re-add `/Applications/DualSenseTrackpad.app`).

---

## Build & Run

### Option 1: Build a `.app` bundle (Recommended)

Building an ad-hoc signed `.app` bundle lets macOS Accessibility permissions persist cleanly across launches and keeps the app out of the Dock (`LSUIElement = true`).

```bash
./scripts/bundle-app.sh
open dist/DualSenseTrackpad.app
```

To build a universal (`arm64` + `x86_64`) bundle with an explicit version:

```bash
./scripts/bundle-app.sh --universal --version 0.2.0
```

> **Cutting a GitHub Release:** Pushing a version tag matching `v*` (e.g., `git tag v0.2.0 && git push origin v0.2.0`) runs `.github/workflows/release.yml` on `macos-latest` to test, build a universal `.app`, sign it (Developer ID + hardened runtime + notarization/stapling automatically when `MACOS_CERT_P12`, `MACOS_CERT_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID`, and `APPLE_APP_PASSWORD` repository secrets are configured; ad-hoc signed otherwise), zip it with `ditto`, generate a `.sha256` file, and publish both to a GitHub Release.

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
| Emulated 4-finger system gestures | Hold **L1 + R1** + 2 fingers on touchpad | Yes (Settings) |
| App Switcher scrub (`Cmd+Tab`) | Hold **R1** + 2-finger horizontal drag | Yes (Settings) |
| Force Click / Quick Look | Hold touchpad click stationary (~0.5s) or **L1 + click** | Toggleable in Settings |
| Toggle Absolute Mode | **Hold L3 + R3 for 1 second** (default: Relative) | Also in Menu Bar / Settings |
| Pause / Resume trackpad | Press **Create + Options** together | Also in Menu Bar / Settings |

---

## MacBook Trackpad Gesture Compatibility

Because the PS5 DualSense capacitive sensor and Apple's `GCDualSenseGamepad` API expose **at most 2 simultaneous touch points** (`touchpadPrimary`, `touchpadSecondary`) and a **single binary mechanical click switch** (`touchpadButton`), every gesture from **System Settings → Trackpad** (and Accessibility Trackpad Options) is mapped as follows:

| macOS Trackpad Gesture | Native / Emulated | DualSense Input (Default) | Injection Path (Fluid → Fallback) |
|---|---|---|---|
| **1-finger pointer move** (relative + acceleration) | **Native** | 1-finger slide (default mode) | `CGEvent` `.mouseMoved` with isotropic mm-scaled nonlinear acceleration |
| **Absolute pad-to-screen mode** | **Extra** | Hold **L3 + R3** (1s) or Menu Bar / Settings | `CGEvent` `.mouseMoved` mapped to active display with edge margin |
| **Tap to click / double- / triple-tap** | **Native** | 1-finger tap (1–3x) | `CGEvent` `.leftMouseDown` + `.leftMouseUp` |
| **Click-and-drag** | **Native** | Press physical touchpad button + slide | `CGEvent` `.leftMouseDown` → `.leftMouseDragged` → `.leftMouseUp` |
| **Tap-and-a-half drag (+ optional Drag Lock)** | **Native** | Tap, then immediately touch & drag *(optional Drag Lock holds until next tap/click)* | `CGEvent` `.leftMouseDown` → `.leftMouseDragged` → `.leftMouseUp` |
| **Secondary click (Right-click)** | **Native** | 2-finger tap / 2-finger click *(or Bottom-Right / Bottom-Left corner click in Settings)* | `CGEvent` `.rightMouseDown` + `.rightMouseUp` |
| **Look Up & Data Detectors (3-finger tap)** | **Emulated** | Hold **L1** + 2-finger tap | `Control + Command + D` |
| **Force Click / Quick Look** | **Emulated** | Hold touchpad click stationary (~0.5s) or **L1 + click** | `Control + Command + D` |
| **Three-Finger Drag** *(Accessibility)* | **Emulated** | Hold **L1** + 2-finger drag *(when enabled in Settings; 4-finger modifier still drives Spaces/Mission Control)* | `CGEvent` `.leftMouseDown` → `.leftMouseDragged` → `.leftMouseUp` |
| **2-finger scroll + momentum + natural direction** | **Native** | 2-finger slide (vertical & horizontal) with velocity acceleration and 65ms-window momentum | Continuous pixel `CGEvent` scroll with `CGScrollPhase` + 120Hz `CGMomentumScrollPhase` |
| **Pinch to zoom in/out** | **Native** | 2-finger pinch / spread | `CGEvent` type 29 `kIOHIDEventTypeZoom` (8) → `Cmd++` / `Cmd+-` |
| **Smart Zoom** | **Native** | 2-finger double-tap | `CGEvent` type 29 `kIOHIDEventTypeZoomToggle` (22) → `Cmd+0` |
| **Rotate** | **Native** | 2 fingers orbiting around each other | `CGEvent` type 29 `kIOHIDEventTypeRotation` (5) → `Cmd+L` / `Cmd+R` |
| **Swipe between pages (2-finger)** | **Native** | 2-finger horizontal swipe (phased scroll or discrete nav swipe) | Phased horizontal scroll or `kIOHIDEventTypeNavigationSwipe` (16) → `Cmd+[/]` |
| **Swipe between pages (3-finger variant)** | **Emulated** | Hold **L1** + 2-finger horizontal swipe *(when 3-Finger Horizontal = Swipe Between Pages)* | `kIOHIDEventTypeNavigationSwipe` (16) → `Cmd+[/]` |
| **Notification Center** | **Native** | 2-finger swipe left starting from right edge of pad | Menu-bar clock click via Accessibility coordinates (cursor restored) → `Fn+N` |
| **Mission Control (3/4-finger swipe up)** | **Emulated** | Hold **L1** (or **L1+R1**) + 2-finger swipe up | macOS 27 `IOHIDEvent` DockSwipe via `SLEventSetIOHIDEvent` (legacy CGEvent on 14–26) → auto-fallback `Control+Up` |
| **App Exposé (3/4-finger swipe down)** | **Emulated** | Hold **L1** (or **L1+R1**) + 2-finger swipe down | macOS 27 `IOHIDEvent` DockSwipe via `SLEventSetIOHIDEvent` → auto-fallback `Control+Down` |
| **Swipe between full-screen apps / Spaces** | **Emulated** | Hold **L1** (or **L1+R1**) + 2-finger swipe left/right | macOS 27 `IOHIDEvent` DockSwipe via `SLEventSetIOHIDEvent` → auto-fallback `Control+Left/Right` |
| **Show Desktop (spread thumb + 3 fingers)** | **Emulated** | Hold **L1** (or **L1+R1**) + 2-finger spread apart | macOS 27 `IOHIDEvent` DockSwipe pinch (`motion=3`, `+progress`) → auto-fallback `F11` |
| **Launchpad / Apps (pinch thumb + 3 fingers)** | **Emulated** | Hold **L1** (or **L1+R1**) + 2-finger pinch together | macOS 27 `IOHIDEvent` DockSwipe pinch (`motion=3`, `-progress`) → auto-fallback open `Apps.app` / `Launchpad.app` |
| **App Switcher scrub (`Cmd+Tab`)** | **Extra** | Hold **R1** + 2-finger horizontal drag *(or set 3-Finger Horizontal = App Switcher)* | Holds `Command`, steps `Tab`/`Shift+Tab`, releases on lift |
| **Variable z-force haptic pressure** | **Hardware limit** | Binary click switch only; Force Click emulated via hold-click / `L1+click` | DualSense `touchpadButton` has no pressure sensor |

---

## Diagnostics (`log stream`)

DualSenseTrackpad logs controller attachment, recognized gestures, and the active gesture backend (e.g. `iohid-skylight`, `legacy-cgevent`, or `keyboard-shortcuts` auto-fallback) using Apple's unified `os.Logger` under subsystem `com.aayanrahman.DualSenseTrackpad`:

```bash
log stream --predicate 'subsystem == "com.aayanrahman.DualSenseTrackpad"' --level info
```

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
└── TrackpadCoreTests/             # 51 XCTest unit tests covering all gestures, physics, and edge cases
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
