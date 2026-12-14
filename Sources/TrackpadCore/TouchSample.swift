/// A single active finger contact on the DualSense touchpad.
public struct TouchPoint: Sendable, Equatable, Hashable {
    /// Stable slot identifier (0 = primary, 1 = secondary).
    public var slot: Int
    /// Normalized position in `[0, 1] x [0, 1]` with top-left origin (`x: 0` left, `y: 0` top).
    public var position: Point2D

    public init(slot: Int, position: Point2D) {
        self.slot = slot
        self.position = position.clampedToUnit()
    }

    public init(slot: Int, x: Double, y: Double) {
        self.slot = slot
        self.position = Point2D(x: x, y: y).clampedToUnit()
    }

    /// Converts a GameController `GCDualSenseGamepad` touchpad axis pair (`[-1, 1]`, y-up,
    /// `(0, 0)` when lifted) into a normalized top-left `TouchPoint`, or `nil` when not touching.
    public static func fromDualSense(slot: Int, rawX: Float, rawY: Float) -> TouchPoint? {
        if rawX == 0.0 && rawY == 0.0 {
            return nil
        }
        let x = (Double(rawX) + 1.0) * 0.5
        let y = (1.0 - Double(rawY)) * 0.5
        return TouchPoint(slot: slot, position: Point2D(x: x, y: y))
    }
}

/// Filters per-slot DualSense touchpad axis readings to suppress single-axis-zero
/// transients produced when `GameController` updates `xAxis` and `yAxis` in separate callbacks
/// (for example, on finger lift `rawX` drops to `0.0` before `rawY` does, yielding a transient
/// `(0.0, prevY)` that would otherwise teleport the touch to the pad's horizontal center).
public struct DualSenseTouchFilter: Sendable, Equatable {
    private struct SlotState: Sendable, Equatable {
        var lastConfirmedX: Float?
        var lastConfirmedY: Float?
        var pendingHalfZeroX: Float?
        var pendingHalfZeroY: Float?

        var lastConfirmed: (x: Float, y: Float)? {
            get {
                guard let x = lastConfirmedX, let y = lastConfirmedY else { return nil }
                return (x, y)
            }
            set {
                lastConfirmedX = newValue?.x
                lastConfirmedY = newValue?.y
            }
        }

        var pendingHalfZero: (x: Float, y: Float)? {
            get {
                guard let x = pendingHalfZeroX, let y = pendingHalfZeroY else { return nil }
                return (x, y)
            }
            set {
                pendingHalfZeroX = newValue?.x
                pendingHalfZeroY = newValue?.y
            }
        }
    }

    /// Distance from axis `0.0` (in raw `[-1, 1]` units) within which a transition to exact `0.0`
    /// is treated as a smooth centerline crossing rather than a lift transient (~1 mm horizontally).
    public var centerCrossingTolerance: Float

    private var slot0 = SlotState()
    private var slot1 = SlotState()

    public init(centerCrossingTolerance: Float = 0.04) {
        self.centerCrossingTolerance = centerCrossingTolerance
    }

    public mutating func reset() {
        slot0 = SlotState()
        slot1 = SlotState()
    }

    public mutating func filter(slot: Int, rawX: Float, rawY: Float) -> TouchPoint? {
        if slot == 0 {
            return Self.filterSlot(slot: 0, rawX: rawX, rawY: rawY, tolerance: centerCrossingTolerance, state: &slot0)
        }
        return Self.filterSlot(slot: slot, rawX: rawX, rawY: rawY, tolerance: centerCrossingTolerance, state: &slot1)
    }

