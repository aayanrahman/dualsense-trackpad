#if os(macOS)
import Combine
import Foundation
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
