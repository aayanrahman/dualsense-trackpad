#if os(macOS)
import AppKit
import ApplicationServices
import Combine
import Foundation

/// Monitors and requests macOS Accessibility (TCC) permission required for CGEvent injection.
@MainActor
public final class AccessibilityManager: ObservableObject {
    @Published public private(set) var isTrusted: Bool

    private var pollTimer: Timer?

    public init() {
        self.isTrusted = AXIsProcessTrusted()
        startPollingIfNeeded()
    }

    /// Stops polling timer cleanly (call on app shutdown).
    public func stop() {
        stopPolling()
    }

    /// Re-checks `AXIsProcessTrusted()` immediately.
    public func refresh() {
        let trusted = AXIsProcessTrusted()
        if trusted != isTrusted {
            isTrusted = trusted
        }
        if trusted {
            stopPolling()
        } else {
            startPollingIfNeeded()
        }
    }

    /// Triggers the native macOS Accessibility permission prompt dialog.
    public func requestPermissionPrompt() {
        let options: CFDictionary = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        isTrusted = trusted
        if !trusted {
            startPollingIfNeeded()
        }
    }

    /// Opens System Settings directly to Privacy & Security -> Accessibility.
    public func openSystemSettings() {
        guard let url = URL(string: "x-apple.systemsettings:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
        startPollingIfNeeded()
    }

    private func startPollingIfNeeded() {
        guard !isTrusted, pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
#endif
