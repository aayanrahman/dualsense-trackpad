#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Tracks scroll velocity during finger contact and generates smooth exponential-decay
/// inertial scroll events after fingers lift, matching macOS trackpad momentum phases.
public struct MomentumScroller: Sendable, Equatable {
    /// Minimum release velocity (points/sec) required to start coasting.
    public var startSpeedThreshold: Double
    /// Velocity (points/sec) below which momentum stops and emits `.end`.
    public var stopSpeedThreshold: Double
    /// Maximum capped release velocity (points/sec) to avoid extreme jumps on sensor glitches.
    public var maxSpeed: Double
    /// If fingers hold still longer than this (seconds) before lifting, velocity is cleared.
    public var stationaryCutoffSeconds: Double

    public private(set) var velocity: Vector2D = .zero
    public private(set) var isCoasting: Bool = false

    private var hasEmittedBegin: Bool = false
    private var lastSampleTime: Double?
    private var lastTickTime: Double?

    public init(
        startSpeedThreshold: Double = 90.0,
        stopSpeedThreshold: Double = 14.0,
        maxSpeed: Double = 4500.0,
        stationaryCutoffSeconds: Double = 0.075
    ) {
        self.startSpeedThreshold = startSpeedThreshold
        self.stopSpeedThreshold = stopSpeedThreshold
        self.maxSpeed = maxSpeed
        self.stationaryCutoffSeconds = stationaryCutoffSeconds
    }

    /// Records a scroll delta (already in final macOS scroll points with natural-scroll sign applied).
    public mutating func recordScrollDelta(_ delta: Vector2D, timestamp: Double) {
        defer { lastSampleTime = timestamp }

        guard let prev = lastSampleTime else {
            velocity = .zero
            return
        }

        let dt = timestamp - prev
        guard dt > 0.0005 else { return }

        if dt > stationaryCutoffSeconds {
            velocity = .zero
        }

        let clampedDt = clamp(dt, min: 0.002, max: 0.05)
        let instVelocity = Vector2D(dx: delta.dx / clampedDt, dy: delta.dy / clampedDt)

        // Exponential moving average tuned for responsive flicks without single-packet spikes.
        let alpha = clamp(clampedDt / (0.025 + clampedDt), min: 0.15, max: 0.75)
        velocity = Vector2D(
            dx: velocity.dx * (1.0 - alpha) + instVelocity.dx * alpha,
            dy: velocity.dy * (1.0 - alpha) + instVelocity.dy * alpha
        )

        let speed = velocity.magnitude
        if speed > maxSpeed, speed > 0 {
            let ratio = maxSpeed / speed
            velocity = velocity * ratio
        }
    }

    /// Called when fingers lift at the end of a two-finger scroll.
    /// Returns true if momentum coasting has started.
    @discardableResult
    public mutating func beginCoastingIfEligible(at timestamp: Double, enabled: Bool) -> Bool {
        guard enabled else {
            resetTracking()
            return false
        }

        if let prev = lastSampleTime, (timestamp - prev) > stationaryCutoffSeconds {
            resetTracking()
            return false
        }

        if velocity.magnitude >= startSpeedThreshold {
            isCoasting = true
            hasEmittedBegin = false
            lastTickTime = timestamp
            return true
        } else {
            resetTracking()
            return false
        }
    }

    /// Advances inertial coasting to `timestamp`, returning a scroll action if momentum is active.
    public mutating func tick(timestamp: Double, friction: Double) -> TrackpadAction? {
        guard isCoasting else { return nil }

        let prev = lastTickTime ?? timestamp
        let dt = timestamp - prev
        guard dt > 0.0001 else { return nil }
        lastTickTime = timestamp

        let clampedDt = clamp(dt, min: 0.0005, max: 0.05)
        let clampedFriction = clamp(friction, min: 1.0, max: 12.0)

        let decay = exp(-clampedFriction * clampedDt)
        // Exact integral of v0 * exp(-k*t) over [0, dt] = v0 * (1 - exp(-k*dt)) / k
        let integralFactor = (1.0 - decay) / clampedFriction
        let delta = velocity * integralFactor

        velocity = velocity * decay

        if velocity.magnitude < stopSpeedThreshold {
            isCoasting = false
            velocity = .zero
            lastTickTime = nil
            lastSampleTime = nil
            return .scroll(
                deltaX: 0,
                deltaY: 0,
                phase: .none,
                momentumPhase: .end
            )
        }

        let phase: MomentumPhase
        if !hasEmittedBegin {
            hasEmittedBegin = true
            phase = .begin
        } else {
            phase = .continue
        }

        return .scroll(
            deltaX: delta.dx,
            deltaY: delta.dy,
            phase: .none,
            momentumPhase: phase
        )
    }

    /// Immediately halts coasting (e.g. finger touches down on the pad).
    /// Returns a final `.end` scroll action if momentum had already begun.
    public mutating func cancel() -> TrackpadAction? {
        let shouldEmitEnd = isCoasting && hasEmittedBegin
        isCoasting = false
        hasEmittedBegin = false
        velocity = .zero
        lastTickTime = nil
        lastSampleTime = nil

        if shouldEmitEnd {
            return .scroll(deltaX: 0, deltaY: 0, phase: .none, momentumPhase: .end)
        }
        return nil
    }

    public mutating func resetTracking() {
        isCoasting = false
        hasEmittedBegin = false
        velocity = .zero
        lastTickTime = nil
        lastSampleTime = nil
    }
}
