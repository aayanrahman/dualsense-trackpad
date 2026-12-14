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
        isAppSwitcherModifierHeld: Bool = false,
        isAbsoluteModeToggleComboPressed: Bool = false,
        isPauseToggleComboPressed: Bool = false
    ) {
        self.timestamp = timestamp
        self.primary = primary
        self.secondary = secondary
        self.isPadButtonPressed = isPadButtonPressed
        self.isThreeFingerModifierHeld = isThreeFingerModifierHeld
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
