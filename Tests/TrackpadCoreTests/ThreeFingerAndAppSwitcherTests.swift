import XCTest
@testable import TrackpadCore

final class ThreeFingerAndAppSwitcherTests: XCTestCase {
    func testEmulatedThreeFingerSwipeUpTriggersMissionControlAndAllowsWindowPick() {
        let engine = TrackpadEngine()

        // Hold L1 (threeFingerModifier) + 2 fingers, swipe upward.
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.80),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.80),
            isThreeFingerModifierHeld: true
        ))

        let mid = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.45),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.45),
            isThreeFingerModifierHeld: true
        ))
        XCTAssertEqual(mid.count, 2)
        if case let .dockSwipe(axis, progress, _, phase, committed) = mid[0] {
            XCTAssertEqual(axis, .vertical)
            XCTAssertEqual(progress, 0, accuracy: 1e-6)
            XCTAssertEqual(phase, .began)
            XCTAssertNil(committed)
        } else {
            XCTFail("Expected dockSwipe began")
        }
        if case let .dockSwipe(axis, progress, _, phase, _) = mid[1] {
            XCTAssertEqual(axis, .vertical)
            XCTAssertGreaterThan(progress, 0.5)
            XCTAssertEqual(phase, .changed)
        } else {
            XCTFail("Expected dockSwipe changed")
        }

        // Lift fingers -> commits Mission Control (.up).
        let end = engine.process(TouchSample(timestamp: 0.06, isThreeFingerModifierHeld: false))
        if case let .dockSwipe(axis, _, _, phase, committed) = end.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .up)
        } else {
            XCTFail("Expected dockSwipe ended with .up, got \(end)")
        }

        // While Mission Control is open: 1-finger move cursor + tap to pick a window.
        _ = engine.process(TouchSample(timestamp: 0.20, primary: TouchPoint(slot: 0, x: 0.40, y: 0.50)))
        let move = engine.process(TouchSample(timestamp: 0.23, primary: TouchPoint(slot: 0, x: 0.55, y: 0.40)))
        XCTAssertTrue(move.contains { if case .moveCursorRelative = $0 { return true }; return false })
        _ = engine.process(TouchSample(timestamp: 0.25))

        // Tap to pick the window.
        _ = engine.process(TouchSample(timestamp: 0.30, primary: TouchPoint(slot: 0, x: 0.55, y: 0.40)))
        _ = engine.process(TouchSample(timestamp: 0.35))
        let click = engine.tick(timestamp: 0.55)
        XCTAssertEqual(click, [.leftClick(clickCount: 1)])
    }

    func testEmulatedThreeFingerSwipeDownTriggersAppExpose() {
        let engine = TrackpadEngine()
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.20),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.20),
            isThreeFingerModifierHeld: true
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.65),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.65),
            isThreeFingerModifierHeld: true
        ))
        let end = engine.process(TouchSample(timestamp: 0.06, isThreeFingerModifierHeld: true))
        if case let .dockSwipe(axis, progress, _, phase, committed) = end.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertLessThan(progress, 0)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .down)
        } else {
            XCTFail("Expected dockSwipe ended with .down")
        }
    }

    func testEmulatedThreeFingerHorizontalSwipeSwitchesSpaces() {
        let engine = TrackpadEngine()
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.65, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.75, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.35, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.45, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        let end = engine.process(TouchSample(timestamp: 0.06, isThreeFingerModifierHeld: true))
        if case let .dockSwipe(axis, progress, _, phase, committed) = end.first {
            XCTAssertEqual(axis, .horizontal)
            XCTAssertLessThan(progress, 0)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .left)
        } else {
            XCTFail("Expected horizontal dockSwipe ended with .left")
        }
    }

    func testThreeFingerPeekAndSlideBackDoesNotCommit() {
        let engine = TrackpadEngine()
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.70),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.70),
            isThreeFingerModifierHeld: true
        ))
        // Peek slightly up
        _ = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.50),
            isThreeFingerModifierHeld: true
        ))
        // Slide all the way back to start
        _ = engine.process(TouchSample(
            timestamp: 0.15,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.68),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.68),
            isThreeFingerModifierHeld: true
        ))
        let end = engine.process(TouchSample(timestamp: 0.20, isThreeFingerModifierHeld: true))
        if case let .dockSwipe(axis, _, _, phase, committed) = end.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertEqual(phase, .ended)
            XCTAssertNil(committed, "Returning to origin should cancel without committing")
        } else {
            XCTFail("Expected cancelled dockSwipe end")
        }
    }

    func testAppSwitcherScrubModeViaDedicatedModifierAndViaSetting() {
        // Test 1: Via dedicated App Switcher modifier (R1) while L1 stays on Switch Spaces.
        let engine = TrackpadEngine()
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.20, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.30, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        // Drag right past activation threshold (> 3mm) -> begin + first step right.
        let start = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.30, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.40, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        XCTAssertEqual(start, [.appSwitcherBegin, .appSwitcherStep(direction: .right)])

        // Scrub right ~14mm (~0.27 normalized width) -> 2 more steps right (step = 6.5mm).
        let scrubRight = engine.process(TouchSample(
            timestamp: 0.05,
            primary: TouchPoint(slot: 0, x: 0.57, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.67, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        XCTAssertEqual(scrubRight, [.appSwitcherStep(direction: .right), .appSwitcherStep(direction: .right)])

        // Scrub left ~8mm -> 1 step left.
        let scrubLeft = engine.process(TouchSample(
            timestamp: 0.08,
            primary: TouchPoint(slot: 0, x: 0.40, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.50, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        XCTAssertEqual(scrubLeft, [.appSwitcherStep(direction: .left)])

        // Lift fingers -> commits selection.
        let commit = engine.process(TouchSample(timestamp: 0.10, isAppSwitcherModifierHeld: false))
        XCTAssertEqual(commit, [.appSwitcherCommit])

        // Test 2: Via threeFingerHorizontalMode = .appSwitcher with L1.
        var settings = TrackpadSettings.default
        settings.threeFingerHorizontalMode = .appSwitcher
        let engine2 = TrackpadEngine(settings: settings)
        _ = engine2.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.50, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.60, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        let start2 = engine2.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.35, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.45, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        XCTAssertEqual(start2, [.appSwitcherBegin, .appSwitcherStep(direction: .left)])
        let commit2 = engine2.process(TouchSample(timestamp: 0.04, isThreeFingerModifierHeld: false))
        XCTAssertEqual(commit2, [.appSwitcherCommit])
    }
}
