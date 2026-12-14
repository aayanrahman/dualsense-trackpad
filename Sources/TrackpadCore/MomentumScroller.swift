#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Tracks scroll velocity over a short rolling window (~65 ms) during finger contact
/// and generates smooth exponential-decay inertial scroll events after fingers lift,
/// matching macOS trackpad momentum phases (`begin` / `continue` / `end`).
public struct MomentumScroller: Sendable, Equatable {
    private struct Sample: Sendable, Equatable {
        var timestamp: Double
        var delta: Vector2D
    }

    /// Minimum release velocity (points/sec) required to start coasting.
    public var startSpeedThreshold: Double
    /// Velocity (points/sec) below which momentum stops and emits `.end`.
    public var stopSpeedThreshold: Double
    /// Maximum capped release velocity (points/sec) to avoid extreme jumps on sensor glitches.
    public var maxSpeed: Double
    /// If fingers hold still longer than this (seconds) before lifting, velocity is cleared.
    public var stationaryCutoffSeconds: Double
    /// Rolling time window (seconds) used to estimate release velocity from real samples.
    public var velocityWindowSeconds: Double

    public private(set) var velocity: Vector2D = .zero
    public private(set) var isCoasting: Bool = false

    private var samples: [Sample] = []
    private var windowOriginTime: Double?
    private var hasEmittedBegin: Bool = false
    private var lastSampleTime: Double?
    private var lastTickTime: Double?

    public init(
        startSpeedThreshold: Double = 75.0,
        stopSpeedThreshold: Double = 14.0,
        maxSpeed: Double = 5500.0,
        stationaryCutoffSeconds: Double = 0.085,
        velocityWindowSeconds: Double = 0.065
    ) {
        self.startSpeedThreshold = startSpeedThreshold
        self.stopSpeedThreshold = stopSpeedThreshold
        self.maxSpeed = maxSpeed
        self.stationaryCutoffSeconds = stationaryCutoffSeconds
        self.velocityWindowSeconds = velocityWindowSeconds
    }

    /// Records the start timestamp of a scroll gesture so even the first movement delta has an accurate time span.
    public mutating func markScrollStart(at timestamp: Double) {
        windowOriginTime = timestamp
    }

    /// Records a scroll delta (already in final macOS scroll points with natural-scroll sign applied).
    public mutating func recordScrollDelta(_ delta: Vector2D, timestamp: Double) {
        if let prev = lastSampleTime, (timestamp - prev) > stationaryCutoffSeconds {
            samples.removeAll(keepingCapacity: true)
            windowOriginTime = prev
        }

        if windowOriginTime == nil {
            windowOriginTime = lastSampleTime ?? (timestamp - 0.016)
        }

        samples.append(Sample(timestamp: timestamp, delta: delta))
        lastSampleTime = timestamp
        pruneSamples(before: timestamp - velocityWindowSeconds)
        velocity = computeWindowVelocity(asOf: timestamp)
    }

    /// Called when fingers lift at the end of a two-finger scroll.
    /// Returns true if momentum coasting has started.
    @discardableResult
    public mutating func beginCoastingIfEligible(
        at timestamp: Double,
        enabled: Bool,
        strength: Double = 1.0
    ) -> Bool {
        guard enabled else {
            resetTracking()
            return false
        }

        if let prev = lastSampleTime, (timestamp - prev) > stationaryCutoffSeconds {
            resetTracking()
            return false
        }

        pruneSamples(before: timestamp - velocityWindowSeconds)
        let rawVelocity = computeWindowVelocity(asOf: timestamp)
        let scaledStrength = clamp(strength, min: 0.2, max: 2.5)
        var launchVelocity = rawVelocity * scaledStrength

        let speed = launchVelocity.magnitude
        if speed > maxSpeed, speed > 0 {
            launchVelocity = launchVelocity * (maxSpeed / speed)
        }

        velocity = launchVelocity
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
            samples.removeAll(keepingCapacity: true)
            windowOriginTime = nil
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

    /// Immediately halts coasting (e.g. a new finger touches down on the pad).
    /// Returns a final `.end` scroll action if momentum had already begun.
    public mutating func cancel() -> TrackpadAction? {
        let shouldEmitEnd = isCoasting && hasEmittedBegin
        isCoasting = false
        hasEmittedBegin = false
        velocity = .zero
        lastTickTime = nil
        lastSampleTime = nil
        samples.removeAll(keepingCapacity: true)
        windowOriginTime = nil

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
        samples.removeAll(keepingCapacity: true)
        windowOriginTime = nil
    }

    private mutating func pruneSamples(before cutoff: Double) {
        if let firstKept = samples.firstIndex(where: { $0.timestamp >= cutoff }) {
            if firstKept > 0 {
                windowOriginTime = samples[firstKept - 1].timestamp
                samples.removeFirst(firstKept)
            }
        } else {
            samples.removeAll(keepingCapacity: true)
        }
    }

    private func computeWindowVelocity(asOf timestamp: Double) -> Vector2D {
        guard !samples.isEmpty else { return .zero }

        var sumX = 0.0
        var sumY = 0.0
        for s in samples {
            sumX += s.delta.dx
            sumY += s.delta.dy
        }

        let start = windowOriginTime ?? (samples[0].timestamp - 0.016)
        let end = max(samples[samples.count - 1].timestamp, timestamp)
        let span = max(end - start, 0.012)
        var v = Vector2D(dx: sumX / span, dy: sumY / span)
        let speed = v.magnitude
        if speed > maxSpeed, speed > 0 {
            v = v * (maxSpeed / speed)
        }
        return v
    }
}
