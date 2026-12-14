import XCTest
@testable import TrackpadCore

final class ScrollAndPinchTests: XCTestCase {
    func testTwoFingerSmoothScrollWithPhasesAndNaturalDirection() {
        let engine = TrackpadEngine(settings: .default, systemNaturalScrolling: true)

        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))

        // Drag both fingers downward (+dy -> positive scroll deltaY under Natural Scrolling).
        let began = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.65),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.65)
        ))
        XCTAssertEqual(began.count, 1)
        if case let .scroll(_, dy, phase, momentum) = began[0] {
            XCTAssertEqual(phase, .began)
            XCTAssertEqual(momentum, .none)
            XCTAssertGreaterThan(dy, 0)
        } else {
            XCTFail("Expected scroll began, got \(began)")
        }

        let changed = engine.process(TouchSample(
            timestamp: 0.04,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.80),
            secondary: TouchPoint(slot: 1, x: 0.65, y: 0.80)
        ))
        if case let .scroll(dx, dy, phase, momentum) = changed.first {
            XCTAssertEqual(phase, .changed)
            XCTAssertEqual(momentum, .none)
            XCTAssertGreaterThan(dx, 0)
            XCTAssertGreaterThan(dy, 0)
        } else {
            XCTFail("Expected scroll changed, got \(changed)")
        }

        let ended = engine.process(TouchSample(timestamp: 0.05))
        XCTAssertEqual(ended, [.scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none)])

        // Momentum should begin on next tick.
        let coast1 = engine.tick(timestamp: 0.06)
        if case let .scroll(_, dy, phase, momentum) = coast1.first {
            XCTAssertEqual(phase, .none)
            XCTAssertEqual(momentum, .begin)
            XCTAssertGreaterThan(dy, 0)
        } else {
            XCTFail("Expected momentum begin, got \(coast1)")
        }

        // Touching down cancels momentum immediately.
        let touched = engine.process(TouchSample(timestamp: 0.07, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        XCTAssertEqual(touched, [.scroll(deltaX: 0, deltaY: 0, phase: .none, momentumPhase: .end)])
    }

    func testTraditionalScrollingInvertsDirection() {
        let engine = TrackpadEngine(settings: .default, systemNaturalScrolling: false)
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))
        // Drag fingers downward -> traditional scroll yields negative deltaY.
        let began = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.70),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.70)
        ))
        if case let .scroll(_, dy, phase, _) = began.first {
            XCTAssertEqual(phase, .began)
            XCTAssertLessThan(dy, 0)
        } else {
            XCTFail("Expected scroll began")
        }
    }

    func testTwoFingerTapProducesRightClickAndDoubleTapProducesSmartZoom() {
        // Case 1: Single two-finger tap -> commits right-click after Smart Zoom double-tap window.
        let engine = TrackpadEngine()
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))
        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.06)).isEmpty)
        XCTAssertEqual(engine.tick(timestamp: 0.35), [.rightClick])

        // Case 2: Two-finger double-tap -> emits smartZoom and NO rightClick!
        _ = engine.process(TouchSample(
            timestamp: 1.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))
        _ = engine.process(TouchSample(timestamp: 1.05))
        _ = engine.process(TouchSample(
            timestamp: 1.12,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))
        let secondLift = engine.process(TouchSample(timestamp: 1.17))
        XCTAssertEqual(secondLift, [.smartZoom])
        XCTAssertTrue(engine.tick(timestamp: 1.60).isEmpty)
    }

    func testTwoFingerTapIsImmediateWhenSmartZoomDisabled() {
        var settings = TrackpadSettings.default
        settings.smartZoomEnabled = false
        let engine = TrackpadEngine(settings: settings)

        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5)
        ))
        let lift = engine.process(TouchSample(timestamp: 0.06))
        XCTAssertEqual(lift, [.rightClick])
    }

    func testPinchToZoomSpreadAndClose() {
        let engine = TrackpadEngine()
        // Start two fingers close together around center.
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.42, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.58, y: 0.5)
        ))

        // Spread outward symmetrically (centroid stays ~0.5, separation grows > 3.2mm).
        let spread1 = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.30, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.70, y: 0.5)
        ))
        XCTAssertEqual(spread1.count, 2)
        XCTAssertEqual(spread1[0], .pinchZoom(magnificationDelta: 0, phase: .began))
        if case let .pinchZoom(delta, phase) = spread1[1] {
            XCTAssertEqual(phase, .changed)
            XCTAssertGreaterThan(delta, 0)
        } else {
            XCTFail("Expected positive pinch changed, got \(spread1)")
        }

        // Pinch back inward -> negative magnification delta.
        let pinchIn = engine.process(TouchSample(
            timestamp: 0.04,
            primary: TouchPoint(slot: 0, x: 0.38, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.62, y: 0.5)
        ))
        if case let .pinchZoom(delta, phase) = pinchIn.first {
            XCTAssertEqual(phase, .changed)
            XCTAssertLessThan(delta, 0)
        } else {
            XCTFail("Expected negative pinch changed")
        }

        // Lift -> always closes pinch gesture with `.ended`.
        let lift = engine.process(TouchSample(timestamp: 0.06))
        XCTAssertEqual(lift, [.pinchZoom(magnificationDelta: 0, phase: .ended)])
    }

    func testTwoFingerNavigationSwipeInNavigationSwipeMode() {
        var settings = TrackpadSettings.default
        settings.twoFingerSwipeMode = .navigationSwipeEvent
        let engine = TrackpadEngine(settings: settings, systemNaturalScrolling: true)

        // Brisk horizontal swipe right (+15mm in 80ms) -> Back under Natural Scrolling.
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.25, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.35, y: 0.5)
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.40, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.50, y: 0.5)
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.06,
            primary: TouchPoint(slot: 0, x: 0.60, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.70, y: 0.5)
        ))
        let lift = engine.process(TouchSample(timestamp: 0.08))
        XCTAssertEqual(lift, [
            .scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none),
            .navigationSwipe(direction: .back),
        ])
    }
}
