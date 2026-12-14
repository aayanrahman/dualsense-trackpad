#if os(macOS)
import Combine
import Foundation
import os
import TrackpadCore

/// Persists `TrackpadSettings` to `UserDefaults` and publishes live updates for SwiftUI.
@MainActor
public final class SettingsStore: ObservableObject {
    private static let storageKey = "com.aayanrahman.DualSenseTrackpad.settings.v1"

    @Published public var settings: TrackpadSettings {
        didSet {
            if settings != oldValue {
                save()
                onChange?(settings)
            }
        }
    }

    public var onChange: ((TrackpadSettings) -> Void)?

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(TrackpadSettings.self, from: data)
        {
            self.settings = decoded
            // Persist migrated schema (e.g. v1 -> v2 default backend change) immediately so it sticks.
            if let reencoded = try? JSONEncoder().encode(decoded), reencoded != data {
                defaults.set(reencoded, forKey: Self.storageKey)
                AppLog.backend.info(
                    "Migrated saved settings to schema v\(decoded.settingsSchemaVersion, privacy: .public); gestureBackend=\(decoded.gestureBackend.rawValue, privacy: .public)"
                )
            }
        } else {
            self.settings = .default
        }
    }

    public func resetToDefaults() {
        settings = .default
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
#endif
