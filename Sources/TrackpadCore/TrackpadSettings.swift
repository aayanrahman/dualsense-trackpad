/// Controller buttons that can serve as a gesture modifier.
public enum ModifierButton: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    case l1 = "L1"
    case r1 = "R1"
    case l1AndR1 = "L1+R1"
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
        case .l1AndR1: return "L1 + R1 (Both Bumpers)"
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

/// Secondary click (right-click) trigger style, matching macOS System Settings > Trackpad.
public enum SecondaryClickMode: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Click or tap with two fingers.
    case twoFinger
    /// Click in bottom-right corner (in addition to two-finger tap/click).
    case bottomRightCorner
    /// Click in bottom-left corner (in addition to two-finger tap/click).
    case bottomLeftCorner

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .twoFinger: return "Click or Tap with Two Fingers"
        case .bottomRightCorner: return "Click in Bottom-Right Corner"
        case .bottomLeftCorner: return "Click in Bottom-Left Corner"
        }
    }
}

/// How macOS system gestures (Mission Control, App Expose, Spaces, Show Desktop, Launchpad, Pinch, Rotate, Smart Zoom) are injected.
public enum GestureBackend: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Use deterministic public macOS actions (Mission Control.app, Control+Arrows with fn/numpad flags,
    /// Cmd++/-, Cmd+[/], etc.) that reliably trigger across macOS versions including macOS 27+.
    case keyboardShortcuts
    /// Experimental: synthesize private fluid gesture/DockControl events (legacy CGEvent on macOS 14-26,
    /// unverified IOHIDEvent via SLEventSetIOHIDEvent on macOS 27+ with deterministic commit fallback).
    case fluidPrivateEvents

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .keyboardShortcuts: return "Standard macOS Actions (Recommended)"
        case .fluidPrivateEvents: return "Fluid Trackpad Gestures (Experimental)"
        }
    }
}

/// Default action for emulated 3-finger horizontal drag (Modifier + 2 fingers left/right).
public enum ThreeFingerHorizontalMode: String, CaseIterable, Sendable, Equatable, Codable, Identifiable {
    /// Switch macOS Spaces / full-screen apps (like MacBook 3-finger swipe).
    case switchSpaces
    /// Swipe between pages (macOS "Swipe with three fingers" Back/Forward variant).
    case swipeBetweenPages
    /// Scrub through open apps like Cmd+Tab, selecting on finger release.
    case appSwitcher

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .switchSpaces: return "Switch Spaces / Full-Screen Apps"
        case .swipeBetweenPages: return "Swipe Between Pages (Back / Forward)"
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
    /// Multiplier for initial scroll momentum coasting strength (`0.2 ... 2.5`, default `1.0`).
    public var momentumStrength: Double
    /// Friction factor for momentum decay (`1.5 ... 8.0`, default `3.2`; lower = longer glide).
    public var momentumFriction: Double
    /// Enable 1-finger tap-to-click and 2-finger tap-to-right-click.
    public var tapToClickEnabled: Bool
    /// Enable macOS-style tap-and-drag (tap then immediately touch and drag).
    public var tapToDragEnabled: Bool
    /// Keep tap-and-drag held after lifting until a subsequent tap or click drops it (macOS Drag Lock).
    public var tapToDragLockEnabled: Bool
    /// Secondary click (right-click) mode (two-finger or bottom corner click).
    public var secondaryClickMode: SecondaryClickMode
    /// Enable Accessibility-style Three-Finger Drag (3-finger modifier + 2 fingers drags items).
    public var threeFingerDragEnabled: Bool
    /// Enable Force Click / Quick Look emulation (0.5s stationary physical hold-click or 3-finger modifier + click).
    public var forceClickEnabled: Bool
    /// Enable Look Up & Data Detectors via 3-finger tap (3-finger modifier + 2-finger tap).
    public var lookUpEnabled: Bool
    /// Enable two-finger double-tap Smart Zoom.
    public var smartZoomEnabled: Bool
    /// Enable two-finger pinch-to-zoom.
    public var pinchToZoomEnabled: Bool
    /// Pinch magnification sensitivity multiplier (`0.3 ... 2.5`, default `1.0`).
    public var pinchSensitivity: Double
    /// Enable two-finger rotation gesture (for Photos, Preview, Maps, etc.).
    public var rotateEnabled: Bool
    /// Two-finger rotation sensitivity multiplier (`0.3 ... 2.5`, default `1.0`).
    public var rotateSensitivity: Double
    /// Enable Notification Center toggle via 2-finger swipe left from the right edge of the pad.
    public var notificationCenterEnabled: Bool
    /// Map the entire touchpad surface directly to the screen instead of relative motion (default `false` = relative).
    public var absoluteMode: Bool
    /// Edge margin fraction (`0.0 ... 0.15`, default `0.04`) in absolute mode so screen corners are reachable.
    public var absoluteModeMargin: Double
    /// Controller button held to turn 2-finger gestures into emulated 3-finger gestures (default L1).
    public var threeFingerModifier: ModifierButton
    /// Controller button combo held to turn 2-finger gestures into emulated 4-finger system gestures (default L1+R1).
    public var fourFingerModifier: ModifierButton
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
    /// Internal schema version used to migrate saved defaults across releases.
    public var settingsSchemaVersion: Int

