#if os(macOS)
import os

/// Lightweight unified logging for diagnosing controller attachment, gesture recognition,
/// and active gesture injection backend via:
/// `/usr/bin/log stream --predicate 'subsystem == "com.aayanrahman.DualSenseTrackpad"' --level info`
enum AppLog {
    static let subsystem = "com.aayanrahman.DualSenseTrackpad"
    static let controller = Logger(subsystem: subsystem, category: "controller")
    static let gesture = Logger(subsystem: subsystem, category: "gesture")
    static let backend = Logger(subsystem: subsystem, category: "backend")
}
#endif
