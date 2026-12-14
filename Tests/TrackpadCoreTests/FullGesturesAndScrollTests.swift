import XCTest
@testable import TrackpadCore

final class FullGesturesAndScrollTests: XCTestCase {
    // MARK: - DualSense Lift & Landing Transient Filter

    func testTouchFilterSuppressesXZeroBeforeYZeroLiftTransient() {
        var filter = DualSenseTouchFilter()

        // Active touch at rawX = -0.60, rawY = 0.27
        let p0 = filter.filter(slot: 0, rawX: -0.60, rawY: 0.27)
        XCTAssertNotNil(p0)
        XCTAssertEqual(p0!.position.x, 0.20, accuracy: 1e-4)

        // GameController zeros xAxis one callback before yAxis -> must hold previous point, NOT jump to x = 0.5!
        let transient = filter.filter(slot: 0, rawX: 0.0, rawY: 0.27)
        XCTAssertNotNil(transient)
        XCTAssertEqual(transient!.position.x, 0.20, accuracy: 1e-4)

        // Even if a button callback reads the exact same stale (0.0, 0.27), still held without teleporting.
        let repeated = filter.filter(slot: 0, rawX: 0.0, rawY: 0.27)
        XCTAssertEqual(repeated!.position.x, 0.20, accuracy: 1e-4)

        // Second callback zeros yAxis -> clean lift (nil).
        XCTAssertNil(filter.filter(slot: 0, rawX: 0.0, rawY: 0.0))
    }

    func testTouchFilterSuppressesYZeroBeforeXZeroLiftAndLandingTransients() {
        var filter = DualSenseTouchFilter()

        // Landing transient: rawX = 0.0, rawY = 0.27 before rawX arrives -> deferred as nil.
        XCTAssertNil(filter.filter(slot: 0, rawX: 0.0, rawY: 0.27))

        // Real landing coordinates arrive -> accepted cleanly.
        let landed = filter.filter(slot: 0, rawX: 0.50, rawY: 0.27)
        XCTAssertNotNil(landed)
        XCTAssertEqual(landed!.position.x, 0.75, accuracy: 1e-4)

        // Lift transient with rawY zeroing before rawX -> holds previous Y, no jump to y = 0.5.
        let yTransient = filter.filter(slot: 0, rawX: 0.50, rawY: 0.0)
        XCTAssertNotNil(yTransient)
        XCTAssertEqual(yTransient!.position.y, landed!.position.y, accuracy: 1e-4)

        // Full lift.
        XCTAssertNil(filter.filter(slot: 0, rawX: 0.0, rawY: 0.0))
    }

    func testTouchFilterAllowsSmoothCenterlineCrossing() {
        var filter = DualSenseTouchFilter()
        let p1 = filter.filter(slot: 0, rawX: -0.02, rawY: 0.30)
        let p2 = filter.filter(slot: 0, rawX: 0.0, rawY: 0.30)
        let p3 = filter.filter(slot: 0, rawX: 0.02, rawY: 0.30)
        XCTAssertNotNil(p1)
        XCTAssertNotNil(p2)
        XCTAssertNotNil(p3)
        XCTAssertEqual(p2!.position.x, 0.50, accuracy: 1e-4)
    }

