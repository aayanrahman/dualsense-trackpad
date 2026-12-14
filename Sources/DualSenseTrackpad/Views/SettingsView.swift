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
                            .foregroundStyle(accessibility.isTrusted ? .green : .orange)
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

            Section("Cursor & Pointing") {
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

                Toggle("Absolute Mode (Full Pad -> Full Screen)", isOn: $settingsStore.settings.absoluteMode)
                if settingsStore.settings.absoluteMode {
                    LabeledContent("Edge Margin (\(Int(settingsStore.settings.absoluteModeMargin * 100))%)") {
                        Slider(value: $settingsStore.settings.absoluteModeMargin, in: 0.0...0.15, step: 0.01)
                            .frame(width: 180)
                    }
                }
            }

            Section("Scrolling & Two-Finger Gestures") {
                LabeledContent("Scroll Speed (\(settingsStore.settings.scrollSpeed, specifier: "%.2f")x)") {
                    Slider(value: $settingsStore.settings.scrollSpeed, in: 0.2...3.0, step: 0.05)
                        .frame(width: 180)
                }

                Toggle("Smooth Scroll Momentum / Inertia", isOn: $settingsStore.settings.momentumEnabled)
                if settingsStore.settings.momentumEnabled {
                    LabeledContent("Momentum Friction (\(settingsStore.settings.momentumFriction, specifier: "%.1f"))") {
                        Slider(value: $settingsStore.settings.momentumFriction, in: 2.0...8.0, step: 0.2)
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

                Picker("Back / Forward Swipe", selection: $settingsStore.settings.twoFingerSwipeMode) {
                    ForEach(TwoFingerSwipeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Section("Emulated Three-Finger Gestures") {
                Picker("3-Finger Emulation Modifier", selection: $settingsStore.settings.threeFingerModifier) {
                    ForEach(ModifierButton.allCases) { btn in
                        Text(btn.displayName).tag(btn)
                    }
                }

                Picker("3-Finger Horizontal Default", selection: $settingsStore.settings.threeFingerHorizontalMode) {
                    ForEach(ThreeFingerHorizontalMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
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

                Text("Hold the 3-finger modifier + 2 fingers: swipe up for Mission Control, down for App Expose, left/right to switch Spaces (or scrub Cmd+Tab). Use Keyboard Shortcuts Fallback if private gesture events change on a future macOS release.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Controller Combos") {
                LabeledContent("Toggle Absolute Mode", value: "L3 + R3")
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
        .frame(width: 500, height: 640)
    }
}
#endif