    public static let currentSchemaVersion: Int = 2

    public init(
        sensitivity: Double = 1.0,
        acceleration: Double = 1.0,
        scrollSpeed: Double = 1.0,
        momentumEnabled: Bool = true,
        momentumStrength: Double = 1.0,
        momentumFriction: Double = 3.2,
        tapToClickEnabled: Bool = true,
        tapToDragEnabled: Bool = true,
        tapToDragLockEnabled: Bool = false,
        secondaryClickMode: SecondaryClickMode = .twoFinger,
        threeFingerDragEnabled: Bool = false,
        forceClickEnabled: Bool = true,
        lookUpEnabled: Bool = true,
        smartZoomEnabled: Bool = true,
        pinchToZoomEnabled: Bool = true,
        pinchSensitivity: Double = 1.0,
        rotateEnabled: Bool = true,
        rotateSensitivity: Double = 1.0,
        notificationCenterEnabled: Bool = true,
        absoluteMode: Bool = false,
        absoluteModeMargin: Double = 0.04,
        threeFingerModifier: ModifierButton = .l1,
        fourFingerModifier: ModifierButton = .l1AndR1,
        appSwitcherModifier: ModifierButton = .r1,
        threeFingerHorizontalMode: ThreeFingerHorizontalMode = .switchSpaces,
        twoFingerSwipeMode: TwoFingerSwipeMode = .phasedScroll,
        naturalScrollingMode: NaturalScrollingMode = .followSystem,
        gestureBackend: GestureBackend = .keyboardShortcuts,
        isPaused: Bool = false,
        settingsSchemaVersion: Int = TrackpadSettings.currentSchemaVersion
    ) {
        self.sensitivity = sensitivity
        self.acceleration = acceleration
        self.scrollSpeed = scrollSpeed
        self.momentumEnabled = momentumEnabled
        self.momentumStrength = momentumStrength
        self.momentumFriction = momentumFriction
        self.tapToClickEnabled = tapToClickEnabled
        self.tapToDragEnabled = tapToDragEnabled
        self.tapToDragLockEnabled = tapToDragLockEnabled
        self.secondaryClickMode = secondaryClickMode
        self.threeFingerDragEnabled = threeFingerDragEnabled
        self.forceClickEnabled = forceClickEnabled
        self.lookUpEnabled = lookUpEnabled
        self.smartZoomEnabled = smartZoomEnabled
        self.pinchToZoomEnabled = pinchToZoomEnabled
        self.pinchSensitivity = pinchSensitivity
        self.rotateEnabled = rotateEnabled
        self.rotateSensitivity = rotateSensitivity
        self.notificationCenterEnabled = notificationCenterEnabled
        self.absoluteMode = absoluteMode
        self.absoluteModeMargin = absoluteModeMargin
        self.threeFingerModifier = threeFingerModifier
        self.fourFingerModifier = fourFingerModifier
        self.appSwitcherModifier = appSwitcherModifier
        self.threeFingerHorizontalMode = threeFingerHorizontalMode
        self.twoFingerSwipeMode = twoFingerSwipeMode
        self.naturalScrollingMode = naturalScrollingMode
        self.gestureBackend = gestureBackend
        self.isPaused = isPaused
        self.settingsSchemaVersion = settingsSchemaVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TrackpadSettings.default
        let decodedSchema = try c.decodeIfPresent(Int.self, forKey: .settingsSchemaVersion) ?? 1

        self.sensitivity = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? d.sensitivity
        self.acceleration = try c.decodeIfPresent(Double.self, forKey: .acceleration) ?? d.acceleration
        self.scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? d.scrollSpeed
        self.momentumEnabled = try c.decodeIfPresent(Bool.self, forKey: .momentumEnabled) ?? d.momentumEnabled
        self.momentumStrength = try c.decodeIfPresent(Double.self, forKey: .momentumStrength) ?? d.momentumStrength
        self.momentumFriction = try c.decodeIfPresent(Double.self, forKey: .momentumFriction) ?? d.momentumFriction
        self.tapToClickEnabled = try c.decodeIfPresent(Bool.self, forKey: .tapToClickEnabled) ?? d.tapToClickEnabled
        self.tapToDragEnabled = try c.decodeIfPresent(Bool.self, forKey: .tapToDragEnabled) ?? d.tapToDragEnabled
        self.tapToDragLockEnabled = try c.decodeIfPresent(Bool.self, forKey: .tapToDragLockEnabled) ?? d.tapToDragLockEnabled
        self.secondaryClickMode = try c.decodeIfPresent(SecondaryClickMode.self, forKey: .secondaryClickMode) ?? d.secondaryClickMode
        self.threeFingerDragEnabled = try c.decodeIfPresent(Bool.self, forKey: .threeFingerDragEnabled) ?? d.threeFingerDragEnabled
        self.forceClickEnabled = try c.decodeIfPresent(Bool.self, forKey: .forceClickEnabled) ?? d.forceClickEnabled
        self.lookUpEnabled = try c.decodeIfPresent(Bool.self, forKey: .lookUpEnabled) ?? d.lookUpEnabled
        self.smartZoomEnabled = try c.decodeIfPresent(Bool.self, forKey: .smartZoomEnabled) ?? d.smartZoomEnabled
        self.pinchToZoomEnabled = try c.decodeIfPresent(Bool.self, forKey: .pinchToZoomEnabled) ?? d.pinchToZoomEnabled
        self.pinchSensitivity = try c.decodeIfPresent(Double.self, forKey: .pinchSensitivity) ?? d.pinchSensitivity
        self.rotateEnabled = try c.decodeIfPresent(Bool.self, forKey: .rotateEnabled) ?? d.rotateEnabled
        self.rotateSensitivity = try c.decodeIfPresent(Double.self, forKey: .rotateSensitivity) ?? d.rotateSensitivity
        self.notificationCenterEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationCenterEnabled) ?? d.notificationCenterEnabled
        self.absoluteMode = try c.decodeIfPresent(Bool.self, forKey: .absoluteMode) ?? d.absoluteMode
        self.absoluteModeMargin = try c.decodeIfPresent(Double.self, forKey: .absoluteModeMargin) ?? d.absoluteModeMargin
        self.threeFingerModifier = try c.decodeIfPresent(ModifierButton.self, forKey: .threeFingerModifier) ?? d.threeFingerModifier
        self.fourFingerModifier = try c.decodeIfPresent(ModifierButton.self, forKey: .fourFingerModifier) ?? d.fourFingerModifier
        self.appSwitcherModifier = try c.decodeIfPresent(ModifierButton.self, forKey: .appSwitcherModifier) ?? d.appSwitcherModifier
        self.threeFingerHorizontalMode = try c.decodeIfPresent(ThreeFingerHorizontalMode.self, forKey: .threeFingerHorizontalMode) ?? d.threeFingerHorizontalMode
        self.twoFingerSwipeMode = try c.decodeIfPresent(TwoFingerSwipeMode.self, forKey: .twoFingerSwipeMode) ?? d.twoFingerSwipeMode
        self.naturalScrollingMode = try c.decodeIfPresent(NaturalScrollingMode.self, forKey: .naturalScrollingMode) ?? d.naturalScrollingMode

        // Schema v1 -> v2 migration: move existing installs off the unverified private fluid default
        // onto deterministic macOS actions so system gestures work reliably on macOS 27+.
        // Users who later explicitly opt into Experimental Fluid (saved at schema v2+) keep their choice.
        let decodedBackend = try c.decodeIfPresent(GestureBackend.self, forKey: .gestureBackend) ?? d.gestureBackend
        if decodedSchema < 2 && decodedBackend == .fluidPrivateEvents {
            self.gestureBackend = .keyboardShortcuts
        } else {
            self.gestureBackend = decodedBackend
        }
        self.isPaused = try c.decodeIfPresent(Bool.self, forKey: .isPaused) ?? d.isPaused
        self.settingsSchemaVersion = max(decodedSchema, Self.currentSchemaVersion)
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
