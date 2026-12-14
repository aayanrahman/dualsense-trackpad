# DualSenseTrackpad

**Turn your PS5 DualSense controller into a native MacBook trackpad for macOS.**

[![License: MIT](https://img.shields.io/github/license/aayanrahman/dualsense-trackpad)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](https://github.com/aayanrahman/dualsense-trackpad/releases/latest)
[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](Package.swift)
[![Latest Release](https://img.shields.io/github/v/release/aayanrahman/dualsense-trackpad)](https://github.com/aayanrahman/dualsense-trackpad/releases/latest)

**[Download Latest Release (Universal macOS `.app`)](https://github.com/aayanrahman/dualsense-trackpad/releases/latest)**

---

## Why

Most gamepad-to-mouse tools feel like an analog stick pretending to be a mouse. **DualSenseTrackpad** treats the DualSense's capacitive touchpad like an Apple trackpad:

- **MacBook-feel pointing**: Relative speed-based cursor tracking with a nonlinear physical-millimeter acceleration curve (precise for small adjustments, fast across displays).
- **Coasting momentum scroll**: Continuous 2-axis pixel scrolling with 120 Hz inertial coasting, velocity acceleration, and macOS Natural Scrolling support.
- **Full macOS gesture set**: Mission Control, App Exposé, Spaces, Show Desktop, Launchpad/Apps, Pinch-to-Zoom, Rotate, Smart Zoom, Look Up, Force Click, Notification Center, and App Switcher scrubbing.
- **Native, free, and open source**: Pure Swift menu bar app, zero third-party dependencies, zero telemetry, no kernel extensions, and SIP stays enabled.

---

## Install

1. Download **`DualSenseTrackpad-<version>.zip`** (universal Apple Silicon + Intel) from [**Releases**](https://github.com/aayanrahman/dualsense-trackpad/releases/latest).
   - Not **Source code (zip)**: that one has no app inside, only the Swift sources.
2. Unzip the archive and move **`DualSenseTrackpad.app`** into `/Applications`.
3. **First launch** *(required because builds are ad-hoc signed and not notarized yet)*:
   - Double-click `DualSenseTrackpad.app`. macOS says it can't verify the app; click **Done**.
   - Open **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to DualSenseTrackpad. Confirm with your password. Apple explains this in [Open a Mac app from an unknown developer](https://support.apple.com/en-ca/102482).
   - On macOS 15 and later, right-click → **Open** no longer skips this check, so use **Open Anyway**.
   - Prefer Terminal? This clears the download flag so the app opens normally:
     ```bash
     xattr -dr com.apple.quarantine /Applications/DualSenseTrackpad.app
     ```
4. Grant **Accessibility** permission when prompted (or enable **DualSenseTrackpad** in **System Settings → Privacy & Security → Accessibility**).
5. Connect your **PS5 DualSense** via **USB-C** or **Bluetooth** *(DualShock 4 touchpads also work via Apple's `GameController` framework)*.

> **Updating to a new release:** Because ad-hoc signed builds get a new code signature on each release, macOS TCC does not carry over Accessibility permission automatically. After replacing `DualSenseTrackpad.app`, open **System Settings → Privacy & Security → Accessibility**, toggle **DualSenseTrackpad** off and back on (or remove and re-add it).

---

## Gestures

### One Finger

| Input | Action |
|---|---|
| Slide | Relative cursor movement with nonlinear acceleration |
| Tap / Double-tap / Triple-tap | Left-click / double-click / triple-click |
| Press pad button + slide | Click-and-drag |
| Tap, then immediately touch & slide | Tap-and-a-half drag *(optional Drag Lock in Settings)* |
| Hold pad click stationary (~0.5 s) | Force Click / Quick Look |
| Click bottom-right / bottom-left corner | Secondary click *(optional in Settings)* |

### Two Fingers

| Input | Action |
|---|---|
| Tap or physical click | Right-click (Secondary click) |
| Slide vertically / horizontally | Smooth 2-axis scroll with 120 Hz coasting momentum |
| Pinch / spread | Zoom out / zoom in |
| Orbit two fingers | Rotate |
| Double-tap | Smart Zoom |
| Horizontal swipe | Swipe between pages *(Back / Forward)* |
| Swipe left from right edge | Toggle Notification Center |

### Three- & Four-Finger Gestures + Controller Combos

The DualSense touchpad hardware (and Apple's `GCDualSenseGamepad` API) tracks **at most two simultaneous touches**, so **L1** acts as a virtual third finger and **L1 + R1** acts as a virtual fourth finger (all modifiers are configurable in Settings).

| Input | Action |
|---|---|
| **L1** + 2-finger swipe up | Mission Control |
| **L1** + 2-finger swipe down | App Exposé |
| **L1** + 2-finger swipe left / right | Switch Spaces *(or Swipe Between Pages / App Switcher in Settings)* |
| **L1** + 2-finger spread | Show Desktop |
| **L1** + 2-finger pinch in | Launchpad / Apps |
| **L1** + 2-finger tap | Look Up & Data Detectors |
| **L1** + 2-finger drag | Three-Finger Drag *(when enabled in Settings)* |
| **L1 + R1** + 2-finger gestures | 4-finger system gestures *(keeps Mission Control / Spaces active when Three-Finger Drag is on)* |
| **R1** + 2-finger horizontal drag | App Switcher scrub (`Cmd+Tab`, release to select) |
| **L1** + physical pad click | Force Click / Quick Look |
| **Hold L3 + R3 (1 s)** | Toggle Absolute Mode *(maps full pad to active display; default is Relative)* |
| **Create + Options** | Pause / Resume trackpad |

---

## Settings

Click the menu bar icon and open **Settings** to customize:

- **Point & Click**: Cursor sensitivity, acceleration, tap-to-click, tap-and-drag, Drag Lock, secondary click mode (two-finger or bottom corner), Look Up, Force Click, Three-Finger Drag, and Absolute Mode.
- **Scroll & Zoom**: Scroll speed, momentum toggle, momentum strength & friction, Natural Scrolling mode (follow macOS, always natural, or always traditional), Pinch-to-Zoom, Smart Zoom, and Two-Finger Rotate.
- **More Gestures**: Notification Center edge swipe, 2-finger Back/Forward mode, 3-finger / 4-finger / App Switcher modifier buttons, and System Gesture Backend (**Standard macOS Actions** by default, or **Fluid Trackpad Gestures (Experimental)**).

---

## Troubleshooting

- **No cursor movement or clicks**: Re-grant Accessibility permission in **System Settings → Privacy & Security → Accessibility** (toggle DualSenseTrackpad off and back on, or remove it with `−` and re-add `/Applications/DualSenseTrackpad.app`).
- **Buttons work but the cursor never moves (Bluetooth)**: Over Bluetooth the controller can stay in a basic mode that sends no touchpad data. Since v0.1.1 the app switches it into full mode each time it connects; update to the latest release. On v0.1.0, connecting over USB-C works around it.
- **System gestures beep instead of switching Spaces / App Exposé**: Verify that macOS shortcuts are enabled in **System Settings → Keyboard → Keyboard Shortcuts → Mission Control** (`Mission Control`, `Application windows`, `Move left a space`, `Move right a space`).
- **Live diagnostics**: Stream controller, gesture, and action logs in Terminal or Console.app. Use the full `/usr/bin/log` path, because zsh (the default macOS shell) has its own `log` builtin that rejects these arguments:

```bash
/usr/bin/log stream --predicate 'subsystem == "com.aayanrahman.DualSenseTrackpad"' --level info
```

---

## Build from Source

Requires **macOS 14+** and **Swift 5.9+** (Xcode 15+ or Command Line Tools).

```bash
# Build an ad-hoc signed .app bundle in dist/DualSenseTrackpad.app
./scripts/bundle-app.sh
open dist/DualSenseTrackpad.app

# Build a universal (arm64 + x86_64) release bundle with an explicit version
./scripts/bundle-app.sh --universal --version 0.1.0

# Or build and run directly with SwiftPM
swift build -c release
swift run -c release DualSenseTrackpad
```

Run the unit test suite (53 tests in `TrackpadCoreTests`; runs on macOS or Linux with no controller required):

```bash
swift test
```

---

## How It Works

DualSenseTrackpad is split into two targets:

- **`TrackpadCore`** (`Sources/TrackpadCore/`): Pure Swift library with zero Apple framework imports. Contains the `DualSenseTouchFilter` (filters single-axis-zero lift/landing transients from `GameController`), nonlinear physical-mm `AccelerationCurve`, 65 ms rolling-window `MomentumScroller`, `KeyStrokeSynthesizer`, and the multi-touch `TrackpadEngine` state machine.
- **`DualSenseTrackpad`** (`Sources/DualSenseTrackpad/`): Thin macOS 14+ shell using `GameController` (`GCDualSenseGamepad`) for background touchpad input, `CoreGraphics` (`CGEvent`) and `AppKit`/`ApplicationServices` for pointer, scroll, and gesture injection, and SwiftUI `MenuBarExtra` for the UI.

---

## Roadmap

- **Fluid finger-following gestures on macOS 27+**: Bring live finger-tracking Mission Control, App Exposé, and Space swipe animations to macOS 27+ (currently available as an opt-in Experimental backend while deterministic macOS actions remain the reliable default).
- **Per-app profiles & custom button mappings**: Map D-pad or face buttons to media, volume, or app-specific shortcuts.
- **Notarized releases**: Optional Developer ID signing and notarization support is already wired into `.github/workflows/release.yml` once signing credentials are configured.

---

## Contributing

Bug reports, hardware-tuning feedback, and PRs are welcome. Keep gesture recognition and physics inside `TrackpadCore` with unit tests (`swift test`), and keep `DualSenseTrackpad` thin around macOS system APIs.

---

## License

Licensed under the **MIT License** — see [`LICENSE`](LICENSE) for details.
