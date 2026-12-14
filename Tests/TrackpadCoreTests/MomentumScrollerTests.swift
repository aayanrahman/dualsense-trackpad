import XCTest
@testable import TrackpadCore

final class MomentumScrollerTests: XCTestCase {
    func testFastFlickCoastsWithProperPhasesAndDecaysToEnd() {
        var scroller = MomentumScroller()
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 0), timestamp: 1.00)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 12), timestamp: 1.01)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 14), timestamp: 1.02)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 15), timestamp: 1.03)

        let started = scroller.beginCoastingIfEligible(at: 1.035, enabled: true)
        XCTAssertTrue(started)
        XCTAssertTrue(scroller.isCoasting)

        var phases: [MomentumPhase] = []
        var deltas: [Double] = []
        var t = 1.035
        for _ in 0..<400 {
            t += 1.0 / 120.0
            if let action = scroller.tick(timestamp: t, friction: 4.5) {
                if case let .scroll(_, dy, scrollPhase, momentumPhase) = action {
                    XCTAssertEqual(scrollPhase, .none)
                    phases.append(momentumPhase)
                    if momentumPhase == .begin || momentumPhase == .continue {
                        deltas.append(dy)
                    }
                }
            }
            if !scroller.isCoasting { break }
        }

        XCTAssertFalse(scroller.isCoasting)
        XCTAssertEqual(phases.first, .begin)
        XCTAssertEqual(phases.last, .end)
        XCTAssertTrue(phases.contains(.continue))

        // Deltas must be strictly decreasing in magnitude.
        XCTAssertGreaterThan(deltas.count, 5)
        for i in 1..<deltas.count {
            XCTAssertLessThan(deltas[i], deltas[i - 1])
        }
    }

    func testStopBeforeLiftPreventsUnwantedMomentum() {
        var scroller = MomentumScroller()
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 0), timestamp: 1.00)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 20), timestamp: 1.01)

        // Wait 120ms while holding fingers still before lifting.
        let started = scroller.beginCoastingIfEligible(at: 1.13, enabled: true)
        XCTAssertFalse(started)
        XCTAssertFalse(scroller.isCoasting)
    }

    func testCancelEmitsEndPhaseAfterBegin() {
        var scroller = MomentumScroller()
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 0), timestamp: 0.00)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 15), timestamp: 0.01)
        XCTAssertTrue(scroller.beginCoastingIfEligible(at: 0.015, enabled: true))

        // Advance one frame so `.begin` is emitted.
        let first = scroller.tick(timestamp: 0.025, friction: 4.0)
        XCTAssertNotNil(first)

        // Cancel immediately -> must emit `.end`.
        let cancelled = scroller.cancel()
        XCTAssertEqual(cancelled, .scroll(deltaX: 0, deltaY: 0, phase: .none, momentumPhase: .end))
        XCTAssertFalse(scroller.isCoasting)
    }

    func testDisabledMomentumNeverCoasts() {
        var scroller = MomentumScroller()
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 0), timestamp: 0.00)
        scroller.recordScrollDelta(Vector2D(dx: 0, dy: 25), timestamp: 0.01)

        XCTAssertFalse(scroller.beginCoastingIfEligible(at: 0.015, enabled: false))
        XCTAssertNil(scroller.tick(timestamp: 0.025, friction: 4.0))
    }
}