    func testRealisticL1HorizontalAndVerticalSwipesWithSeparateAxisCallbacksAndLiftTransients() {
        // Horizontal swipe LEFT with L1 held; on lift, x drops to 0 before y (would reverse direction without filter!).
        let engine = TrackpadEngine()
        var filter = DualSenseTouchFilter()

        func feed(_ t: Double, _ p0: (Float, Float), _ p1: (Float, Float), l1: Bool = true) -> [TrackpadAction] {
            engine.process(TouchSample(
                timestamp: t,
                primary: filter.filter(slot: 0, rawX: p0.0, rawY: p0.1),
                secondary: filter.filter(slot: 1, rawX: p1.0, rawY: p1.1),
                isThreeFingerModifierHeld: l1
            ))
        }

        _ = feed(0.000, (0.40, 0.20), (0.60, 0.20))
        // Separate X callbacks moving left
        _ = feed(0.010, (0.20, 0.20), (0.40, 0.20))
        _ = feed(0.020, (-0.10, 0.20), (0.10, 0.20))
        _ = feed(0.030, (-0.45, 0.20), (-0.25, 0.20))
        // Lift transient: primary rawX snaps to 0.0 while rawY is still 0.20!
        let transientActions = feed(0.035, (0.00, 0.20), (-0.25, 0.20))
        XCTAssertFalse(transientActions.contains {
            if case let .dockSwipe(_, progress, _, _, _) = $0 { return progress > 0 }
            return false
        })
        // Primary rawY now drops to 0.0 -> clean end with .left!
        let endActions = feed(0.036, (0.00, 0.00), (-0.25, 0.20))
        if case let .dockSwipe(axis, progress, _, phase, committed) = endActions.first {
            XCTAssertEqual(axis, .horizontal)
            XCTAssertLessThan(progress, -0.25)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .left)
        } else {
            XCTFail("Expected horizontal .left dockSwipe commit despite lift transient, got \(endActions)")
        }

        // Complete secondary lift
        _ = feed(0.037, (0.00, 0.00), (0.00, 0.20), l1: false)
        _ = feed(0.038, (0.00, 0.00), (0.00, 0.00), l1: false)

