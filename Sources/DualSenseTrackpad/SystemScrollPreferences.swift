#if os(macOS)
import Foundation

/// Reads and observes macOS's system-wide Natural Scrolling preference (`com.apple.swipescrolldirection`).
@MainActor
public final class SystemScrollPreferences {
    public private(set) var isNaturalScrollingEnabled: Bool
    public var onChange: ((Bool) -> Void)?

    private var observer: NSObjectProtocol?

    public init() {
        self.isNaturalScrollingEnabled = Self.readSystemNaturalScrolling()
        self.observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("SwipeScrollDirectionDidChangeNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    public func stop() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
    }

    public func refresh() {
        let current = Self.readSystemNaturalScrolling()
        if current != isNaturalScrollingEnabled {
            isNaturalScrollingEnabled = current
            onChange?(current)
        }
    }

    private static func readSystemNaturalScrolling() -> Bool {
        guard let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain),
              let value = globalDomain["com.apple.swipescrolldirection"] as? Bool
        else {
            // macOS defaults to Natural Scrolling enabled when key is unset.
            return true
        }
        return value
    }
}
#endif
