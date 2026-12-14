#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Pure Swift gesture recognition, pointer physics, and scroll momentum engine.
/// Feed timestamped `TouchSample` snapshots via `process(_:)` and periodic frames via `tick(timestamp:)`.
public final class TrackpadEngine {
    // MARK: - Tuning Constants

    public struct Tuning: Sendable, Equatable {
        public var tapMaxDuration: Double = 0.22
        public var tapMaxTravelMM: Double = 2.8
        public var tapDragWindow: Double = 0.16
        public var tapDragMaxDistanceMM: Double = 6.5
        public var tapDragMoveThresholdMM: Double = 1.6
        public var tapHoldToDragDelay: Double = 0.18
        public var doubleClickWindow: Double = 0.35
        public var doubleClickMaxDistanceMM: Double = 4.5
        public var moveStartThresholdMM: Double = 1.1
        public var landingSettleSeconds: Double = 0.028

        public var cornerClickWidthFraction: Double = 0.30
        public var cornerClickHeightFraction: Double = 0.35
        public var forceClickHoldSeconds: Double = 0.50

        public var twoFingerTapMaxDuration: Double = 0.26
        public var twoFingerTapMaxTravelMM: Double = 4.0
        public var twoFingerTapMaxSepDeltaMM: Double = 4.0
        public var smartZoomDoubleTapWindow: Double = 0.24

        public var scrollActivationMM: Double = 2.0
        public var scrollPointsPerMM: Double = 14.0
        public var pinchActivationMM: Double = 3.2
        public var rotateActivationDegrees: Double = 8.0

        public var navSwipeMinDistanceMM: Double = 10.0
        public var navSwipeMaxDuration: Double = 0.35
        public var navSwipeMinSpeedMMPerSec: Double = 30.0
        public var navSwipeHorizontalDominance: Double = 1.8

        public var notificationCenterEdgeX: Double = 0.78
        public var notificationCenterActivationMM: Double = 5.0

        public var threeFingerActivationMM: Double = 3.0
        public var dockVerticalFullSwipeMM: Double = 11.0
        public var dockHorizontalFullSwipeMM: Double = 22.0
        public var dockPinchFullSwipeMM: Double = 14.0
        public var dockCommitProgressThreshold: Double = 0.25
        public var dockCommitVelocityThreshold: Double = 1.2

        public var appSwitcherStepDistanceMM: Double = 6.5
        public var multiTouchSettleCooldown: Double = 0.14
        public var settleResumeMoveMM: Double = 2.5
        public var absoluteModeToggleHoldSeconds: Double = 1.0

        public init() {}
    }

    // MARK: - Public State

    public var settings: TrackpadSettings
    public var systemNaturalScrolling: Bool
    public var curve: AccelerationCurve
    public var tuning: Tuning
    public private(set) var momentum: MomentumScroller

    // MARK: - Internal State

    private struct PendingTap {
        var timestamp: Double
        var position: Point2D
        var clickCount: Int
    }

    private enum PhysicalButtonKind: Equatable {
        case none
        case leftDrag(clickCount: Int, pressStartTime: Double, startPos: Point2D, maxTravelMM: Double)
        case rightClick
        case forceClicked
    }

    private enum GestureState {
        case idle
        case oneFingerTouchDown(
            slot: Int,
            startPos: Point2D,
            lastPos: Point2D,
            startTime: Double,
            lastTime: Double,
            maxTravelMM: Double,
            fromPendingTap: PendingTap?
        )
        case oneFingerMoving(
            slot: Int,
            lastPos: Point2D,
            lastTime: Double
        )
        case tapDrag(
            slot: Int,
            lastPos: Point2D,
            lastTime: Double
        )
        case tapDragLocked
        case tapDragLockedTouchDown(
            slot: Int,
            startPos: Point2D,
            lastPos: Point2D,
            startTime: Double,
            lastTime: Double,
            maxTravelMM: Double
        )
        case twoFingerTouchDown(
            startP1: Point2D,
            startP2: Point2D,
            startCentroid: Point2D,
            startSeparationMM: Double,
            startAngleRad: Double,
            startTime: Double,
            lastTime: Double,
            maxCentroidTravelMM: Double,
            maxSepDeltaMM: Double,
            hadThreeFingerMod: Bool,
            hadFourFingerMod: Bool,
            hadAppSwitcherMod: Bool
        )
        case twoFingerScrolling(
            lastCentroid: Point2D,
            startTime: Double,
            lastTime: Double,
            totalDeltaXMM: Double,
            totalDeltaYMM: Double
        )
        case twoFingerPinching(
            lastSeparationMM: Double
        )
        case twoFingerRotating(
            lastAngleRad: Double
        )
        case threeFingerDragging(
            lastCentroid: Point2D,
            lastTime: Double
        )
        case threeFingerDockSwipe(
            axis: DockSwipeAxis,
            startCentroid: Point2D,
            lastCentroid: Point2D,
            startSeparationMM: Double,
            progress: Double,
            velocity: Double,
            lastTime: Double,
            usesFourFingerMod: Bool
        )
        case appSwitcherScrub(
            lastCentroidXMM: Double,
            accumulatedMM: Double
        )
        case settlingAfterMultiTouch(
            endTime: Double,
            anchorPos: Point2D?,
            anchorSlot: Int?,
            requireFullLift: Bool
        )
    }

    private var state: GestureState = .idle
    private var physicalButtonKind: PhysicalButtonKind = .none
    private var wasPadButtonPressed: Bool = false
    private var absoluteTogglePressStartTime: Double?
    private var didFireAbsoluteToggleForCurrentHold: Bool = false
    private var wasPauseTogglePressed: Bool = false

    private var pendingSingleTap: PendingTap?
    private var pendingTwoFingerTap: PendingTap?

    private var lastClickTime: Double = -.greatestFiniteMagnitude
    private var lastClickPosition: Point2D = .zero
    private var lastClickCount: Int = 0

    public init(
        settings: TrackpadSettings = .default,
        systemNaturalScrolling: Bool = true,
        curve: AccelerationCurve = AccelerationCurve(),
        momentum: MomentumScroller = MomentumScroller(),
        tuning: Tuning = Tuning()
    ) {
        self.settings = settings
        self.systemNaturalScrolling = systemNaturalScrolling
        self.curve = curve
        self.momentum = momentum
        self.tuning = tuning
    }

    // MARK: - Public API

    /// Processes a new controller/touchpad sample and returns ordered macOS actions to inject.
    public func process(_ sample: TouchSample) -> [TrackpadAction] {
        var actions: [TrackpadAction] = []

        // 1. Edge-triggered pause combo (always checked even while paused).
        if sample.isPauseToggleComboPressed && !wasPauseTogglePressed {
            settings.isPaused.toggle()
            if settings.isPaused {
                actions.append(contentsOf: cancelAllActiveGestures())
            }
            actions.append(.pauseToggled(paused: settings.isPaused))
        }
        wasPauseTogglePressed = sample.isPauseToggleComboPressed

        if settings.isPaused {
            wasPadButtonPressed = sample.isPadButtonPressed
            absoluteTogglePressStartTime = nil
            didFireAbsoluteToggleForCurrentHold = false
            return actions
        }

        // 2. Deliberate hold combo (default 1.0s L3+R3) to toggle Absolute Mode.
        if sample.isAbsoluteModeToggleComboPressed {
            if absoluteTogglePressStartTime == nil {
                absoluteTogglePressStartTime = sample.timestamp
                didFireAbsoluteToggleForCurrentHold = false
            }
            evaluateAbsoluteModeHold(at: sample.timestamp, actions: &actions)
        } else {
            absoluteTogglePressStartTime = nil
            didFireAbsoluteToggleForCurrentHold = false
        }

        // 3. Touching or clicking cancels active scroll momentum immediately (MacBook behavior),
        // EXCEPT when a trailing finger is still lifting in `.settlingAfterMultiTouch` from the
        // staggered 2->1->0 lift of the scroll that just started coasting.
        let isSettlingTrailingFinger: Bool
        if case .settlingAfterMultiTouch = state {
            isSettlingTrailingFinger = true
        } else {
            isSettlingTrailingFinger = false
        }
        if momentum.isCoasting && (sample.isPadButtonPressed || (sample.touchCount > 0 && !isSettlingTrailingFinger)) {
            if let endMomentum = momentum.cancel() {
                actions.append(endMomentum)
            }
        }

        // 4. Flush expired timers before handling the new sample.
        flushExpiredPendingTaps(at: sample.timestamp, into: &actions)

        // 5. Physical touchpad click button transitions and stationary Force Click hold.
        handlePhysicalButton(sample, actions: &actions)

        // 6. Touch surface state machine.
        handleTouches(sample, actions: &actions)

        return actions
    }

