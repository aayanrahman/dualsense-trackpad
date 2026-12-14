#if os(macOS)
import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep DualSenseTrackpad as a menu bar utility even when launched directly via `swift run`.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct DualSenseTrackpadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        MenuBarExtra("DualSense Trackpad", systemImage: coordinator.menuBarIconName) {
            MenuBarContentView(coordinator: coordinator)
        }
        .menuBarExtraStyle(.window)

        Window("DualSense Trackpad Settings", id: "settings") {
            SettingsView(
                settingsStore: coordinator.settingsStore,
                accessibility: coordinator.accessibility
            )
        }
        .windowResizability(.contentSize)
    }
}
#endif