    private static func filterSlot(
        slot: Int,
        rawX: Float,
        rawY: Float,
        tolerance: Float,
        state: inout SlotState
    ) -> TouchPoint? {
        if rawX == 0.0 && rawY == 0.0 {
            state.lastConfirmed = nil
            state.pendingHalfZero = nil
            return nil
        }

        if rawX != 0.0 && rawY != 0.0 {
            state.lastConfirmed = (rawX, rawY)
            state.pendingHalfZero = nil
            return TouchPoint.fromDualSense(slot: slot, rawX: rawX, rawY: rawY)
        }

        let xIsZero = (rawX == 0.0)

        if let prev = state.lastConfirmed {
            let prevZeroAxis = xIsZero ? prev.x : prev.y
            if abs(prevZeroAxis) <= tolerance {
                state.lastConfirmed = (rawX, rawY)
                state.pendingHalfZero = nil
                return TouchPoint.fromDualSense(slot: slot, rawX: rawX, rawY: rawY)
            }

            if let pending = state.pendingHalfZero {
                let sameZeroAxis = xIsZero ? (pending.x == 0.0) : (pending.y == 0.0)
                let otherAxisMoved = xIsZero ? (rawY != pending.y) : (rawX != pending.x)
                if sameZeroAxis && otherAxisMoved {
                    state.lastConfirmed = (rawX, rawY)
                    state.pendingHalfZero = nil
                    return TouchPoint.fromDualSense(slot: slot, rawX: rawX, rawY: rawY)
                }
            }

            state.pendingHalfZero = (rawX, rawY)
            return TouchPoint.fromDualSense(slot: slot, rawX: prev.x, rawY: prev.y)
        } else {
            if let pending = state.pendingHalfZero {
                let sameZeroAxis = xIsZero ? (pending.x == 0.0) : (pending.y == 0.0)
                let otherAxisMoved = xIsZero ? (rawY != pending.y) : (rawX != pending.x)
                if sameZeroAxis && otherAxisMoved {
                    state.lastConfirmed = (rawX, rawY)
                    state.pendingHalfZero = nil
                    return TouchPoint.fromDualSense(slot: slot, rawX: rawX, rawY: rawY)
                }
            }
            state.pendingHalfZero = (rawX, rawY)
            return nil
        }
    }
}

/// A timestamped snapshot of the DualSense touchpad and relevant modifier buttons.
public struct TouchSample: Sendable, Equatable {
    /// Monotonic timestamp in seconds.
    public var timestamp: Double
    /// Primary finger contact, or `nil` if lifted.
    public var primary: TouchPoint?
    /// Secondary finger contact, or `nil` if lifted.
    public var secondary: TouchPoint?
    /// Whether the physical touchpad click switch is currently pressed.
    public var isPadButtonPressed: Bool
    /// Whether the user's chosen 3-finger emulation modifier (default L1) is held.
    public var isThreeFingerModifierHeld: Bool
    /// Whether the user's chosen 4-finger emulation modifier (default L1+R1) is held.
    public var isFourFingerModifierHeld: Bool
    /// Whether the optional App Switcher scrub modifier (default R1) is held.
    public var isAppSwitcherModifierHeld: Bool
    /// Whether the controller button combo to toggle absolute mode is currently pressed.
    public var isAbsoluteModeToggleComboPressed: Bool
    /// Whether the controller button combo to toggle pause is currently pressed.
    public var isPauseToggleComboPressed: Bool

    public init(
        timestamp: Double,
        primary: TouchPoint? = nil,
        secondary: TouchPoint? = nil,
        isPadButtonPressed: Bool = false,
        isThreeFingerModifierHeld: Bool = false,
        isFourFingerModifierHeld: Bool = false,
        isAppSwitcherModifierHeld: Bool = false,
        isAbsoluteModeToggleComboPressed: Bool = false,
        isPauseToggleComboPressed: Bool = false
    ) {
        self.timestamp = timestamp
        self.primary = primary
        self.secondary = secondary
        self.isPadButtonPressed = isPadButtonPressed
        self.isThreeFingerModifierHeld = isThreeFingerModifierHeld
        self.isFourFingerModifierHeld = isFourFingerModifierHeld
        self.isAppSwitcherModifierHeld = isAppSwitcherModifierHeld
        self.isAbsoluteModeToggleComboPressed = isAbsoluteModeToggleComboPressed
        self.isPauseToggleComboPressed = isPauseToggleComboPressed
    }

    /// All currently active touches, ordered by slot.
    public var activeTouches: [TouchPoint] {
        switch (primary, secondary) {
        case let (p?, s?): return [p, s]
        case let (p?, nil): return [p]
        case let (nil, s?): return [s]
        case (nil, nil): return []
        }
    }

    /// Number of physical fingers touching the surface (0, 1, or 2).
    public var touchCount: Int {
        (primary != nil ? 1 : 0) + (secondary != nil ? 1 : 0)
    }

    /// Lookup active touch position by slot.
    public func touch(forSlot slot: Int) -> TouchPoint? {
        if let p = primary, p.slot == slot { return p }
        if let s = secondary, s.slot == slot { return s }
        return nil
    }
}
