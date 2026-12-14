import XCTest
@testable import TrackpadCore

final class PointerAndClickTests: XCTestCase {
    func testOneFingerRelativeMovement() {
        let engine = TrackpadEngine()
        var actions: [TrackpadAction] = []

        actions += engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.30, y: 0.50)))
        actions += engine.process(TouchSample(timestamp: 0.01, primary: TouchPoint(slot: 0, x: 0.38, y: 0.50)))
        actions += engine.process(TouchSample(timestamp: 0.02, primary: TouchPoint(slot: 0, x: 0.46, y: 0.55)))
        actions += engine.process(TouchSample(timestamp: 0.03))

        let moves = actions.compactMap { action -> (Double, Double)? in
            if case let .moveCursorRelative(dx, dy) = action { return (dx, dy) }
            return nil
        }

        XCTAssertEqual(moves.count, 2)
        XCTAssertGreaterThan(moves[0].0, 0)
        XCTAssertEqual(moves[0].1, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(moves[1].0, 0)
        XCTAssertGreaterThan(moves[1].1, 0)
    }

    func testAbsoluteModeMapsDirectlyToScreen() {
        var settings = TrackpadSettings.default
        settings.absoluteMode = true
        settings.absoluteModeMargin = 0.0
        let engine = TrackpadEngine(settings: settings)

        let a1 = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.25, y: 0.75)))
        XCTAssertEqual(a1, [.moveCursorAbsolute(normalizedX: 0.25, normalizedY: 0.75)])

        let a2 = engine.process(TouchSample(timestamp: 0.02, primary: TouchPoint(slot: 0, x: 0.80, y: 0.20)))
        XCTAssertEqual(a2, [.moveCursorAbsolute(normalizedX: 0.80, normalizedY: 0.20)])
    }

    func testSingleTapToClickImmediateWhenTapDragDisabled() {
        var settings = TrackpadSettings.default
        settings.tapToClickEnabled = true
        settings.tapToDragEnabled = false
        let engine = TrackpadEngine(settings: settings)

        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5))).isEmpty)
        let lift = engine.process(TouchSample(timestamp: 0.06))
        XCTAssertEqual(lift, [.leftClick(clickCount: 1)])
    }

    func testSingleTapCommitsAfterTapDragWindowWhenTapDragEnabled() {
        let engine = TrackpadEngine() // tapToClick = true, tapToDrag = true
        _ = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        let lift = engine.process(TouchSample(timestamp: 0.06))
        XCTAssertTrue(lift.isEmpty, "Should wait briefly for tap-drag before committing single tap")

        // Still inside 160ms window.
        XCTAssertTrue(engine.tick(timestamp: 0.15).isEmpty)
        // Past 160ms window -> commits click!
        let committed = engine.tick(timestamp: 0.25)
        XCTAssertEqual(committed, [.leftClick(clickCount: 1)])
    }

    func testTapAndDragEmitsMouseDownMoveAndMouseUp() {
        let engine = TrackpadEngine()
        // First tap
        _ = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.40, y: 0.50)))
        _ = engine.process(TouchSample(timestamp: 0.05))

        // Second touch within tapDragWindow (0.16s) + drag right
        _ = engine.process(TouchSample(timestamp: 0.12, primary: TouchPoint(slot: 0, x: 0.40, y: 0.50)))
        let dragStart = engine.process(TouchSample(timestamp: 0.14, primary: TouchPoint(slot: 0, x: 0.50, y: 0.50)))
        XCTAssertEqual(dragStart.first, .leftMouseDown(clickCount: 1))
        XCTAssertTrue(dragStart.contains { if case .moveCursorRelative = $0 { return true }; return false })

        let dragMore = engine.process(TouchSample(timestamp: 0.16, primary: TouchPoint(slot: 0, x: 0.60, y: 0.50)))
        XCTAssertTrue(dragMore.contains { if case .moveCursorRelative = $0 { return true }; return false })

        // Lift finger -> mouseUp!
        let release = engine.process(TouchSample(timestamp: 0.18))
        XCTAssertEqual(release, [.leftMouseUp(clickCount: 1)])
    }

    func testRapidDoubleTapProducesDoubleClick() {
        let engine = TrackpadEngine()
        // Tap 1
        _ = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        _ = engine.process(TouchSample(timestamp: 0.05))
        // Tap 2 inside tapDragWindow
        _ = engine.process(TouchSample(timestamp: 0.11, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        let secondLift = engine.process(TouchSample(timestamp: 0.16))

        XCTAssertEqual(secondLift, [.leftClick(clickCount: 1), .leftClick(clickCount: 2)])
    }

    func testTapToClickDisabledSuppressesTap() {
        var settings = TrackpadSettings.default
        settings.tapToClickEnabled = false
        let engine = TrackpadEngine(settings: settings)

        _ = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.05)).isEmpty)
        XCTAssertTrue(engine.tick(timestamp: 0.50).isEmpty)
    }

    func testPhysicalPadClickAndDrag() {
        let engine = TrackpadEngine()
        let down = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.3, y: 0.5),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(down, [.leftMouseDown(clickCount: 1)])

        let drag = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.5),
            isPadButtonPressed: true
        ))
        XCTAssertTrue(drag.contains { if case .moveCursorRelative(let dx, _) = $0 { return dx > 0 }; return false })

        let up = engine.process(TouchSample(
            timestamp: 0.04,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.5),
            isPadButtonPressed: false
        ))
        XCTAssertEqual(up, [.leftMouseUp(clickCount: 1)])
    }

    func testPhysicalTwoFingerClickProducesImmediateRightClick() {
        let engine = TrackpadEngine()
        let click = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(click, [.rightClick])

        // Releasing button & fingers must not emit leftMouseUp or a second rightClick.
        let releaseBtn = engine.process(TouchSample(
            timestamp: 0.05,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5),
            isPadButtonPressed: false
        ))
        XCTAssertTrue(releaseBtn.isEmpty)

        let lift = engine.process(TouchSample(timestamp: 0.08))
        XCTAssertTrue(lift.isEmpty)
        XCTAssertTrue(engine.tick(timestamp: 0.50).isEmpty)
    }

    func testStaggeredTwoFingerLandingAvoidsStrayCursorJump() {
        let engine = TrackpadEngine()
        // Finger 1 lands, 15ms later finger 2 lands slightly shifted -> should not emit cursor move.
        let a1 = engine.process(TouchSample(timestamp: 0.000, primary: TouchPoint(slot: 0, x: 0.40, y: 0.50)))
        let a2 = engine.process(TouchSample(timestamp: 0.015, primary: TouchPoint(slot: 0, x: 0.405, y: 0.50)))
        let a3 = engine.process(TouchSample(
            timestamp: 0.020,
            primary: TouchPoint(slot: 0, x: 0.405, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.60, y: 0.50)
        ))

        let all = a1 + a2 + a3
        XCTAssertFalse(all.contains { if case .moveCursorRelative = $0 { return true }; return false })
    }
}
