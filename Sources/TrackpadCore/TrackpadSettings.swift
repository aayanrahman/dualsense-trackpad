/// Controller buttons that can serve as a gesture modifier.
public enum ModifierButton: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    case l1 = "L1"
    case r1 = "R1"
    case l2 = "L2"
    case r2 = "R2"
    case l3 = "L3"
    case r3 = "R3"
    case create = "Create"
    case options = "Options"
    case none = "None"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .l1: return "L1 (Left Bumper)"
        case .r1: return "R1 (Right Bumper)"
        case .l2: return "L2 (Left Trigger)"
        case .r2: return "R2 (Right Trigger)"
        case .l3: return "L3 (Left Stick Press)"
        case .r3: return "R3 (Right Stick Press)"
        case .create: return "Create (Share)"
        case .options: return "Options"
        case .none: return "Disabled"
        }
    }
}

/// How macOS system gestures (Mission Control, App Expose, Spaces, Pinch, Smart Zoom) are injected.
public enum GestureBackend: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Synthesize undocumented macOS CGEvent gesture/DockControl events so animations follow fingers live.
    case fluidPrivateEvents
    /// Use public keyboard shortcuts (Control+Arrows, Cmd+[/], Cmd++/-) with no private CGEvent fields.
    case keyboardShortcuts

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fluidPrivateEvents: return "Fluid Trackpad Gestures (Private CGEvent)"
        case .keyboardShortcuts: return "Keyboard Shortcuts Fallback (Public API)"
        }
    }
}

/// Default action for emulated 3-finger horizontal drag (Modifier + 2 fingers left/right).
public enum ThreeFingerHorizontalMode: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Switch macOS Spaces / full-screen apps (like MacBook 3-finger swipe).
    case switchSpaces
    /// Scrub through open apps like Cmd+Tab, selecting on finger release.
    case appSwitcher

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .switchSpaces: return "Switch Spaces / Full-Screen Apps"
        case .appSwitcher: return "App Switcher Scrub (Cmd+Tab)"
        }
    }
}

/// How 2-finger horizontal swipes trigger Back/Forward navigation.
public enum TwoFingerSwipeMode: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Emit smooth phased horizontal scroll events (triggers native Safari/Chrome/Finder page swipe).
    case phasedScroll
    /// Detect brisk horizontal flicks and emit explicit navigation swipe events (or Cmd+[/]).
    case navigationSwipeEvent

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .phasedScroll: return "Phased Horizontal Scroll (Safari/Chrome Native)"
        case .navigationSwipeEvent: return "Discrete Navigation Swipe Event"
        }
    }
}

/// Natural scrolling preference source.
public enum NaturalScrollingMode: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Follow macOS System Settings (`com.apple.swipescrolldirection`).
    case followSystem
    /// Force natural scrolling on (content tracks fingers).
    case alwaysOn
    /// Force traditional scrolling (wheel direction).
    case alwaysOff

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .followSystem: return "Follow macOS System Setting"
        case .alwaysOn: return "Always Natural"
        case .alwaysOff: return "Always Traditional"
        }
    }
}

