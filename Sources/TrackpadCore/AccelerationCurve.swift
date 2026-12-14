#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Computes macOS-style nonlinear cursor acceleration and absolute pad-to-screen mapping.
public struct AccelerationCurve: Sendable, Equatable {
    /// Baseline screen points per millimeter of finger travel at neutral speed (~25 mm/s).
    public var basePointsPerMM: Double
    /// Physical DualSense touchpad dimensions in millimeters for isotropic X/Y feel.
    public var padWidthMM: Double
    public var padHeightMM: Double
    /// Micro-jitter deadzone in millimeters to suppress capacitive sensor noise while resting.
    public var jitterDeadzoneMM: Double

    public init(
        basePointsPerMM: Double = 11.5,
        padWidthMM: Double = DualSenseHardware.padWidthMM,
        padHeightMM: Double = DualSenseHardware.padHeightMM,
        jitterDeadzoneMM: Double = 0.025
    ) {
        self.basePointsPerMM = basePointsPerMM
        self.padWidthMM = padWidthMM
        self.padHeightMM = padHeightMM
        self.jitterDeadzoneMM = jitterDeadzoneMM
    }

    /// Computes the nonlinear speed gain factor for a physical finger speed (mm/s).
    /// - When `acceleration == 0`, returns `1.0` (purely linear).
    /// - When `acceleration > 0`, damps tiny micro-movements for precision and smoothly accelerates fast flicks.
    public func gain(forSpeedMMPerSec speed: Double, acceleration: Double) -> Double {
        let clampedAccel = clamp(acceleration, min: 0.0, max: 2.5)
        guard clampedAccel > 0.0 else {
            return 1.0
        }

        let safeSpeed = max(0.0, speed)
        // Precision floor at very low speed (~0.52), unity around ~26 mm/s, soft ceiling ~5.4 at fast flicks.
        let lowPrecision = 0.52 + 0.48 * (1.0 - exp(-safeSpeed / 14.0))
        let highBoost: Double
        if safeSpeed > 22.0 {
            let excess = (safeSpeed - 22.0) / 55.0
            // Smooth saturating superlinear boost (monotonically increasing, bounded).
            highBoost = 4.4 * (1.0 - exp(-pow(excess, 1.15)))
        } else {
            highBoost = 0.0
        }

        let defaultCurveGain = lowPrecision + highBoost
        // Interpolate/scale deviation from 1.0 by acceleration strength.
        let scaled = 1.0 + (defaultCurveGain - 1.0) * clampedAccel
        return max(0.25, scaled)
    }

    /// Computes nonlinear velocity-based scroll acceleration gain for a physical finger speed (mm/s).
    /// Direction-independent so scrolling up and down feel identical while compensating for the
    /// compact 52x23mm DualSense touchpad height.
    public func scrollGain(forSpeedMMPerSec speed: Double) -> Double {
        let safeSpeed = max(0.0, speed)
        let low = 0.85 + 0.15 * (1.0 - exp(-safeSpeed / 12.0))
        let high: Double
        if safeSpeed > 18.0 {
            let excess = (safeSpeed - 18.0) / 48.0
            high = 4.2 * (1.0 - exp(-pow(excess, 1.25)))
        } else {
            high = 0.0
        }
        return low + high
    }

    /// Converts a normalized pad delta and sample interval `dt` (seconds) into screen-point displacement.
    public func cursorDelta(
        normalizedDelta: Vector2D,
        dt: Double,
        sensitivity: Double,
        acceleration: Double
    ) -> Vector2D {
        let mm = normalizedDelta.toMillimeters(padWidthMM: padWidthMM, padHeightMM: padHeightMM)
        let distMM = mm.magnitude
        if distMM < jitterDeadzoneMM {
            return .zero
        }

        let clampedDt = clamp(dt, min: 0.002, max: 0.05)
        let speedMMPerSec = distMM / clampedDt
        let accelGain = gain(forSpeedMMPerSec: speedMMPerSec, acceleration: acceleration)
        let clampedSensitivity = clamp(sensitivity, min: 0.1, max: 4.0)
        let scale = basePointsPerMM * clampedSensitivity * accelGain

        return Vector2D(dx: mm.dx * scale, dy: mm.dy * scale)
    }

    /// Maps a normalized pad coordinate `[0, 1] x [0, 1]` to normalized screen coordinates `[0, 1] x [0, 1]`
    /// with an edge margin so corners (menu bar, Dock, hot corners) are comfortably reachable.
    public func absoluteScreenPosition(
        padPosition: Point2D,
        margin: Double
    ) -> Point2D {
        let m = clamp(margin, min: 0.0, max: 0.25)
        let span = max(1.0 - 2.0 * m, 0.01)
        let nx = clamp((padPosition.x - m) / span, min: 0.0, max: 1.0)
        let ny = clamp((padPosition.y - m) / span, min: 0.0, max: 1.0)
        return Point2D(x: nx, y: ny)
    }
}