        // Vertical swipe UP (Mission Control) with L1 + lift transient
        _ = feed(0.200, (-0.30, -0.60), (0.30, -0.60))
        _ = feed(0.215, (-0.30, 0.10), (0.30, 0.10))
        _ = feed(0.230, (-0.30, 0.65), (0.30, 0.65))
        _ = feed(0.235, (0.00, 0.65), (0.30, 0.65)) // x->0 lift transient
        let upEnd = feed(0.236, (0.00, 0.00), (0.30, 0.65))
        if case let .dockSwipe(axis, progress, _, phase, committed) = upEnd.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertGreaterThan(progress, 0.5)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .up)
        } else {
            XCTFail("Expected vertical .up Mission Control commit, got \(upEnd)")
        }
    }

    // MARK: - Velocity-Accelerated Symmetric Scrolling & Staggered-Lift Momentum

    func testFastScrollFlickAcceleratesMoreThanSlowDragOverSameDistance() {
        let slowEngine = TrackpadEngine()
        var slowTotalY = 0.0
        _ = slowEngine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.80),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.80)
        ))
        // Slow drag: 10 steps over 1.0s
        for i in 1...10 {
            let y = 0.80 - Double(i) * 0.06
            let actions = slowEngine.process(TouchSample(
                timestamp: Double(i) * 0.10,
                primary: TouchPoint(slot: 0, x: 0.4, y: y),
                secondary: TouchPoint(slot: 1, x: 0.6, y: y)
            ))
            for case let .scroll(_, dy, _, _) in actions { slowTotalY += abs(dy) }
        }

        let fastEngine = TrackpadEngine()
        var fastTotalY = 0.0
        _ = fastEngine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.80),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.80)
        ))
        // Fast flick: same 10 steps over 0.08s
        for i in 1...10 {
            let y = 0.80 - Double(i) * 0.06
            let actions = fastEngine.process(TouchSample(
                timestamp: Double(i) * 0.008,
                primary: TouchPoint(slot: 0, x: 0.4, y: y),
                secondary: TouchPoint(slot: 1, x: 0.6, y: y)
            ))
            for case let .scroll(_, dy, _, _) in actions { fastTotalY += abs(dy) }
        }

        XCTAssertGreaterThan(fastTotalY, slowTotalY * 2.5, "Fast flick should cover much more scroll distance than slow drag")
    }

    func testScrollUpAndScrollDownMirroredStreamsProduceMirroredOutputAndMomentum() {
        func runScrollStream(direction: Float) -> (activeDeltaY: Double, momentumDeltaY: Double, momentumPhases: [MomentumPhase]) {
            let engine = TrackpadEngine()
            var filter = DualSenseTouchFilter()
            var activeY = 0.0
            var momentumY = 0.0
            var phases: [MomentumPhase] = []

            let rawYSteps: [Float] = [-0.70, -0.45, -0.15, 0.15, 0.45, 0.70].map { $0 * direction }
            for (idx, ry) in rawYSteps.enumerated() {
                let t = Double(idx) * 0.010
                let acts = engine.process(TouchSample(
                    timestamp: t,
                    primary: filter.filter(slot: 0, rawX: -0.35, rawY: ry),
                    secondary: filter.filter(slot: 1, rawX: 0.35, rawY: ry)
                ))
                for case let .scroll(_, dy, _, _) in acts { activeY += dy }
            }

            // Realistic lift: x zeros before y on primary, staggered secondary lift 1->0!
            let lastY = rawYSteps.last!
            _ = engine.process(TouchSample(
                timestamp: 0.055,
                primary: filter.filter(slot: 0, rawX: 0.0, rawY: lastY),
                secondary: filter.filter(slot: 1, rawX: 0.35, rawY: lastY)
            ))
            _ = engine.process(TouchSample(
                timestamp: 0.056,
                primary: filter.filter(slot: 0, rawX: 0.0, rawY: 0.0),
                secondary: filter.filter(slot: 1, rawX: 0.35, rawY: lastY)
            ))
            _ = engine.process(TouchSample(
                timestamp: 0.062,
                primary: filter.filter(slot: 0, rawX: 0.0, rawY: 0.0),
                secondary: filter.filter(slot: 1, rawX: 0.0, rawY: lastY)
            ))
            _ = engine.process(TouchSample(
                timestamp: 0.064,
                primary: filter.filter(slot: 0, rawX: 0.0, rawY: 0.0),
                secondary: filter.filter(slot: 1, rawX: 0.0, rawY: 0.0)
            ))

            var t = 0.064
            for _ in 0..<240 {
                t += 1.0 / 120.0
                for case let .scroll(_, dy, _, mPhase) in engine.tick(timestamp: t) where mPhase != .none {
                    momentumY += dy
                    phases.append(mPhase)
                }
            }
            return (activeY, momentumY, phases)
        }

        // direction = +1 -> fingers move UP (scroll DOWN page, negative dy with natural scrolling)
        // direction = -1 -> fingers move DOWN (scroll UP page, positive dy with natural scrolling)
        let scrollDown = runScrollStream(direction: 1.0)
        let scrollUp = runScrollStream(direction: -1.0)

        XCTAssertLessThan(scrollDown.activeDeltaY, -100)
        XCTAssertGreaterThan(scrollUp.activeDeltaY, 100)
        XCTAssertEqual(scrollDown.activeDeltaY, -scrollUp.activeDeltaY, accuracy: 1e-6, "Active scroll distance must be symmetric")

        XCTAssertLessThan(scrollDown.momentumDeltaY, -100, "Scrolling down must coast with momentum")
        XCTAssertGreaterThan(scrollUp.momentumDeltaY, 100, "Scrolling up must coast with momentum")
        XCTAssertEqual(scrollDown.momentumDeltaY, -scrollUp.momentumDeltaY, accuracy: 1e-6, "Momentum distance must be symmetric")
        XCTAssertEqual(scrollDown.momentumPhases.first, .begin)
        XCTAssertEqual(scrollDown.momentumPhases.last, .end)
        XCTAssertEqual(scrollDown.momentumPhases, scrollUp.momentumPhases)
    }

    func testStaggeredLiftPreservesMomentumAndNewTouchCancelsIt() {
        let engine = TrackpadEngine()
        for i in 0...5 {
            let y = 0.85 - Double(i) * 0.12
            _ = engine.process(TouchSample(
                timestamp: Double(i) * 0.010,
                primary: TouchPoint(slot: 0, x: 0.4, y: y),
                secondary: TouchPoint(slot: 1, x: 0.6, y: y)
            ))
        }
        // Staggered 2 -> 1 -> 0 lift
        let end = engine.process(TouchSample(timestamp: 0.055, primary: TouchPoint(slot: 0, x: 0.4, y: 0.25)))
        XCTAssertEqual(end, [.scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none)])
        // Trailing finger wobbles slightly before lifting -> must NOT cancel momentum!
        _ = engine.process(TouchSample(timestamp: 0.060, primary: TouchPoint(slot: 0, x: 0.402, y: 0.248)))
        XCTAssertTrue(engine.momentum.isCoasting)
        _ = engine.process(TouchSample(timestamp: 0.065))
        XCTAssertTrue(engine.momentum.isCoasting)

        let beginTick = engine.tick(timestamp: 0.073)
        XCTAssertTrue(beginTick.contains { if case .scroll(_, _, .none, .begin) = $0 { return true }; return false })

        // New touch-down from idle cancels momentum immediately with .end
        let cancelled = engine.process(TouchSample(timestamp: 0.085, primary: TouchPoint(slot: 0, x: 0.5, y: 0.5)))
        XCTAssertEqual(cancelled, [.scroll(deltaX: 0, deltaY: 0, phase: .none, momentumPhase: .end)])
        XCTAssertFalse(engine.momentum.isCoasting)
    }

    // MARK: - Full macOS Trackpad Gesture Suite

    func testSecondaryClickCornerModes() {
        var settings = TrackpadSettings.default
        settings.secondaryClickMode = .bottomRightCorner
        let rightEngine = TrackpadEngine(settings: settings)
        let rightClick = rightEngine.process(TouchSample(
            timestamp: 0.0,
            primary: TouchPoint(slot: 0, x: 0.85, y: 0.85),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(rightClick, [.rightClick])

        settings.secondaryClickMode = .bottomLeftCorner
        let leftEngine = TrackpadEngine(settings: settings)
        let leftCornerClick = leftEngine.process(TouchSample(
            timestamp: 0.0,
            primary: TouchPoint(slot: 0, x: 0.15, y: 0.85),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(leftCornerClick, [.rightClick])
    }

    func testTapAndAHalfDragLockHoldsUntilTapDrops() {
        var settings = TrackpadSettings.default
        settings.tapToDragLockEnabled = true
        let engine = TrackpadEngine(settings: settings)

        // Tap 1
        _ = engine.process(TouchSample(timestamp: 0.00, primary: TouchPoint(slot: 0, x: 0.3, y: 0.5)))
        _ = engine.process(TouchSample(timestamp: 0.05))
        // Touch & drag
        _ = engine.process(TouchSample(timestamp: 0.10, primary: TouchPoint(slot: 0, x: 0.3, y: 0.5)))
        let startDrag = engine.process(TouchSample(timestamp: 0.13, primary: TouchPoint(slot: 0, x: 0.45, y: 0.5)))
        XCTAssertEqual(startDrag.first, .leftMouseDown(clickCount: 1))

        // Lift finger -> Drag Lock keeps leftMouseDown held (no leftMouseUp yet!).
        let lift = engine.process(TouchSample(timestamp: 0.16))
        XCTAssertTrue(lift.isEmpty)

        // Touch & move again -> continues dragging without emitting a second leftMouseDown!
        _ = engine.process(TouchSample(timestamp: 0.30, primary: TouchPoint(slot: 0, x: 0.20, y: 0.5)))
        let continueDrag = engine.process(TouchSample(timestamp: 0.33, primary: TouchPoint(slot: 0, x: 0.40, y: 0.5)))
        XCTAssertTrue(continueDrag.contains { if case .moveCursorRelative = $0 { return true }; return false })
        XCTAssertFalse(continueDrag.contains { if case .leftMouseDown = $0 { return true }; return false })

        // Lift again -> still locked; then quick tap -> drops with leftMouseUp!
        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.36)).isEmpty)
        _ = engine.process(TouchSample(timestamp: 0.45, primary: TouchPoint(slot: 0, x: 0.40, y: 0.5)))
        let dropped = engine.process(TouchSample(timestamp: 0.50))
        XCTAssertEqual(dropped, [.leftMouseUp(clickCount: 1)])
    }

    func testThreeFingerTapLookUpAndForceClickHoldAndModifierClick() {
        let engine = TrackpadEngine()

        // 1. Emulated 3-finger tap (L1 + 2-finger tap) -> .lookUp
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        let lookUp = engine.process(TouchSample(timestamp: 0.08, isThreeFingerModifierHeld: true))
        XCTAssertEqual(lookUp, [.lookUp])

        // 2. L1 + physical click -> .forceClick
        let modForce = engine.process(TouchSample(
            timestamp: 0.30,
            primary: TouchPoint(slot: 0, x: 0.5, y: 0.5),
            isPadButtonPressed: true,
            isThreeFingerModifierHeld: true
        ))
        XCTAssertEqual(modForce, [.forceClick])
        _ = engine.process(TouchSample(timestamp: 0.35, isPadButtonPressed: false, isThreeFingerModifierHeld: false))

        // 3. Long stationary physical press (0.5s) -> releases initial mouseDown and emits .forceClick
        let down = engine.process(TouchSample(
            timestamp: 1.00,
            primary: TouchPoint(slot: 0, x: 0.5, y: 0.5),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(down, [.leftMouseDown(clickCount: 1)])
        XCTAssertTrue(engine.tick(timestamp: 1.40).isEmpty)
        let holdForce = engine.tick(timestamp: 1.55)
        XCTAssertEqual(holdForce, [.leftMouseUp(clickCount: 1), .forceClick])
        // Releasing after forceClick must not emit a duplicate leftMouseUp.
        let release = engine.process(TouchSample(timestamp: 1.65, isPadButtonPressed: false))
        XCTAssertTrue(release.isEmpty)
    }

    func testThreeFingerDragAndFourFingerSystemGesturesCoexist() {
        var settings = TrackpadSettings.default
        settings.threeFingerDragEnabled = true
        let engine = TrackpadEngine(settings: settings)

        // L1 + 2-finger drag -> Three-Finger Drag (leftMouseDown -> move -> leftMouseUp)
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.3, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.4, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        let dragStart = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.55, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        XCTAssertEqual(dragStart.first, .leftMouseDown(clickCount: 1))
        XCTAssertTrue(dragStart.contains { if case .moveCursorRelative = $0 { return true }; return false })
        let dragEnd = engine.process(TouchSample(timestamp: 0.05, isThreeFingerModifierHeld: false))
        XCTAssertEqual(dragEnd, [.leftMouseUp(clickCount: 1)])

        // L1+R1 (4-finger modifier) + 2-finger swipe up -> still triggers Mission Control!
        _ = engine.process(TouchSample(
            timestamp: 0.20,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.8),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.8),
            isThreeFingerModifierHeld: true,
            isFourFingerModifierHeld: true
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.23,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.3),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.3),
            isThreeFingerModifierHeld: true,
            isFourFingerModifierHeld: true
        ))
        let mcEnd = engine.process(TouchSample(timestamp: 0.26))
        if case let .dockSwipe(axis, _, _, phase, committed) = mcEnd.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .up)
        } else {
            XCTFail("Expected 4-finger Mission Control swipe, got \(mcEnd)")
        }
    }

    func testTwoFingerRotateEmitsPhasedRotationDegrees() {
        let engine = TrackpadEngine()
        // Start with 2 fingers horizontally aligned around center (0.5, 0.5)
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.35, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.65, y: 0.50)
        ))
        // Rotate clockwise (left finger moves up, right finger moves down) -> negative degrees in AppKit
        let rot = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.38, y: 0.32),
            secondary: TouchPoint(slot: 1, x: 0.62, y: 0.68)
        ))
        XCTAssertEqual(rot.first, .rotate(rotationDegrees: 0, phase: .began))
        if case let .rotate(deg, phase) = rot.last {
            XCTAssertEqual(phase, .changed)
            XCTAssertLessThan(deg, -10.0)
        } else {
            XCTFail("Expected rotate changed event, got \(rot)")
        }

        let end = engine.process(TouchSample(timestamp: 0.06))
        XCTAssertEqual(end, [.rotate(rotationDegrees: 0, phase: .ended)])
    }

    func testNotificationCenterRightEdgeTwoFingerSwipeLeft() {
        let engine = TrackpadEngine()
        // Land 2 fingers near right edge (x >= 0.78)
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.82, y: 0.40),
            secondary: TouchPoint(slot: 1, x: 0.88, y: 0.60)
        ))
        // Swipe left >= 5mm (~0.10 normalized width)
        let swipe = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.66, y: 0.40),
            secondary: TouchPoint(slot: 1, x: 0.72, y: 0.60)
        ))
        XCTAssertEqual(swipe, [.notificationCenter])
    }

    func testShowDesktopSpreadAndLaunchpadPinchViaDockSwipe() {
        let engine = TrackpadEngine()

        // L1 + 2-finger spread apart -> Show Desktop (.pinch, .spread)
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.55, y: 0.50),
            isThreeFingerModifierHeld: true
        ))
        let spread = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.25, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.75, y: 0.50),
            isThreeFingerModifierHeld: true
        ))
        if case let .dockSwipe(axis, _, _, phase, _) = spread.first {
            XCTAssertEqual(axis, .pinch)
            XCTAssertEqual(phase, .began)
        } else {
            XCTFail("Expected pinch dockSwipe began")
        }
        let spreadEnd = engine.process(TouchSample(timestamp: 0.06))
        if case let .dockSwipe(axis, progress, _, phase, committed) = spreadEnd.first {
            XCTAssertEqual(axis, .pinch)
            XCTAssertGreaterThan(progress, 0.5)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .spread)
        } else {
            XCTFail("Expected Show Desktop .spread commit, got \(spreadEnd)")
        }

        // L1 + 2-finger pinch together -> Launchpad / Apps (.pinch, .pinchIn)
        _ = engine.process(TouchSample(
            timestamp: 0.20,
            primary: TouchPoint(slot: 0, x: 0.25, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.75, y: 0.50),
            isThreeFingerModifierHeld: true
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.23,
            primary: TouchPoint(slot: 0, x: 0.45, y: 0.50),
            secondary: TouchPoint(slot: 1, x: 0.55, y: 0.50),
            isThreeFingerModifierHeld: true
        ))
        let pinchEnd = engine.process(TouchSample(timestamp: 0.26))
        if case let .dockSwipe(axis, progress, _, phase, committed) = pinchEnd.first {
            XCTAssertEqual(axis, .pinch)
            XCTAssertLessThan(progress, -0.5)
            XCTAssertEqual(phase, .ended)
            XCTAssertEqual(committed, .pinchIn)
        } else {
            XCTFail("Expected Launchpad/Apps .pinchIn commit, got \(pinchEnd)")
        }
    }

    func testThreeFingerHorizontalSwipeBetweenPagesVariant() {
        var settings = TrackpadSettings.default
        settings.threeFingerHorizontalMode = .swipeBetweenPages
        let engine = TrackpadEngine(settings: settings, systemNaturalScrolling: true)

        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.30, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.40, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        let swipeRight = engine.process(TouchSample(
            timestamp: 0.03,
            primary: TouchPoint(slot: 0, x: 0.50, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.60, y: 0.5),
            isThreeFingerModifierHeld: true
        ))
        XCTAssertEqual(swipeRight, [.navigationSwipe(direction: .back)])
    }
}