/// Persistent user configuration for DualSenseTrackpad.
public struct TrackpadSettings: Sendable, Equatable, Codable {
    /// Master cursor sensitivity multiplier (`0.2 ... 3.0`, default `1.0`).
    public var sensitivity: Double
    /// Acceleration curve strength (`0.0` = linear, `1.0` = macOS-like default, `2.0` = aggressive).
    public var acceleration: Double
    /// Two-finger scroll speed multiplier (`0.2 ... 3.0`, default `1.0`).
    public var scrollSpeed: Double
    /// Enable inertial scroll coasting after lifting fingers.
    public var momentumEnabled: Bool
    /// Friction factor for momentum decay (`2.0 ... 8.0`, default `4.0`; lower = longer glide).
    public var momentumFriction: Double
    /// Enable 1-finger tap-to-click and 2-finger tap-to-right-click.
    public var tapToClickEnabled: Bool
    /// Enable macOS-style tap-and-drag (tap then immediately touch and drag).
    public var tapToDragEnabled: Bool
    /// Enable two-finger double-tap Smart Zoom.
    public var smartZoomEnabled: Bool
    /// Enable two-finger pinch-to-zoom.
    public var pinchToZoomEnabled: Bool
    /// Pinch magnification sensitivity multiplier (`0.3 ... 2.5`, default `1.0`).
    public var pinchSensitivity: Double
    /// Map the entire touchpad surface directly to the screen instead of relative motion.
    public var absoluteMode: Bool
    /// Edge margin fraction (`0.0 ... 0.15`, default `0.04`) in absolute mode so screen corners are reachable.
    public var absoluteModeMargin: Double
    /// Controller button held to turn 2-finger gestures into emulated 3-finger gestures (default L1).
    public var threeFingerModifier: ModifierButton
    /// Optional dedicated controller button for on-demand Cmd+Tab App Switcher scrub (default R1).
    public var appSwitcherModifier: ModifierButton
    /// Default behavior for primary 3-finger horizontal drag.
    public var threeFingerHorizontalMode: ThreeFingerHorizontalMode
    /// How 2-finger horizontal swipes navigate Back/Forward.
    public var twoFingerSwipeMode: TwoFingerSwipeMode
    /// Natural scrolling preference mode.
    public var naturalScrollingMode: NaturalScrollingMode
    /// Event injection backend for system/fluid gestures.
    public var gestureBackend: GestureBackend
    /// Pause all trackpad input processing when true.
    public var isPaused: Bool

    public init(
        sensitivity: Double = 1.0,
        acceleration: Double = 1.0,
        scrollSpeed: Double = 1.0,
        momentumEnabled: Bool = true,
        momentumFriction: Double = 4.0,
        tapToClickEnabled: Bool = true,
        tapToDragEnabled: Bool = true,
        smartZoomEnabled: Bool = true,
        pinchToZoomEnabled: Bool = true,
        pinchSensitivity: Double = 1.0,
        absoluteMode: Bool = false,
        absoluteModeMargin: Double = 0.04,
        threeFingerModifier: ModifierButton = .l1,
        appSwitcherModifier: ModifierButton = .r1,
        threeFingerHorizontalMode: ThreeFingerHorizontalMode = .switchSpaces,
        twoFingerSwipeMode: TwoFingerSwipeMode = .phasedScroll,
        naturalScrollingMode: NaturalScrollingMode = .followSystem,
        gestureBackend: GestureBackend = .fluidPrivateEvents,
        isPaused: Bool = false
    ) {
        self.sensitivity = sensitivity
        self.acceleration = acceleration
        self.scrollSpeed = scrollSpeed
        self.momentumEnabled = momentumEnabled
        self.momentumFriction = momentumFriction
        self.tapToClickEnabled = tapToClickEnabled
        self.tapToDragEnabled = tapToDragEnabled
        self.smartZoomEnabled = smartZoomEnabled
        self.pinchToZoomEnabled = pinchToZoomEnabled
        self.pinchSensitivity = pinchSensitivity
        self.absoluteMode = absoluteMode
        self.absoluteModeMargin = absoluteModeMargin
        self.threeFingerModifier = threeFingerModifier
        self.appSwitcherModifier = appSwitcherModifier
        self.threeFingerHorizontalMode = threeFingerHorizontalMode
        self.twoFingerSwipeMode = twoFingerSwipeMode
        self.naturalScrollingMode = naturalScrollingMode
        self.gestureBackend = gestureBackend
        self.isPaused = isPaused
    }

    public static let `default` = TrackpadSettings()

    /// Resolves effective natural scrolling boolean given the current macOS system setting.
    public func effectiveNaturalScrolling(systemNaturalScrolling: Bool) -> Bool {
        switch naturalScrollingMode {
        case .followSystem: return systemNaturalScrolling
        case .alwaysOn: return true
        case .alwaysOff: return false
        }
    }
}
