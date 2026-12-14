/// Mirrors macOS `CGScrollPhase` raw values.
public enum ScrollPhase: Int64, Sendable, Equatable, Hashable {
    case none = 0
    case began = 1
    case changed = 2
    case ended = 4
    case cancelled = 8
    case mayBegin = 128
}

/// Mirrors macOS `CGMomentumScrollPhase` raw values.
public enum MomentumPhase: Int64, Sendable, Equatable, Hashable {
    case none = 0
    case begin = 1
    case `continue` = 2
    case end = 3
}

/// Mirrors macOS `CGGesturePhase` / `IOHIDEventPhaseBits` raw values.
public enum GesturePhase: Int64, Sendable, Equatable, Hashable {
    case undefined = 0
    case began = 1
    case changed = 2
    case ended = 4
    case cancelled = 8
}

/// Axis for macOS DockSwipe gestures (matches undocumented CGEvent field 123 / IOHIDEventFieldDockSwipeMotion).
public enum DockSwipeAxis: Int64, Sendable, Equatable, Hashable {
    /// Horizontal 3/4-finger swipe (Spaces / full-screen apps).
    case horizontal = 1
    /// Vertical 3/4-finger swipe (Mission Control / App Expose).
    case vertical = 2
    /// Pinch / spread gesture (Show Desktop / Launchpad / Apps).
    case pinch = 3
}

/// Horizontal direction for App Switcher stepping.
public enum HorizontalDirection: Sendable, Equatable, Hashable {
    case left
    case right
}

/// Semantic history navigation direction for horizontal page swipes.
public enum NavigationDirection: Sendable, Equatable, Hashable {
    case back
    case forward
}

/// Committed direction for DockSwipe gestures (used by shortcut fallback and phase resolution).
public enum SwipeDirection: Sendable, Equatable, Hashable {
    case up
    case down
    case left
    case right
    /// Spread thumb + fingers apart (Show Desktop).
    case spread
    /// Pinch thumb + fingers together (Launchpad / Apps).
    case pinchIn
}

/// Pure output commands produced by `TrackpadEngine` for the macOS platform layer to inject.
public enum TrackpadAction: Sendable, Equatable {
    /// Move the cursor by a relative screen-point delta (`+dx` right, `+dy` down).
    case moveCursorRelative(dx: Double, dy: Double)

    /// Move the cursor to a normalized screen position (`0...1` left-to-right, `0...1` top-to-bottom).
    case moveCursorAbsolute(normalizedX: Double, normalizedY: Double)

    /// Press and hold the primary mouse button (used for click-drag, tap-drag, and three-finger drag).
    case leftMouseDown(clickCount: Int)

    /// Release the primary mouse button.
    case leftMouseUp(clickCount: Int)

    /// Complete primary click (mouse down + up).
    case leftClick(clickCount: Int)

    /// Secondary (right) click.
    case rightClick

    /// Look Up & Data Detectors (emulated 3-finger tap).
    case lookUp

    /// Force Click / Quick Look (emulated via long stationary press or modifier + click).
    case forceClick

    /// Toggle macOS Notification Center (2-finger swipe left from right edge).
    case notificationCenter

    /// Smooth pixel trackpad scroll event with macOS scroll and momentum phases.
    /// Positive `deltaY` scrolls content downward (viewport moves up), matching macOS `CGEvent` conventions.
    case scroll(
        deltaX: Double,
        deltaY: Double,
        phase: ScrollPhase,
        momentumPhase: MomentumPhase
    )

    /// Fluid pinch-to-zoom magnification event (positive delta zooms in, negative zooms out).
    case pinchZoom(magnificationDelta: Double, phase: GesturePhase)

    /// Fluid two-finger rotation event in degrees (positive = counter-clockwise, negative = clockwise, matching AppKit).
    case rotate(rotationDegrees: Double, phase: GesturePhase)

    /// Two-finger double-tap Smart Zoom toggle.
    case smartZoom

    /// Discrete horizontal navigation swipe (Back / Forward).
    case navigationSwipe(direction: NavigationDirection)

    /// Emulated 3/4-finger fluid Dock gesture (Mission Control, App Expose, Space switching, Show Desktop, Launchpad/Apps).
    /// `progress` is signed cumulative progress (typically `-1...1`); `velocity` is exit velocity on `.ended`;
    /// `committedDirection` is non-nil on `.ended` when the gesture crossed commit thresholds.
    case dockSwipe(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase,
        committedDirection: SwipeDirection?
    )

    /// Start Cmd+Tab App Switcher scrub (press and hold Command).
    case appSwitcherBegin

    /// Step selection right (`Tab`) or left (`Shift+Tab`) while holding Command.
    case appSwitcherStep(direction: HorizontalDirection)

    /// Release Command to activate the highlighted app.
    case appSwitcherCommit

    /// Cancel App Switcher (`Escape`, then release Command).
    case appSwitcherCancel

    /// Absolute mode was toggled via controller button hold combo.
    case absoluteModeToggled(enabled: Bool)

    /// Pause state was toggled via controller button combo.
    case pauseToggled(paused: Bool)
}
