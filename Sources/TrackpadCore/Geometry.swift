#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Physical and sensor geometry of the PlayStation 5 DualSense touchpad.
public enum DualSenseHardware {
    /// Physical active width of the DualSense capacitive touchpad in millimeters.
    public static let padWidthMM: Double = 52.0
    /// Physical active height of the DualSense capacitive touchpad in millimeters.
    public static let padHeightMM: Double = 23.0
    /// Native HID sensor resolution (1920 x 1070).
    public static let sensorWidth: Double = 1920.0
    public static let sensorHeight: Double = 1070.0
}

/// 2D point in normalized top-left coordinates (`x` in `0...1` left-to-right, `y` in `0...1` top-to-bottom).
public struct Point2D: Sendable, Equatable, Hashable, Codable {
    public var x: Double
    public var y: Double

    public static let zero = Point2D(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func delta(to other: Point2D) -> Vector2D {
        Vector2D(dx: other.x - x, dy: other.y - y)
    }

    /// Physical distance in millimeters on the DualSense touchpad surface.
    public func distanceMM(to other: Point2D) -> Double {
        delta(to: other).toMillimeters().magnitude
    }

    public func midpoint(to other: Point2D) -> Point2D {
        Point2D(x: (x + other.x) * 0.5, y: (y + other.y) * 0.5)
    }

    public func clampedToUnit() -> Point2D {
        Point2D(
            x: min(max(x, 0.0), 1.0),
            y: min(max(y, 0.0), 1.0)
        )
    }
}

/// 2D displacement or velocity vector.
public struct Vector2D: Sendable, Equatable, Hashable, Codable {
    public var dx: Double
    public var dy: Double

    public static let zero = Vector2D(dx: 0, dy: 0)

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }

    public var magnitude: Double {
        hypot(dx, dy)
    }

    /// Converts a normalized unit-square displacement into physical millimeters on the DualSense pad.
    public func toMillimeters(
        padWidthMM: Double = DualSenseHardware.padWidthMM,
        padHeightMM: Double = DualSenseHardware.padHeightMM
    ) -> Vector2D {
        Vector2D(dx: dx * padWidthMM, dy: dy * padHeightMM)
    }

    public func dot(_ other: Vector2D) -> Double {
        dx * other.dx + dy * other.dy
    }

    public static func + (lhs: Vector2D, rhs: Vector2D) -> Vector2D {
        Vector2D(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
    }

    public static func - (lhs: Vector2D, rhs: Vector2D) -> Vector2D {
        Vector2D(dx: lhs.dx - rhs.dx, dy: lhs.dy - rhs.dy)
    }

    public static func * (lhs: Vector2D, rhs: Double) -> Vector2D {
        Vector2D(dx: lhs.dx * rhs, dy: lhs.dy * rhs)
    }
}

@inline(__always)
internal func clamp(_ value: Double, min minValue: Double, max maxValue: Double) -> Double {
    Swift.min(Swift.max(value, minValue), maxValue)
}
