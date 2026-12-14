#if os(macOS)
import AppKit
import SwiftUI
import TrackpadCore

public struct MenuBarContentView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var controllerManager: ControllerManager
    @ObservedObject var accessibility: AccessibilityManager

    @Environment(\.openWindow) private var openWindow

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
        self.controllerManager = coordinator.controllerManager
        self.accessibility = coordinator.accessibility
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSection

            if !accessibility.isTrusted {
                accessibilityWarning
            }

            Divider()

            Toggle(isOn: $settingsStore.settings.isPaused) {
                Label("Pause Trackpad", systemImage: "pause.circle")
            }
            .toggleStyle(.switch)

            Toggle(isOn: $settingsStore.settings.absoluteMode) {
                Label("Absolute Mode", systemImage: "rectangle.dashed")
            }
            .toggleStyle(.switch)

            Toggle(isOn: $settingsStore.settings.tapToClickEnabled) {
                Label("Tap to Click", systemImage: "hand.tap")
            }
            .toggleStyle(.switch)

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text("3-Finger: \(settingsStore.settings.threeFingerModifier.rawValue) · 4-Finger: \(settingsStore.settings.fourFingerModifier.rawValue)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Combos: Hold L3+R3 (1s) Absolute · Create+Options Pause")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Divider()

            HStack {
                Button("Settings...") {
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(",", modifiers: .command)

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
            Image(systemName: controllerManager.isConnected ? "gamecontroller.fill" : "gamecontroller")
                .font(.title3)
                .foregroundStyle(controllerManager.isConnected ? Color.accentColor : Color.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("DualSense Trackpad")
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(controllerManager.isConnected ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text(controllerManager.isConnected ? controllerManager.controllerName : "Waiting for DualSense...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
    }

    private var accessibilityWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Accessibility Permission Required", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Grant Accessibility access so DualSenseTrackpad can move the pointer and send gestures.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Prompt") {
                    accessibility.requestPermissionPrompt()
                }
                .controlSize(.small)

                Button("Open System Settings") {
                    accessibility.openSystemSettings()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
#endif