    /// Periodic frame tick (e.g. 120Hz) for inertial scroll momentum, tap timeout commits,
    /// Force Click hold detection, and deliberate L3+R3 hold-combo detection.
    public func tick(timestamp: Double) -> [TrackpadAction] {
        guard !settings.isPaused else { return [] }
        var actions: [TrackpadAction] = []

        evaluateAbsoluteModeHold(at: timestamp, actions: &actions)
        evaluateForceClickHold(at: timestamp, actions: &actions)
        flushExpiredPendingTaps(at: timestamp, into: &actions)

        // Promote a held tap-drag candidate into an active drag even before moving.
        if case let .oneFingerTouchDown(slot, _, lastPos, startTime, lastTime, _, fromPendingTap) = state,
           fromPendingTap != nil,
           (timestamp - startTime) >= tuning.tapHoldToDragDelay
        {
            state = .tapDrag(slot: slot, lastPos: lastPos, lastTime: lastTime)
            actions.append(.leftMouseDown(clickCount: 1))
        }

        if let scrollAction = momentum.tick(timestamp: timestamp, friction: settings.momentumFriction) {
            actions.append(scrollAction)
        }

        return actions
    }

    /// Cleanly terminates all active stateful gestures (e.g., on controller disconnect, pause, or app quit)
    /// so macOS is never left with a held mouse button, Command key, zoom, rotate, or Dock animation.
    public func reset() -> [TrackpadAction] {
        wasPadButtonPressed = false
        absoluteTogglePressStartTime = nil
        didFireAbsoluteToggleForCurrentHold = false
        wasPauseTogglePressed = false
        return cancelAllActiveGestures()
    }

    // MARK: - Hold Evaluators

    private func evaluateAbsoluteModeHold(at timestamp: Double, actions: inout [TrackpadAction]) {
        guard !didFireAbsoluteToggleForCurrentHold,
              let start = absoluteTogglePressStartTime,
              (timestamp - start) >= tuning.absoluteModeToggleHoldSeconds
        else {
            return
        }
        didFireAbsoluteToggleForCurrentHold = true
        settings.absoluteMode.toggle()
        actions.append(.absoluteModeToggled(enabled: settings.absoluteMode))
    }

    private func evaluateForceClickHold(at timestamp: Double, actions: inout [TrackpadAction]) {
        guard settings.forceClickEnabled,
              case let .leftDrag(clickCount, pressStartTime, _, maxTravelMM) = physicalButtonKind,
              clickCount == 1,
              maxTravelMM <= tuning.tapMaxTravelMM,
              (timestamp - pressStartTime) >= tuning.forceClickHoldSeconds
        else {
            return
        }
        // Release the initial click press and emit Force Click / Quick Look.
        actions.append(.leftMouseUp(clickCount: clickCount))
        actions.append(.forceClick)
        physicalButtonKind = .forceClicked
    }

    // MARK: - Cleanup

    private func cancelAllActiveGestures() -> [TrackpadAction] {
        var actions: [TrackpadAction] = []

        pendingSingleTap = nil
        pendingTwoFingerTap = nil

        if let endMomentum = momentum.cancel() {
            actions.append(endMomentum)
        }

        switch state {
        case .tapDrag, .tapDragLocked, .tapDragLockedTouchDown, .threeFingerDragging:
            actions.append(.leftMouseUp(clickCount: 1))
        case .twoFingerScrolling:
            actions.append(.scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none))
        case .twoFingerPinching:
            actions.append(.pinchZoom(magnificationDelta: 0, phase: .ended))
        case .twoFingerRotating:
            actions.append(.rotate(rotationDegrees: 0, phase: .ended))
        case let .threeFingerDockSwipe(axis, _, _, _, progress, _, _, _):
            actions.append(
                .dockSwipe(
                    axis: axis,
                    progress: progress,
                    velocity: 0,
                    phase: .cancelled,
                    committedDirection: nil
                )
            )
        case .appSwitcherScrub:
            actions.append(.appSwitcherCancel)
        case .idle, .oneFingerTouchDown, .oneFingerMoving, .twoFingerTouchDown, .settlingAfterMultiTouch:
            break
        }
        state = .idle

        if case let .leftDrag(clickCount, _, _, _) = physicalButtonKind {
            actions.append(.leftMouseUp(clickCount: clickCount))
        }
        physicalButtonKind = .none

