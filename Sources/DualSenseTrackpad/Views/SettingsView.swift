#if os(macOS)
import SwiftUI
import TrackpadCore

public struct SettingsView: View {
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var accessibility: AccessibilityManager

    public init(settingsStore: SettingsStore, accessibility: AccessibilityManager) {
        self.settingsStore = settingsStore
        self.accessibility = accessibility
    }

    public var body: some View {
        Form {
            Section("Status & Permissions") {
                Toggle("Pause Trackpad Input", isOn: $settingsStore.settings.isPaused)

                LabeledContent("Accessibility Access") {
                    HStack(spacing: 8) {
                        Image(systemName: accessibility.isTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(accessibility.isTrusted ? Color.green : Color.orange)
                        Text(accessibility.isTrusted ? "Granted" : "Required")
                            .foregroundStyle(accessibility.isTrusted ? Color.primary : Color.orange)
                        if !accessibility.isTrusted {
                            Button("Grant...") {
                                accessibility.openSystemSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("Point & Click") {
                LabeledContent("Sensitivity (\(settingsStore.settings.sensitivity, specifier: "%.2f")x)") {
                    Slider(value: $settingsStore.settings.sensitivity, in: 0.2...3.0, step: 0.05)
                        .frame(width: 180)
                }

                LabeledContent("Acceleration (\(settingsStore.settings.acceleration, specifier: "%.2f"))") {
                    Slider(value: $settingsStore.settings.acceleration, in: 0.0...2.0, step: 0.05)
                        .frame(width: 180)
                }

                Toggle("Tap to Click (1-finger left, 2-finger right)", isOn: $settingsStore.settings.tapToClickEnabled)
                Toggle("Tap and Drag", isOn: $settingsStore.settings.tapToDragEnabled)
                    .disabled(!settingsStore.settings.tapToClickEnabled)
                Toggle("Drag Lock (tap again to drop)", isOn: $settingsStore.settings.tapToDragLockEnabled)
                    .disabled(!settingsStore.settings.tapToClickEnabled || !settingsStore.settings.tapToDragEnabled)

                Picker("Secondary Click", selection: $settingsStore.settings.secondaryClickMode) {
                    ForEach(SecondaryClickMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Look Up & Data Detectors (3-finger tap)", isOn: $settingsStore.settings.lookUpEnabled)
                Toggle("Force Click / Quick Look (0.5s hold-click or modifier+click)", isOn: $settingsStore.settings.forceClickEnabled)
                Toggle("Three-Finger Drag (Accessibility)", isOn: $settingsStore.settings.threeFingerDragEnabled)

                Toggle("Absolute Mode (Full Pad -> Full Screen)", isOn: $settingsStore.settings.absoluteMode)
                if settingsStore.settings.absoluteMode {
                    LabeledContent("Edge Margin (\(Int(settingsStore.settings.absoluteModeMargin * 100))%)") {
                        Slider(value: $settingsStore.settings.absoluteModeMargin, in: 0.0...0.15, step: 0.01)
                            .frame(width: 180)
                    }
                }
            }

            Section("Scroll & Zoom") {
                LabeledContent("Scroll Speed (\(settingsStore.settings.scrollSpeed, specifier: "%.2f")x)") {
                    Slider(value: $settingsStore.settings.scrollSpeed, in: 0.2...3.0, step: 0.05)
                        .frame(width: 180)
                }

                Toggle("Smooth Scroll Momentum / Inertia", isOn: $settingsStore.settings.momentumEnabled)
                if settingsStore.settings.momentumEnabled {
                    LabeledContent("Momentum Strength (\(settingsStore.settings.momentumStrength, specifier: "%.2f")x)") {
                        Slider(value: $settingsStore.settings.momentumStrength, in: 0.2...2.5, step: 0.05)
                            .frame(width: 180)
                    }

                    LabeledContent("Momentum Friction (\(settingsStore.settings.momentumFriction, specifier: "%.1f"))") {
                        Slider(value: $settingsStore.settings.momentumFriction, in: 1.5...8.0, step: 0.2)
                            .frame(width: 180)
                    }
                }

                Picker("Natural Scrolling", selection: $settingsStore.settings.naturalScrollingMode) {
                    ForEach(NaturalScrollingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Pinch to Zoom", isOn: $settingsStore.settings.pinchToZoomEnabled)
                if settingsStore.settings.pinchToZoomEnabled {
                    LabeledContent("Pinch Sensitivity (\(settingsStore.settings.pinchSensitivity, specifier: "%.2f")x)") {
                        Slider(value: $settingsStore.settings.pinchSensitivity, in: 0.3...2.5, step: 0.05)
                            .frame(width: 180)
                    }
                }

                Toggle("Two-Finger Double-Tap Smart Zoom", isOn: $settingsStore.settings.smartZoomEnabled)

                Toggle("Two-Finger Rotate", isOn: $settingsStore.settings.rotateEnabled)
                if settingsStore.settings.rotateEnabled {
                    LabeledContent("Rotate Sensitivity (\(settingsStore.settings.rotateSensitivity, specifier: "%.2f")x)") {
                        Slider(value: $settingsStore.settings.rotateSensitivity, in: 0.3...2.5, step: 0.05)
                            .frame(width: 180)
                    }
                }
            }

            Section("More Gestures (3 & 4-Finger Emulation)") {
                Picker("2-Finger Back / Forward Swipe", selection: $settingsStore.settings.twoFingerSwipeMode) {
                    ForEach(TwoFingerSwipeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Notification Center (2-finger swipe left from right edge)", isOn: $settingsStore.settings.notificationCenterEnabled)

                Picker("3-Finger Modifier", selection: $settingsStore.settings.threeFingerModifier) {
                    ForEach(ModifierButton.allCases) { btn in
                        Text(btn.displayName).tag(btn)
                    }
                }

                Picker("3-Finger Horizontal Action", selection: $settingsStore.settings.threeFingerHorizontalMode) {
                    ForEach(ThreeFingerHorizontalMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Picker("4-Finger System Gesture Modifier", selection: $settingsStore.settings.fourFingerModifier) {
                    ForEach(ModifierButton.allCases) { btn in
                        Text(btn.displayName).tag(btn)
                    }
                }

                Picker("App Switcher Scrub Modifier", selection: $settingsStore.settings.appSwitcherModifier) {
                    ForEach(ModifierButton.allCases) { btn in
                        Text(btn.displayName).tag(btn)
                    }
                }

                Picker("System Gesture Backend", selection: $settingsStore.settings.gestureBackend) {
                    ForEach(GestureBackend.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }

                Text("Hold the 3-finger or 4-finger modifier + 2 fingers: swipe up for Mission Control, down for App Expose, left/right for Spaces, spread for Show Desktop, pinch in for Apps/Launchpad, or tap for Look Up. Standard macOS Actions is recommended on macOS 27+; Experimental Fluid still fires the deterministic action on commit when unverified.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Controller Combos") {
                LabeledContent("Toggle Absolute Mode", value: "Hold L3 + R3 (1s)")
                LabeledContent("Toggle Pause", value: "Create + Options")
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        settingsStore.resetToDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 700)
    }
}
#endif