        return actions
    }

    // MARK: - Pending Tap Timers

    private func flushExpiredPendingTaps(at timestamp: Double, into actions: inout [TrackpadAction]) {
        if let pending = pendingSingleTap, (timestamp - pending.timestamp) >= tuning.tapDragWindow {
            pendingSingleTap = nil
            commitLeftClick(clickCount: pending.clickCount, at: pending.position, timestamp: pending.timestamp, actions: &actions)
        }

        if let pending = pendingTwoFingerTap, (timestamp - pending.timestamp) >= tuning.smartZoomDoubleTapWindow {
            if case .twoFingerTouchDown = state {
                return
            }
            pendingTwoFingerTap = nil
            actions.append(.rightClick)
        }
    }

    private func nextClickCount(at position: Point2D, timestamp: Double) -> Int {
        let withinTime = (timestamp - lastClickTime) <= tuning.doubleClickWindow
        let withinDistance = position.distanceMM(to: lastClickPosition) <= tuning.doubleClickMaxDistanceMM
        if withinTime && withinDistance {
            return min(lastClickCount + 1, 3)
        }
        return 1
    }

    private func commitLeftClick(
        clickCount: Int,
        at position: Point2D,
        timestamp: Double,
        actions: inout [TrackpadAction]
    ) {
        lastClickTime = timestamp
        lastClickPosition = position
        lastClickCount = clickCount
        actions.append(.leftClick(clickCount: clickCount))
    }

    // MARK: - Physical Button

    private func isCornerSecondaryClick(at pos: Point2D) -> Bool {
        switch settings.secondaryClickMode {
        case .twoFinger:
            return false
        case .bottomRightCorner:
            return pos.x >= (1.0 - tuning.cornerClickWidthFraction)
                && pos.y >= (1.0 - tuning.cornerClickHeightFraction)
        case .bottomLeftCorner:
            return pos.x <= tuning.cornerClickWidthFraction
                && pos.y >= (1.0 - tuning.cornerClickHeightFraction)
        }
    }

    private func handlePhysicalButton(_ sample: TouchSample, actions: inout [TrackpadAction]) {
        let pressed = sample.isPadButtonPressed
        defer { wasPadButtonPressed = pressed }

        if pressed && !wasPadButtonPressed {
            pendingSingleTap = nil
            pendingTwoFingerTap = nil

            // Dropping an active Drag Lock via physical click.
            if case .tapDragLocked = state {
                actions.append(.leftMouseUp(clickCount: 1))
                state = .idle
                physicalButtonKind = .none
                return
            }
            if case .tapDragLockedTouchDown = state {
                actions.append(.leftMouseUp(clickCount: 1))
                state = .idle
                physicalButtonKind = .none
                return
            }

            // Modifier + physical click -> Force Click / Quick Look.
            if settings.forceClickEnabled && sample.isThreeFingerModifierHeld && !sample.isFourFingerModifierHeld {
                physicalButtonKind = .forceClicked
                actions.append(.forceClick)
                if sample.touchCount > 0 {
                    state = .settlingAfterMultiTouch(
                        endTime: sample.timestamp,
                        anchorPos: nil,
                        anchorSlot: nil,
                        requireFullLift: true
                    )
                }
                return
            }

            let hasSystemMod = sample.isThreeFingerModifierHeld
                || sample.isFourFingerModifierHeld
                || sample.isAppSwitcherModifierHeld

            // Secondary click: 2-finger physical click OR configured bottom corner 1-finger click.
            if sample.touchCount == 2 && !hasSystemMod {
                physicalButtonKind = .rightClick
                actions.append(.rightClick)
                state = .settlingAfterMultiTouch(
                    endTime: sample.timestamp,
                    anchorPos: nil,
                    anchorSlot: nil,
                    requireFullLift: true
                )
            } else if sample.touchCount == 1,
                      !hasSystemMod,
                      let first = sample.activeTouches.first,
                      isCornerSecondaryClick(at: first.position)
            {
                physicalButtonKind = .rightClick
                actions.append(.rightClick)
                state = .settlingAfterMultiTouch(
                    endTime: sample.timestamp,
                    anchorPos: nil,
                    anchorSlot: nil,
                    requireFullLift: true
                )
            } else {
                // If tap-drag was already holding the left button, avoid double mouseDown.
                if case .tapDrag = state {
                    let pos = sample.activeTouches.first?.position ?? .zero
                    state = .oneFingerMoving(
                        slot: sample.activeTouches.first?.slot ?? 0,
                        lastPos: pos,
                        lastTime: sample.timestamp
                    )
                    physicalButtonKind = .leftDrag(
                        clickCount: 1,
                        pressStartTime: sample.timestamp,
                        startPos: pos,
                        maxTravelMM: tuning.tapMaxTravelMM + 1.0
                    )
                    return
                }

                let pos = sample.activeTouches.first?.position ?? lastClickPosition
                let count = nextClickCount(at: pos, timestamp: sample.timestamp)
                lastClickTime = sample.timestamp
                lastClickPosition = pos
                lastClickCount = count
                physicalButtonKind = .leftDrag(
                    clickCount: count,
                    pressStartTime: sample.timestamp,
                    startPos: pos,
                    maxTravelMM: 0
                )
                actions.append(.leftMouseDown(clickCount: count))
            }
        } else if pressed && wasPadButtonPressed {
            if case let .leftDrag(count, startTime, startPos, maxTravelMM) = physicalButtonKind {
                var updatedTravel = maxTravelMM
                if let pos = sample.activeTouches.first?.position {
                    updatedTravel = max(updatedTravel, startPos.distanceMM(to: pos))
                }
                physicalButtonKind = .leftDrag(
                    clickCount: count,
                    pressStartTime: startTime,
                    startPos: startPos,
                    maxTravelMM: updatedTravel
                )
                evaluateForceClickHold(at: sample.timestamp, actions: &actions)
            }
        } else if !pressed && wasPadButtonPressed {
            if case let .leftDrag(count, _, _, _) = physicalButtonKind {
                actions.append(.leftMouseUp(clickCount: count))
            }
            physicalButtonKind = .none
        }
    }

    // MARK: - Touch State Machine

    private func handleTouches(_ sample: TouchSample, actions: inout [TrackpadAction]) {
        let touches = sample.activeTouches

        switch state {
        case .idle:
            handleIdle(sample, touches: touches, actions: &actions)

        case let .oneFingerTouchDown(slot, startPos, lastPos, startTime, lastTime, maxTravelMM, fromPendingTap):
            handleOneFingerTouchDown(
                sample,
                touches: touches,
                slot: slot,
                startPos: startPos,
                lastPos: lastPos,
                startTime: startTime,
                lastTime: lastTime,
                maxTravelMM: maxTravelMM,
                fromPendingTap: fromPendingTap,
                actions: &actions
            )

        case let .oneFingerMoving(slot, lastPos, lastTime):
            handleOneFingerMoving(
                sample,
                touches: touches,
                slot: slot,
                lastPos: lastPos,
                lastTime: lastTime,
                actions: &actions
            )

        case let .tapDrag(slot, lastPos, lastTime):
            handleTapDrag(
                sample,
                touches: touches,
                slot: slot,
                lastPos: lastPos,
                lastTime: lastTime,
                actions: &actions
            )

        case .tapDragLocked:
            handleTapDragLocked(sample, touches: touches, actions: &actions)

        case let .tapDragLockedTouchDown(slot, startPos, lastPos, startTime, lastTime, maxTravelMM):
            handleTapDragLockedTouchDown(
                sample,
                touches: touches,
                slot: slot,
                startPos: startPos,
                lastPos: lastPos,
                startTime: startTime,
                lastTime: lastTime,
                maxTravelMM: maxTravelMM,
                actions: &actions
            )

        case let .twoFingerTouchDown(
            startP1, startP2, startCentroid, startSepMM, startAngleRad, startTime, lastTime,
            maxCentroidTravelMM, maxSepDeltaMM, hadThreeFingerMod, hadFourFingerMod, hadAppSwitcherMod
        ):
            handleTwoFingerTouchDown(
                sample,
                touches: touches,
                startP1: startP1,
                startP2: startP2,
                startCentroid: startCentroid,
                startSeparationMM: startSepMM,
                startAngleRad: startAngleRad,
                startTime: startTime,
                lastTime: lastTime,
                maxCentroidTravelMM: maxCentroidTravelMM,
                maxSepDeltaMM: maxSepDeltaMM,
                hadThreeFingerMod: hadThreeFingerMod,
                hadFourFingerMod: hadFourFingerMod,
                hadAppSwitcherMod: hadAppSwitcherMod,
                actions: &actions
            )

        case let .twoFingerScrolling(lastCentroid, startTime, lastTime, totalDX, totalDY):
            handleTwoFingerScrolling(
                sample,
                touches: touches,
                lastCentroid: lastCentroid,
                startTime: startTime,
                lastTime: lastTime,
                totalDeltaXMM: totalDX,
                totalDeltaYMM: totalDY,
                actions: &actions
            )

        case let .twoFingerPinching(lastSeparationMM):
            handleTwoFingerPinching(
                sample,
                touches: touches,
                lastSeparationMM: lastSeparationMM,
                actions: &actions
            )

        case let .twoFingerRotating(lastAngleRad):
            handleTwoFingerRotating(
                sample,
                touches: touches,
                lastAngleRad: lastAngleRad,
                actions: &actions
            )

        case let .threeFingerDragging(lastCentroid, lastTime):
            handleThreeFingerDragging(
                sample,
                touches: touches,
                lastCentroid: lastCentroid,
                lastTime: lastTime,
                actions: &actions
            )

        case let .threeFingerDockSwipe(axis, startCentroid, lastCentroid, startSepMM, progress, velocity, lastTime, usesFourFingerMod):
            handleThreeFingerDockSwipe(
                sample,
                touches: touches,
                axis: axis,
                startCentroid: startCentroid,
                lastCentroid: lastCentroid,
                startSeparationMM: startSepMM,
                progress: progress,
                velocity: velocity,
                lastTime: lastTime,
                usesFourFingerMod: usesFourFingerMod,
                actions: &actions
            )

        case let .appSwitcherScrub(lastCentroidXMM, accumulatedMM):
            handleAppSwitcherScrub(
                sample,
                touches: touches,
                lastCentroidXMM: lastCentroidXMM,
                accumulatedMM: accumulatedMM,
                actions: &actions
            )

        case let .settlingAfterMultiTouch(endTime, anchorPos, anchorSlot, requireFullLift):
            handleSettling(
                sample,
                touches: touches,
                endTime: endTime,
                anchorPos: anchorPos,
                anchorSlot: anchorSlot,
                requireFullLift: requireFullLift,
                actions: &actions
            )
        }
    }

    private func handleIdle(_ sample: TouchSample, touches: [TouchPoint], actions: inout [TrackpadAction]) {
        if touches.count == 1 {
            let t = touches[0]

            if pendingTwoFingerTap != nil {
                pendingTwoFingerTap = nil
                actions.append(.rightClick)
            }

            var matchedPendingTap: PendingTap?
            if let pending = pendingSingleTap {
                let dt = sample.timestamp - pending.timestamp
                let dist = t.position.distanceMM(to: pending.position)
                if dt <= tuning.tapDragWindow && dist <= tuning.tapDragMaxDistanceMM {
                    matchedPendingTap = pending
                    pendingSingleTap = nil
                } else {
                    pendingSingleTap = nil
                    commitLeftClick(
                        clickCount: pending.clickCount,
                        at: pending.position,
                        timestamp: pending.timestamp,
                        actions: &actions
                    )
                }
            }

            state = .oneFingerTouchDown(
                slot: t.slot,
                startPos: t.position,
                lastPos: t.position,
                startTime: sample.timestamp,
                lastTime: sample.timestamp,
                maxTravelMM: 0,
                fromPendingTap: matchedPendingTap
            )

            if settings.absoluteMode && matchedPendingTap == nil {
                emitAbsoluteMove(for: t.position, actions: &actions)
            }
        } else if touches.count == 2 {
            pendingSingleTap = nil
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
        }
    }

    private func handleOneFingerTouchDown(
        _ sample: TouchSample,
        touches: [TouchPoint],
        slot: Int,
        startPos: Point2D,
        lastPos: Point2D,
        startTime: Double,
        lastTime: Double,
        maxTravelMM: Double,
        fromPendingTap: PendingTap?,
        actions: inout [TrackpadAction]
    ) {
        if touches.count == 2 {
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
            return
        }

        if touches.isEmpty {
            let duration = sample.timestamp - startTime
            let isTap = settings.tapToClickEnabled
                && physicalButtonKind == .none
                && duration <= tuning.tapMaxDuration
                && maxTravelMM <= tuning.tapMaxTravelMM

            if isTap {
                if let prior = fromPendingTap {
                    commitLeftClick(clickCount: prior.clickCount, at: prior.position, timestamp: prior.timestamp, actions: &actions)
                    commitLeftClick(clickCount: min(prior.clickCount + 1, 3), at: startPos, timestamp: sample.timestamp, actions: &actions)
                } else {
                    let count = nextClickCount(at: startPos, timestamp: sample.timestamp)
                    if settings.tapToDragEnabled && count == 1 {
                        pendingSingleTap = PendingTap(timestamp: sample.timestamp, position: startPos, clickCount: 1)
                    } else {
                        commitLeftClick(clickCount: count, at: startPos, timestamp: sample.timestamp, actions: &actions)
                    }
                }
            } else if let prior = fromPendingTap {
                commitLeftClick(clickCount: prior.clickCount, at: prior.position, timestamp: prior.timestamp, actions: &actions)
            }

            state = .idle
            return
        }

        let t = touches[0]
        if t.slot != slot {
            state = .oneFingerTouchDown(
                slot: t.slot,
                startPos: t.position,
                lastPos: t.position,
                startTime: sample.timestamp,
                lastTime: sample.timestamp,
                maxTravelMM: 0,
                fromPendingTap: nil
            )
            return
        }

        let travel = startPos.distanceMM(to: t.position)
        let newMaxTravel = max(maxTravelMM, travel)
        let elapsed = sample.timestamp - startTime

        if fromPendingTap != nil {
            if newMaxTravel >= tuning.tapDragMoveThresholdMM || elapsed >= tuning.tapHoldToDragDelay {
                state = .tapDrag(slot: slot, lastPos: t.position, lastTime: sample.timestamp)
                actions.append(.leftMouseDown(clickCount: 1))
                emitCursorMove(from: lastPos, to: t.position, dt: sample.timestamp - lastTime, actions: &actions)
                return
            }
        } else {
            let shouldStartMoving = newMaxTravel >= tuning.moveStartThresholdMM
                || (elapsed >= tuning.landingSettleSeconds && lastPos.distanceMM(to: t.position) >= curve.jitterDeadzoneMM)
                || physicalButtonKind != .none

            if shouldStartMoving {
                state = .oneFingerMoving(slot: slot, lastPos: t.position, lastTime: sample.timestamp)
                emitCursorMove(from: lastPos, to: t.position, dt: sample.timestamp - lastTime, actions: &actions)
                return
            }
        }

        state = .oneFingerTouchDown(
            slot: slot,
            startPos: startPos,
            lastPos: t.position,
            startTime: startTime,
            lastTime: sample.timestamp,
            maxTravelMM: newMaxTravel,
            fromPendingTap: fromPendingTap
        )
    }

    private func handleOneFingerMoving(
        _ sample: TouchSample,
        touches: [TouchPoint],
        slot: Int,
        lastPos: Point2D,
        lastTime: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.isEmpty {
            state = .idle
            return
        }

        if touches.count == 2 {
            if case .leftDrag = physicalButtonKind, let tracked = sample.touch(forSlot: slot) {
                emitCursorMove(from: lastPos, to: tracked.position, dt: sample.timestamp - lastTime, actions: &actions)
                state = .oneFingerMoving(slot: slot, lastPos: tracked.position, lastTime: sample.timestamp)
                return
            }
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
            return
        }

        let t = touches[0]
        if t.slot != slot {
            state = .oneFingerMoving(slot: t.slot, lastPos: t.position, lastTime: sample.timestamp)
            return
        }

        emitCursorMove(from: lastPos, to: t.position, dt: sample.timestamp - lastTime, actions: &actions)
        state = .oneFingerMoving(slot: slot, lastPos: t.position, lastTime: sample.timestamp)
    }

    private func handleTapDrag(
        _ sample: TouchSample,
        touches: [TouchPoint],
        slot: Int,
        lastPos: Point2D,
        lastTime: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.isEmpty {
            if settings.tapToDragLockEnabled {
                state = .tapDragLocked
            } else {
                actions.append(.leftMouseUp(clickCount: 1))
                state = .idle
            }
            return
        }

        if touches.count == 2 {
            actions.append(.leftMouseUp(clickCount: 1))
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
            return
        }

        let t = touches[0]
        if t.slot != slot {
            state = .tapDrag(slot: t.slot, lastPos: t.position, lastTime: sample.timestamp)
            return
        }

        emitCursorMove(from: lastPos, to: t.position, dt: sample.timestamp - lastTime, actions: &actions)
        state = .tapDrag(slot: slot, lastPos: t.position, lastTime: sample.timestamp)
    }

    private func handleTapDragLocked(
        _ sample: TouchSample,
        touches: [TouchPoint],
        actions: inout [TrackpadAction]
    ) {
        if touches.count == 1 {
            let t = touches[0]
            state = .tapDragLockedTouchDown(
                slot: t.slot,
                startPos: t.position,
                lastPos: t.position,
                startTime: sample.timestamp,
                lastTime: sample.timestamp,
                maxTravelMM: 0
            )
        } else if touches.count == 2 {
            actions.append(.leftMouseUp(clickCount: 1))
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
        }
    }

    private func handleTapDragLockedTouchDown(
        _ sample: TouchSample,
        touches: [TouchPoint],
        slot: Int,
        startPos: Point2D,
        lastPos: Point2D,
        startTime: Double,
        lastTime: Double,
        maxTravelMM: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.isEmpty {
            // Tap to drop the locked drag.
            actions.append(.leftMouseUp(clickCount: 1))
            state = .idle
            return
        }

        if touches.count == 2 {
            actions.append(.leftMouseUp(clickCount: 1))
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
            return
        }

        let t = touches[0]
        let travel = startPos.distanceMM(to: t.position)
        let newMaxTravel = max(maxTravelMM, travel)
        if newMaxTravel >= tuning.tapDragMoveThresholdMM {
            state = .tapDrag(slot: t.slot, lastPos: t.position, lastTime: sample.timestamp)
            emitCursorMove(from: lastPos, to: t.position, dt: sample.timestamp - lastTime, actions: &actions)
            return
        }

        state = .tapDragLockedTouchDown(
            slot: t.slot,
            startPos: startPos,
            lastPos: t.position,
            startTime: startTime,
            lastTime: sample.timestamp,
            maxTravelMM: newMaxTravel
        )
    }

    private func enterTwoFingerTouchDown(_ sample: TouchSample, p1: Point2D, p2: Point2D) {
        let centroid = p1.midpoint(to: p2)
        let sepMM = p1.distanceMM(to: p2)
        let angleRad = fingerAngleRad(p1: p1, p2: p2)
        state = .twoFingerTouchDown(
            startP1: p1,
            startP2: p2,
            startCentroid: centroid,
            startSeparationMM: sepMM,
            startAngleRad: angleRad,
            startTime: sample.timestamp,
            lastTime: sample.timestamp,
            maxCentroidTravelMM: 0,
            maxSepDeltaMM: 0,
            hadThreeFingerMod: sample.isThreeFingerModifierHeld,
            hadFourFingerMod: sample.isFourFingerModifierHeld,
            hadAppSwitcherMod: sample.isAppSwitcherModifierHeld
        )
    }

    private func handleTwoFingerTouchDown(
        _ sample: TouchSample,
        touches: [TouchPoint],
        startP1: Point2D,
        startP2: Point2D,
        startCentroid: Point2D,
        startSeparationMM: Double,
        startAngleRad: Double,
        startTime: Double,
        lastTime: Double,
        maxCentroidTravelMM: Double,
        maxSepDeltaMM: Double,
        hadThreeFingerMod: Bool,
        hadFourFingerMod: Bool,
        hadAppSwitcherMod: Bool,
        actions: inout [TrackpadAction]
    ) {
        if touches.count < 2 {
            let duration = sample.timestamp - startTime
            let withinTapBounds = physicalButtonKind == .none
                && duration <= tuning.twoFingerTapMaxDuration
                && maxCentroidTravelMM <= tuning.twoFingerTapMaxTravelMM
                && maxSepDeltaMM <= tuning.twoFingerTapMaxSepDeltaMM

            let usedThreeFingerMod = hadThreeFingerMod || sample.isThreeFingerModifierHeld
            let usedFourFingerMod = hadFourFingerMod || sample.isFourFingerModifierHeld
            let usedAppSwitcherMod = hadAppSwitcherMod || sample.isAppSwitcherModifierHeld

            // Emulated 3-finger tap -> Look Up & Data Detectors.
            if withinTapBounds && usedThreeFingerMod && !usedFourFingerMod && settings.lookUpEnabled {
                pendingTwoFingerTap = nil
                actions.append(.lookUp)
                transitionAfterMultiTouch(sample, touches: touches)
                return
            }

            let isTwoFingerTap = withinTapBounds
                && !usedThreeFingerMod
                && !usedFourFingerMod
                && !usedAppSwitcherMod
                && settings.tapToClickEnabled

            if isTwoFingerTap {
                if settings.smartZoomEnabled {
                    if let pending = pendingTwoFingerTap,
                       (sample.timestamp - pending.timestamp) <= tuning.smartZoomDoubleTapWindow
                    {
                        pendingTwoFingerTap = nil
                        actions.append(.smartZoom)
                    } else {
                        pendingTwoFingerTap = PendingTap(
                            timestamp: sample.timestamp,
                            position: startCentroid,
                            clickCount: 1
                        )
                    }
                } else {
                    actions.append(.rightClick)
                }
            } else if pendingTwoFingerTap != nil {
                pendingTwoFingerTap = nil
            }

            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let p1 = touches[0].position
        let p2 = touches[1].position
        let centroid = p1.midpoint(to: p2)
        let sepMM = p1.distanceMM(to: p2)
        let angleRad = fingerAngleRad(p1: p1, p2: p2)

        let centroidDeltaMM = startCentroid.delta(to: centroid).toMillimeters(
            padWidthMM: curve.padWidthMM,
            padHeightMM: curve.padHeightMM
        )
        let centroidTravelMM = centroidDeltaMM.magnitude
        let sepDeltaMM = sepMM - startSeparationMM
        let angleDeltaRad = shortestAngleDelta(from: startAngleRad, to: angleRad)
        let angleDeltaDeg = angleDeltaRad * 180.0 / .pi
        let newMaxCentroid = max(maxCentroidTravelMM, centroidTravelMM)
        let newMaxSep = max(maxSepDeltaMM, abs(sepDeltaMM))

        let fourFingerMod = sample.isFourFingerModifierHeld
        let threeFingerMod = sample.isThreeFingerModifierHeld && !fourFingerMod
        let appSwitcherMod = sample.isAppSwitcherModifierHeld && !fourFingerMod && !threeFingerMod

        let v1MM = startP1.delta(to: p1).toMillimeters(padWidthMM: curve.padWidthMM, padHeightMM: curve.padHeightMM)
        let v2MM = startP2.delta(to: p2).toMillimeters(padWidthMM: curve.padWidthMM, padHeightMM: curve.padHeightMM)
        let opposingMotion = v1MM.dot(v2MM) <= 1.5

        // 1. Emulated 4-finger gestures (always Mission Control / App Expose / Spaces / Show Desktop / Launchpad).
        if fourFingerMod {
            if tryBeginDockGesture(
                sample: sample,
                startCentroid: startCentroid,
                centroid: centroid,
                centroidDeltaMM: centroidDeltaMM,
                centroidTravelMM: centroidTravelMM,
                startSeparationMM: startSeparationMM,
                sepDeltaMM: sepDeltaMM,
                opposingMotion: opposingMotion,
                startTime: startTime,
                usesFourFingerMod: true,
                allowHorizontalOverride: false,
                actions: &actions
            ) {
                return
            }
        }
        // 2. Dedicated App Switcher modifier + 2-finger horizontal drag.
        else if appSwitcherMod {
            if abs(centroidDeltaMM.dx) >= tuning.threeFingerActivationMM
                && abs(centroidDeltaMM.dx) >= abs(centroidDeltaMM.dy)
            {
                pendingTwoFingerTap = nil
                let centroidXMM = centroid.x * curve.padWidthMM
                actions.append(.appSwitcherBegin)
                let initialDir: HorizontalDirection = centroidDeltaMM.dx >= 0 ? .right : .left
                actions.append(.appSwitcherStep(direction: initialDir))
                state = .appSwitcherScrub(lastCentroidXMM: centroidXMM, accumulatedMM: 0)
                return
            }
        }
        // 3. Emulated 3-finger modifier (default L1) + 2 fingers.
        else if threeFingerMod {
            // Accessibility Three-Finger Drag option.
            if settings.threeFingerDragEnabled {
                if centroidTravelMM >= tuning.threeFingerActivationMM {
                    pendingTwoFingerTap = nil
                    actions.append(.leftMouseDown(clickCount: 1))
                    emitCursorMove(
                        from: startCentroid,
                        to: centroid,
                        dt: max(sample.timestamp - startTime, 0.004),
                        actions: &actions
                    )
                    state = .threeFingerDragging(lastCentroid: centroid, lastTime: sample.timestamp)
                    return
                }
            } else if tryBeginDockGesture(
                sample: sample,
                startCentroid: startCentroid,
                centroid: centroid,
                centroidDeltaMM: centroidDeltaMM,
                centroidTravelMM: centroidTravelMM,
                startSeparationMM: startSeparationMM,
                sepDeltaMM: sepDeltaMM,
                opposingMotion: opposingMotion,
                startTime: startTime,
                usesFourFingerMod: false,
                allowHorizontalOverride: true,
                actions: &actions
            ) {
                return
            }
        }
        // 4. Regular 2-finger gestures: Notification Center edge swipe, Rotate, Pinch, Scroll.
        else {
            // 4a. Notification Center: 2-finger swipe left starting from the right edge of the pad.
            if settings.notificationCenterEnabled,
               max(startP1.x, startP2.x) >= tuning.notificationCenterEdgeX,
               centroidDeltaMM.dx <= -tuning.notificationCenterActivationMM,
               abs(centroidDeltaMM.dx) >= abs(centroidDeltaMM.dy) * 1.5
            {
                pendingTwoFingerTap = nil
                actions.append(.notificationCenter)
                state = .settlingAfterMultiTouch(
                    endTime: sample.timestamp,
                    anchorPos: nil,
                    anchorSlot: nil,
                    requireFullLift: true
                )
                return
            }

            // 4b. Two-finger Rotate (check before pinch/scroll when fingers orbit with minimal separation change).
            let avgRadiusMM = max(startSeparationMM * 0.5, 4.0)
            let rotationArcMM = abs(angleDeltaRad) * avgRadiusMM
            if settings.rotateEnabled
                && abs(angleDeltaDeg) >= tuning.rotateActivationDegrees
                && rotationArcMM > centroidTravelMM * 0.85
                && abs(sepDeltaMM) < max(rotationArcMM * 0.85, tuning.pinchActivationMM)
            {
                pendingTwoFingerTap = nil
                actions.append(.rotate(rotationDegrees: 0, phase: .began))
                let rotDeg = computeRotationDelta(deltaRad: angleDeltaRad)
                if rotDeg != 0 {
                    actions.append(.rotate(rotationDegrees: rotDeg, phase: .changed))
                }
                state = .twoFingerRotating(lastAngleRad: angleRad)
                return
            }

            // 4c. Two-finger Pinch-to-Zoom.
            if settings.pinchToZoomEnabled
                && abs(sepDeltaMM) >= tuning.pinchActivationMM
                && abs(sepDeltaMM) > centroidTravelMM * 0.70
                && opposingMotion
            {
                pendingTwoFingerTap = nil
                actions.append(.pinchZoom(magnificationDelta: 0, phase: .began))
                let magDelta = computePinchDelta(from: startSeparationMM, to: sepMM)
                if magDelta != 0 {
                    actions.append(.pinchZoom(magnificationDelta: magDelta, phase: .changed))
                }
                state = .twoFingerPinching(lastSeparationMM: sepMM)
                return
            }

            // 4d. Two-finger Smooth Scroll (with velocity-based acceleration).
            if centroidTravelMM >= tuning.scrollActivationMM {
                pendingTwoFingerTap = nil
                let dt = max(sample.timestamp - startTime, 0.008)
                let scrollVec = computeScrollDelta(mmDelta: centroidDeltaMM, dt: dt)
                momentum.resetTracking()
                momentum.markScrollStart(at: startTime)
                momentum.recordScrollDelta(scrollVec, timestamp: sample.timestamp)
                actions.append(
                    .scroll(
                        deltaX: scrollVec.dx,
                        deltaY: scrollVec.dy,
                        phase: .began,
                        momentumPhase: .none
                    )
                )
                state = .twoFingerScrolling(
                    lastCentroid: centroid,
                    startTime: startTime,
                    lastTime: sample.timestamp,
                    totalDeltaXMM: centroidDeltaMM.dx,
                    totalDeltaYMM: centroidDeltaMM.dy
                )
                return
            }
        }

        state = .twoFingerTouchDown(
            startP1: startP1,
            startP2: startP2,
            startCentroid: startCentroid,
            startSeparationMM: startSeparationMM,
            startAngleRad: startAngleRad,
            startTime: startTime,
            lastTime: sample.timestamp,
            maxCentroidTravelMM: newMaxCentroid,
            maxSepDeltaMM: newMaxSep,
            hadThreeFingerMod: hadThreeFingerMod || sample.isThreeFingerModifierHeld,
            hadFourFingerMod: hadFourFingerMod || sample.isFourFingerModifierHeld,
            hadAppSwitcherMod: hadAppSwitcherMod || sample.isAppSwitcherModifierHeld
        )
    }

    private func tryBeginDockGesture(
        sample: TouchSample,
        startCentroid: Point2D,
        centroid: Point2D,
        centroidDeltaMM: Vector2D,
        centroidTravelMM: Double,
        startSeparationMM: Double,
        sepDeltaMM: Double,
        opposingMotion: Bool,
        startTime: Double,
        usesFourFingerMod: Bool,
        allowHorizontalOverride: Bool,
        actions: inout [TrackpadAction]
    ) -> Bool {
        // Pinch / spread: Show Desktop (spread, +) or Launchpad / Apps (pinch in, -).
        if abs(sepDeltaMM) >= tuning.pinchActivationMM
            && abs(sepDeltaMM) > centroidTravelMM * 0.70
            && opposingMotion
        {
            pendingTwoFingerTap = nil
            let progress = clamp(sepDeltaMM / tuning.dockPinchFullSwipeMM, min: -1.5, max: 1.5)
            let dt = max(sample.timestamp - startTime, 0.004)
            let vel = progress / dt
            actions.append(.dockSwipe(axis: .pinch, progress: 0, velocity: 0, phase: .began, committedDirection: nil))
            actions.append(.dockSwipe(axis: .pinch, progress: progress, velocity: vel, phase: .changed, committedDirection: nil))
            state = .threeFingerDockSwipe(
                axis: .pinch,
                startCentroid: startCentroid,
                lastCentroid: centroid,
                startSeparationMM: startSeparationMM,
                progress: progress,
                velocity: vel,
                lastTime: sample.timestamp,
                usesFourFingerMod: usesFourFingerMod
            )
            return true
        }

        guard centroidTravelMM >= tuning.threeFingerActivationMM else {
            return false
        }
        pendingTwoFingerTap = nil

        if abs(centroidDeltaMM.dy) >= abs(centroidDeltaMM.dx) {
            // Vertical: Mission Control (up) / App Expose (down).
            let progress = clamp(-centroidDeltaMM.dy / tuning.dockVerticalFullSwipeMM, min: -1.5, max: 1.5)
            let dt = max(sample.timestamp - startTime, 0.004)
            let vel = progress / dt
            actions.append(.dockSwipe(axis: .vertical, progress: 0, velocity: 0, phase: .began, committedDirection: nil))
            actions.append(.dockSwipe(axis: .vertical, progress: progress, velocity: vel, phase: .changed, committedDirection: nil))
            state = .threeFingerDockSwipe(
                axis: .vertical,
                startCentroid: startCentroid,
                lastCentroid: centroid,
                startSeparationMM: startSeparationMM,
                progress: progress,
                velocity: vel,
                lastTime: sample.timestamp,
                usesFourFingerMod: usesFourFingerMod
            )
            return true
        }

        if allowHorizontalOverride {
            switch settings.threeFingerHorizontalMode {
            case .appSwitcher:
                let centroidXMM = centroid.x * curve.padWidthMM
                actions.append(.appSwitcherBegin)
                let initialDir: HorizontalDirection = centroidDeltaMM.dx >= 0 ? .right : .left
                actions.append(.appSwitcherStep(direction: initialDir))
                state = .appSwitcherScrub(lastCentroidXMM: centroidXMM, accumulatedMM: 0)
                return true

            case .swipeBetweenPages:
                let natural = settings.effectiveNaturalScrolling(systemNaturalScrolling: systemNaturalScrolling)
                let navDir: NavigationDirection = natural
                    ? (centroidDeltaMM.dx > 0 ? .back : .forward)
                    : (centroidDeltaMM.dx < 0 ? .back : .forward)
                actions.append(.navigationSwipe(direction: navDir))
                state = .settlingAfterMultiTouch(
                    endTime: sample.timestamp,
                    anchorPos: nil,
                    anchorSlot: nil,
                    requireFullLift: true
                )
                return true

            case .switchSpaces:
                break
            }
        }

        // Horizontal: Space / full-screen app switching.
        let progress = clamp(centroidDeltaMM.dx / tuning.dockHorizontalFullSwipeMM, min: -1.5, max: 1.5)
        let dt = max(sample.timestamp - startTime, 0.004)
        let vel = progress / dt
        actions.append(.dockSwipe(axis: .horizontal, progress: 0, velocity: 0, phase: .began, committedDirection: nil))
        actions.append(.dockSwipe(axis: .horizontal, progress: progress, velocity: vel, phase: .changed, committedDirection: nil))
        state = .threeFingerDockSwipe(
            axis: .horizontal,
            startCentroid: startCentroid,
            lastCentroid: centroid,
            startSeparationMM: startSeparationMM,
            progress: progress,
            velocity: vel,
            lastTime: sample.timestamp,
            usesFourFingerMod: usesFourFingerMod
        )
        return true
    }

    private func handleTwoFingerScrolling(
        _ sample: TouchSample,
        touches: [TouchPoint],
        lastCentroid: Point2D,
        startTime: Double,
        lastTime: Double,
        totalDeltaXMM: Double,
        totalDeltaYMM: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.count < 2 {
            let duration = sample.timestamp - startTime
            actions.append(.scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none))

            if settings.twoFingerSwipeMode == .navigationSwipeEvent,
               let navDir = detectNavigationSwipe(
                   totalDeltaXMM: totalDeltaXMM,
                   totalDeltaYMM: totalDeltaYMM,
                   duration: duration
               )
            {
                momentum.resetTracking()
                actions.append(.navigationSwipe(direction: navDir))
            } else {
                momentum.beginCoastingIfEligible(
                    at: sample.timestamp,
                    enabled: settings.momentumEnabled,
                    strength: settings.momentumStrength
                )
            }

            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let centroid = touches[0].position.midpoint(to: touches[1].position)
        let mmDelta = lastCentroid.delta(to: centroid).toMillimeters(
            padWidthMM: curve.padWidthMM,
            padHeightMM: curve.padHeightMM
        )
        let dt = sample.timestamp - lastTime

        if mmDelta.magnitude >= curve.jitterDeadzoneMM {
            let scrollVec = computeScrollDelta(mmDelta: mmDelta, dt: dt)
            momentum.recordScrollDelta(scrollVec, timestamp: sample.timestamp)
            actions.append(
                .scroll(
                    deltaX: scrollVec.dx,
                    deltaY: scrollVec.dy,
                    phase: .changed,
                    momentumPhase: .none
                )
            )
        }

        state = .twoFingerScrolling(
            lastCentroid: centroid,
            startTime: startTime,
            lastTime: sample.timestamp,
            totalDeltaXMM: totalDeltaXMM + mmDelta.dx,
            totalDeltaYMM: totalDeltaYMM + mmDelta.dy
        )
    }

    private func handleTwoFingerPinching(
        _ sample: TouchSample,
        touches: [TouchPoint],
        lastSeparationMM: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.count < 2 {
            actions.append(.pinchZoom(magnificationDelta: 0, phase: .ended))
            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let sepMM = touches[0].position.distanceMM(to: touches[1].position)
        if abs(sepMM - lastSeparationMM) >= curve.jitterDeadzoneMM {
            let magDelta = computePinchDelta(from: lastSeparationMM, to: sepMM)
            if magDelta != 0 {
                actions.append(.pinchZoom(magnificationDelta: magDelta, phase: .changed))
            }
            state = .twoFingerPinching(lastSeparationMM: sepMM)
        }
    }

    private func handleTwoFingerRotating(
        _ sample: TouchSample,
        touches: [TouchPoint],
        lastAngleRad: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.count < 2 {
            actions.append(.rotate(rotationDegrees: 0, phase: .ended))
            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let angleRad = fingerAngleRad(p1: touches[0].position, p2: touches[1].position)
        let deltaRad = shortestAngleDelta(from: lastAngleRad, to: angleRad)
        if abs(deltaRad) >= 0.002 {
            let rotDeg = computeRotationDelta(deltaRad: deltaRad)
            if rotDeg != 0 {
                actions.append(.rotate(rotationDegrees: rotDeg, phase: .changed))
            }
            state = .twoFingerRotating(lastAngleRad: angleRad)
        }
    }

    private func handleThreeFingerDragging(
        _ sample: TouchSample,
        touches: [TouchPoint],
        lastCentroid: Point2D,
        lastTime: Double,
        actions: inout [TrackpadAction]
    ) {
        if touches.count < 2 || !sample.isThreeFingerModifierHeld {
            actions.append(.leftMouseUp(clickCount: 1))
            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let centroid = touches[0].position.midpoint(to: touches[1].position)
        emitCursorMove(from: lastCentroid, to: centroid, dt: sample.timestamp - lastTime, actions: &actions)
        state = .threeFingerDragging(lastCentroid: centroid, lastTime: sample.timestamp)
    }

    private func handleThreeFingerDockSwipe(
        _ sample: TouchSample,
        touches: [TouchPoint],
        axis: DockSwipeAxis,
        startCentroid: Point2D,
        lastCentroid: Point2D,
        startSeparationMM: Double,
        progress: Double,
        velocity: Double,
        lastTime: Double,
        usesFourFingerMod: Bool,
        actions: inout [TrackpadAction]
    ) {
        let modifierHeld = usesFourFingerMod ? sample.isFourFingerModifierHeld : sample.isThreeFingerModifierHeld
        if touches.count < 2 || !modifierHeld {
            let committed = resolveDockCommitDirection(axis: axis, progress: progress, velocity: velocity)
            actions.append(
                .dockSwipe(
                    axis: axis,
                    progress: progress,
                    velocity: committed != nil ? velocity : 0,
                    phase: .ended,
                    committedDirection: committed
                )
            )
            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let centroid = touches[0].position.midpoint(to: touches[1].position)
        let mmFromStart = startCentroid.delta(to: centroid).toMillimeters(
            padWidthMM: curve.padWidthMM,
            padHeightMM: curve.padHeightMM
        )

        let newProgress: Double
        switch axis {
        case .vertical:
            newProgress = clamp(-mmFromStart.dy / tuning.dockVerticalFullSwipeMM, min: -1.5, max: 1.5)
        case .horizontal:
            newProgress = clamp(mmFromStart.dx / tuning.dockHorizontalFullSwipeMM, min: -1.5, max: 1.5)
        case .pinch:
            let sepDeltaMM = touches[0].position.distanceMM(to: touches[1].position) - startSeparationMM
            newProgress = clamp(sepDeltaMM / tuning.dockPinchFullSwipeMM, min: -1.5, max: 1.5)
        }

        let rawDt = max(sample.timestamp - lastTime, 0.004)
        let instVel = (newProgress - progress) / rawDt
        let alpha = clamp(rawDt / (0.025 + rawDt), min: 0.25, max: 0.90)
        let smoothedVel = velocity * (1.0 - alpha) + instVel * alpha

        if abs(newProgress - progress) >= 0.001 {
            actions.append(
                .dockSwipe(
                    axis: axis,
                    progress: newProgress,
                    velocity: smoothedVel,
                    phase: .changed,
                    committedDirection: nil
                )
            )
        }

        state = .threeFingerDockSwipe(
            axis: axis,
            startCentroid: startCentroid,
            lastCentroid: centroid,
            startSeparationMM: startSeparationMM,
            progress: newProgress,
            velocity: smoothedVel,
            lastTime: sample.timestamp,
            usesFourFingerMod: usesFourFingerMod
        )
    }

    private func handleAppSwitcherScrub(
        _ sample: TouchSample,
        touches: [TouchPoint],
        lastCentroidXMM: Double,
        accumulatedMM: Double,
        actions: inout [TrackpadAction]
    ) {
        let modifierStillHeld = sample.isAppSwitcherModifierHeld
            || (sample.isThreeFingerModifierHeld && settings.threeFingerHorizontalMode == .appSwitcher)

        if touches.count < 2 || !modifierStillHeld {
            actions.append(.appSwitcherCommit)
            transitionAfterMultiTouch(sample, touches: touches)
            return
        }

        let centroid = touches[0].position.midpoint(to: touches[1].position)
        let currentXMM = centroid.x * curve.padWidthMM
        var accum = accumulatedMM + (currentXMM - lastCentroidXMM)
        let step = max(tuning.appSwitcherStepDistanceMM, 1.0)

        while accum >= step {
            actions.append(.appSwitcherStep(direction: .right))
            accum -= step
        }
        while accum <= -step {
            actions.append(.appSwitcherStep(direction: .left))
            accum += step
        }

        state = .appSwitcherScrub(lastCentroidXMM: currentXMM, accumulatedMM: accum)
    }

    private func handleSettling(
        _ sample: TouchSample,
        touches: [TouchPoint],
        endTime: Double,
        anchorPos: Point2D?,
        anchorSlot: Int?,
        requireFullLift: Bool,
        actions: inout [TrackpadAction]
    ) {
        if touches.isEmpty {
            state = .idle
            return
        }

        if requireFullLift {
            return
        }

        if touches.count == 2 {
            if momentum.isCoasting, let endMomentum = momentum.cancel() {
                actions.append(endMomentum)
            }
            enterTwoFingerTouchDown(sample, p1: touches[0].position, p2: touches[1].position)
            return
        }

        let t = touches[0]
        if anchorSlot != t.slot || anchorPos == nil {
            state = .settlingAfterMultiTouch(
                endTime: endTime,
                anchorPos: t.position,
                anchorSlot: t.slot,
                requireFullLift: false
            )
            return
        }

        let elapsed = sample.timestamp - endTime
        let moved = anchorPos!.distanceMM(to: t.position)
        if elapsed >= tuning.multiTouchSettleCooldown && moved >= tuning.settleResumeMoveMM {
            if momentum.isCoasting, let endMomentum = momentum.cancel() {
                actions.append(endMomentum)
            }
            state = .oneFingerMoving(slot: t.slot, lastPos: t.position, lastTime: sample.timestamp)
        }
    }

    private func transitionAfterMultiTouch(_ sample: TouchSample, touches: [TouchPoint]) {
        if touches.isEmpty {
            state = .idle
        } else {
            let t = touches[0]
            state = .settlingAfterMultiTouch(
                endTime: sample.timestamp,
                anchorPos: t.position,
                anchorSlot: t.slot,
                requireFullLift: false
            )
        }
    }

    // MARK: - Math Helpers

    private func emitCursorMove(from: Point2D, to: Point2D, dt: Double, actions: inout [TrackpadAction]) {
        if settings.absoluteMode {
            emitAbsoluteMove(for: to, actions: &actions)
            return
        }

        let normDelta = from.delta(to: to)
        let delta = curve.cursorDelta(
            normalizedDelta: normDelta,
            dt: dt,
            sensitivity: settings.sensitivity,
            acceleration: settings.acceleration
        )
        if delta.dx != 0 || delta.dy != 0 {
            actions.append(.moveCursorRelative(dx: delta.dx, dy: delta.dy))
        }
    }

    private func emitAbsoluteMove(for padPosition: Point2D, actions: inout [TrackpadAction]) {
        let mapped = curve.absoluteScreenPosition(padPosition: padPosition, margin: settings.absoluteModeMargin)
        actions.append(.moveCursorAbsolute(normalizedX: mapped.x, normalizedY: mapped.y))
    }

    private func computeScrollDelta(mmDelta: Vector2D, dt: Double) -> Vector2D {
        let natural = settings.effectiveNaturalScrolling(systemNaturalScrolling: systemNaturalScrolling)
        let sign = natural ? 1.0 : -1.0
        let clampedDt = clamp(dt, min: 0.004, max: 0.05)
        let speedMMPerSec = mmDelta.magnitude / clampedDt
        let accelGain = curve.scrollGain(forSpeedMMPerSec: speedMMPerSec)
        let scale = tuning.scrollPointsPerMM * clamp(settings.scrollSpeed, min: 0.1, max: 4.0) * accelGain * sign
        return Vector2D(dx: mmDelta.dx * scale, dy: mmDelta.dy * scale)
    }

    private func computePinchDelta(from prevSepMM: Double, to newSepMM: Double) -> Double {
        let safePrev = max(prevSepMM, 2.0)
        let safeNew = max(newSepMM, 2.0)
        let rawDelta = log(safeNew / safePrev) * 1.15
        return rawDelta * clamp(settings.pinchSensitivity, min: 0.2, max: 3.0)
    }

    private func fingerAngleRad(p1: Point2D, p2: Point2D) -> Double {
        let dxMM = (p2.x - p1.x) * curve.padWidthMM
        let dyMM = (p2.y - p1.y) * curve.padHeightMM
        return atan2(dyMM, dxMM)
    }

    private func shortestAngleDelta(from a: Double, to b: Double) -> Double {
        var delta = b - a
        while delta > .pi { delta -= 2.0 * .pi }
        while delta < -.pi { delta += 2.0 * .pi }
        return delta
    }

    private func computeRotationDelta(deltaRad: Double) -> Double {
        // In top-left y-down coordinates, clockwise rotation increases atan2(dy, dx).
        // AppKit / kIOHIDEventTypeRotation uses positive = counter-clockwise, negative = clockwise.
        let degrees = -deltaRad * (180.0 / .pi)
        return degrees * clamp(settings.rotateSensitivity, min: 0.3, max: 2.5)
    }

    private func detectNavigationSwipe(
        totalDeltaXMM: Double,
        totalDeltaYMM: Double,
        duration: Double
    ) -> NavigationDirection? {
        let absX = abs(totalDeltaXMM)
        let absY = abs(totalDeltaYMM)
        guard absX >= tuning.navSwipeMinDistanceMM,
              absX >= absY * tuning.navSwipeHorizontalDominance,
              duration <= tuning.navSwipeMaxDuration
        else {
            return nil
        }

        let speed = absX / max(duration, 0.02)
        guard speed >= tuning.navSwipeMinSpeedMMPerSec else {
            return nil
        }

        let natural = settings.effectiveNaturalScrolling(systemNaturalScrolling: systemNaturalScrolling)
        if natural {
            return totalDeltaXMM > 0 ? .back : .forward
        } else {
            return totalDeltaXMM < 0 ? .back : .forward
        }
    }

    private func resolveDockCommitDirection(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double
    ) -> SwipeDirection? {
        let crossedProgress = abs(progress) >= tuning.dockCommitProgressThreshold
        let sameSignFlick = (progress == 0 || (progress > 0 && velocity > 0) || (progress < 0 && velocity < 0))
            && abs(velocity) >= tuning.dockCommitVelocityThreshold
            && abs(progress) >= 0.08
        let reversing = (progress > 0 && velocity < -0.5)
            || (progress < 0 && velocity > 0.5)

        guard (crossedProgress || sameSignFlick) && !reversing else {
            return nil
        }

        let signValue = abs(progress) >= 0.05 ? progress : velocity
        switch axis {
        case .vertical:
            return signValue >= 0 ? .up : .down
        case .horizontal:
            return signValue >= 0 ? .right : .left
        case .pinch:
            return signValue >= 0 ? .spread : .pinchIn
        }
    }
}
