#if os(macOS)
import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import os
import TrackpadCore

/// Translates `TrackpadCore.TrackpadAction` commands into native macOS `CGEvent`s,
/// supporting both fluid gesture synthesis (with automatic fallback when unavailable)
/// and public keyboard-shortcut / Accessibility actions.
@MainActor
public final class EventInjector {
    // Virtual keycodes (macOS HIToolbox Carbon / Events.h values, no Carbon import required).
    private enum KeyCode {
        static let d: CGKeyCode = 0x02
        static let r: CGKeyCode = 0x0F
        static let l: CGKeyCode = 0x25
        static let n: CGKeyCode = 0x2D
        static let tab: CGKeyCode = 0x30
        static let escape: CGKeyCode = 0x35
        static let command: CGKeyCode = 0x37
        static let leftBracket: CGKeyCode = 0x21   // '['
        static let rightBracket: CGKeyCode = 0x1E  // ']'
        static let equal: CGKeyCode = 0x18         // '=' / '+'
        static let minus: CGKeyCode = 0x1B         // '-'
        static let zero: CGKeyCode = 0x1D          // '0'
        static let f11: CGKeyCode = 0x67           // Show Desktop default shortcut
        static let f4: CGKeyCode = 0x76            // Launchpad default shortcut
        static let leftArrow: CGKeyCode = 0x7B
        static let rightArrow: CGKeyCode = 0x7C
        static let downArrow: CGKeyCode = 0x7D
        static let upArrow: CGKeyCode = 0x7E
    }

    private typealias CoreDockSendNotificationFn = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void

    private static let scrollInvertedField = CGEventField(rawValue: 137)!

    private let source: CGEventSource?
    private let keyboardSource: CGEventSource?
    private let coreDockSendNotification: CoreDockSendNotificationFn?
    private let fluid: FluidGestureInjector

    private var isLeftButtonDown: Bool = false
    private var isCommandHeldForSwitcher: Bool = false
    private var didLogExperimentalCommitFallback: Bool = false
    private var nextMouseEventNumber: Int64 = 1
    private var activeLeftEventNumber: Int64 = 0

    private var cursorFracX: Double = 0
    private var cursorFracY: Double = 0
    private var scrollFracX: Double = 0
    private var scrollFracY: Double = 0
    private var shortcutPinchAccum: Double = 0
    private var shortcutRotateAccum: Double = 0

    public var activeDockSwipeBackendDescription: String {
        fluid.dockSwipePath.rawValue
    }

    public init() {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        self.source = eventSource
        self.keyboardSource = CGEventSource(stateID: .combinedSessionState) ?? eventSource
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") {
            self.coreDockSendNotification = unsafeBitCast(sym, to: CoreDockSendNotificationFn.self)
        } else {
            self.coreDockSendNotification = nil
        }
        self.fluid = FluidGestureInjector(source: eventSource)
    }

    public func perform(
        _ action: TrackpadAction,
        settings: TrackpadSettings,
        systemNaturalScrolling: Bool
    ) {
        let natural = settings.effectiveNaturalScrolling(systemNaturalScrolling: systemNaturalScrolling)

        switch action {
        case let .moveCursorRelative(dx, dy):
            moveCursorRelative(dx: dx, dy: dy)

        case let .moveCursorAbsolute(nx, ny):
            moveCursorAbsolute(normalizedX: nx, normalizedY: ny)

        case let .leftMouseDown(clickCount):
            isLeftButtonDown = true
            let eventNum = allocateMouseEventNumber()
            activeLeftEventNumber = eventNum
            postMouseButton(type: .leftMouseDown, button: .left, clickCount: clickCount, eventNumber: eventNum)

        case let .leftMouseUp(clickCount):
            isLeftButtonDown = false
            let eventNum = activeLeftEventNumber != 0 ? activeLeftEventNumber : allocateMouseEventNumber()
            activeLeftEventNumber = 0
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: clickCount, eventNumber: eventNum)

        case let .leftClick(clickCount):
            let eventNum = allocateMouseEventNumber()
            postMouseButton(type: .leftMouseDown, button: .left, clickCount: clickCount, eventNumber: eventNum)
            // Brief press duration ensures Dock/Mission Control window picking registers synthetic clicks.
            usleep(12_000)
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: clickCount, eventNumber: eventNum)

        case .rightClick:
            let eventNum = allocateMouseEventNumber()
            postMouseButton(type: .rightMouseDown, button: .right, clickCount: 1, eventNumber: eventNum)
            usleep(12_000)
            postMouseButton(type: .rightMouseUp, button: .right, clickCount: 1, eventNumber: eventNum)

        case .lookUp:
            AppLog.gesture.info("Gesture recognized: lookUp -> Control+Command+D")
            postKeyStroke(keyCode: KeyCode.d, flags: [.maskControl, .maskCommand])

        case .forceClick:
            AppLog.gesture.info("Gesture recognized: forceClick -> Control+Command+D")
            postKeyStroke(keyCode: KeyCode.d, flags: [.maskControl, .maskCommand])

        case .notificationCenter:
            AppLog.gesture.info("Gesture recognized: notificationCenter")
            toggleNotificationCenter()

        case let .scroll(deltaX, deltaY, phase, momentumPhase):
            postSmoothScroll(
                deltaX: deltaX,
                deltaY: deltaY,
                phase: phase,
                momentumPhase: momentumPhase,
                naturalScrolling: natural
            )

        case let .pinchZoom(magnificationDelta, phase):
            handlePinchZoom(
                magnificationDelta: magnificationDelta,
                phase: phase,
                backend: settings.gestureBackend
            )

        case let .rotate(rotationDegrees, phase):
            handleRotate(
                rotationDegrees: rotationDegrees,
                phase: phase,
                backend: settings.gestureBackend
            )

        case .smartZoom:
            handleSmartZoom(backend: settings.gestureBackend)

        case let .navigationSwipe(direction):
            handleNavigationSwipe(direction: direction, backend: settings.gestureBackend)

        case let .dockSwipe(axis, progress, velocity, phase, committedDirection):
            handleDockSwipe(
                axis: axis,
                progress: progress,
                velocity: velocity,
                phase: phase,
                committedDirection: committedDirection,
                backend: settings.gestureBackend,
                naturalScrolling: natural,
                systemNaturalScrolling: systemNaturalScrolling
            )

        case .appSwitcherBegin:
            AppLog.gesture.info("Gesture recognized: appSwitcherBegin")
            beginAppSwitcher()

        case let .appSwitcherStep(direction):
            stepAppSwitcher(direction: direction)

        case .appSwitcherCommit:
            AppLog.gesture.info("Gesture recognized: appSwitcherCommit")
            commitAppSwitcher()

        case .appSwitcherCancel:
            AppLog.gesture.info("Gesture recognized: appSwitcherCancel")
            cancelAppSwitcher()

        case .absoluteModeToggled, .pauseToggled:
            break
        }
    }

    /// Releases any held synthetic modifiers/buttons (e.g. on app termination or disconnect).
    public func releaseAllHeldInputs() {
        fluid.closePinchIfNeeded()
        fluid.closeRotateIfNeeded()
        if isLeftButtonDown {
            isLeftButtonDown = false
            let eventNum = activeLeftEventNumber != 0 ? activeLeftEventNumber : allocateMouseEventNumber()
            activeLeftEventNumber = 0
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: 1, eventNumber: eventNum)
        }
        if isCommandHeldForSwitcher {
            cancelAppSwitcher()
        }
    }

    // MARK: - Pointer & Mouse Buttons

    private func currentCursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func moveCursorRelative(dx: Double, dy: Double) {
        cursorFracX += dx
        cursorFracY += dy
        let stepX = cursorFracX.rounded(.towardZero)
        let stepY = cursorFracY.rounded(.towardZero)
        guard stepX != 0 || stepY != 0 else { return }
        cursorFracX -= stepX
        cursorFracY -= stepY

        let current = currentCursorLocation()
        let proposed = CGPoint(x: current.x + stepX, y: current.y + stepY)
        let target = clampToActiveDisplays(proposed, fallbackOrigin: current)

        let eventType: CGEventType = isLeftButtonDown ? .leftMouseDragged : .mouseMoved
        let button: CGMouseButton = .left
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: eventType,
            mouseCursorPosition: target,
            mouseButton: button
        ) else { return }

        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(stepX))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(stepY))
        event.post(tap: .cghidEventTap)
    }

    private func moveCursorAbsolute(normalizedX: Double, normalizedY: Double) {
        let bounds = activeDisplayBounds(containing: currentCursorLocation())
        let target = CGPoint(
            x: bounds.minX + normalizedX * max(bounds.width - 1.0, 1.0),
            y: bounds.minY + normalizedY * max(bounds.height - 1.0, 1.0)
        )
        let eventType: CGEventType = isLeftButtonDown ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: eventType,
            mouseCursorPosition: target,
            mouseButton: .left
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func allocateMouseEventNumber() -> Int64 {
        let current = nextMouseEventNumber
        nextMouseEventNumber &+= 1
        if nextMouseEventNumber <= 0 { nextMouseEventNumber = 1 }
        return current
    }

    private func postMouseButton(
        type: CGEventType,
        button: CGMouseButton,
        clickCount: Int,
        eventNumber: Int64
    ) {
        let location = currentCursorLocation()
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: location,
            mouseButton: button
        ) else { return }
        let isDown = (type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown)
        event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
        event.setIntegerValueField(.mouseEventClickState, value: Int64(max(clickCount, 1)))
        event.setDoubleValueField(.mouseEventPressure, value: isDown ? 1.0 : 0.0)
        event.post(tap: .cghidEventTap)
    }

    private func clampToActiveDisplays(_ point: CGPoint, fallbackOrigin: CGPoint) -> CGPoint {
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else {
            let main = CGDisplayBounds(CGMainDisplayID())
            return clampPoint(point, to: main)
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetOnlineDisplayList(displayCount, &displays, &displayCount)
        let rects = displays.prefix(Int(displayCount)).map { CGDisplayBounds($0) }

        if rects.contains(where: { $0.contains(point) }) {
            return point
        }

        if let currentRect = rects.first(where: { $0.contains(fallbackOrigin) }) {
            return clampPoint(point, to: currentRect)
        }
        return clampPoint(point, to: CGDisplayBounds(CGMainDisplayID()))
    }

    private func activeDisplayBounds(containing point: CGPoint) -> CGRect {
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else {
            return CGDisplayBounds(CGMainDisplayID())
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetOnlineDisplayList(displayCount, &displays, &displayCount)
        for id in displays.prefix(Int(displayCount)) {
            let rect = CGDisplayBounds(id)
            if rect.contains(point) {
                return rect
            }
        }
        return CGDisplayBounds(CGMainDisplayID())
    }

    private func clampPoint(_ p: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(p.x, rect.minX), rect.maxX - 1.0),
            y: min(max(p.y, rect.minY), rect.maxY - 1.0)
        )
    }

    // MARK: - Smooth Phased Trackpad Scrolling

    private func postSmoothScroll(
        deltaX: Double,
        deltaY: Double,
        phase: ScrollPhase,
        momentumPhase: MomentumPhase,
        naturalScrolling: Bool
    ) {
        let isPhaseBoundary = (phase == .began || phase == .ended || phase == .cancelled
            || momentumPhase == .begin || momentumPhase == .end)

        scrollFracX += deltaX
        scrollFracY += deltaY
        let dxInt = Int32(clamping: Int(scrollFracX.rounded(.towardZero)))
        let dyInt = Int32(clamping: Int(scrollFracY.rounded(.towardZero)))
        scrollFracX -= Double(dxInt)
        scrollFracY -= Double(dyInt)

        if phase == .ended || phase == .cancelled || momentumPhase == .end {
            scrollFracX = 0
            scrollFracY = 0
        }

        guard isPhaseBoundary || dxInt != 0 || dyInt != 0 else { return }

        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: dyInt,
            wheel2: dxInt,
            wheel3: 0
        ) else { return }

        event.location = currentCursorLocation()
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dyInt))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dxInt))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase.rawValue)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase.rawValue)
        event.setIntegerValueField(Self.scrollInvertedField, value: naturalScrolling ? 1 : 0)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Pinch, Rotate, Smart Zoom, Navigation Swipe, Dock Swipe, Notification Center

    private func handlePinchZoom(
        magnificationDelta: Double,
        phase: GesturePhase,
        backend: GestureBackend
    ) {
        if phase == .began || phase == .ended {
            AppLog.gesture.info(
                "Gesture pinchZoom phase=\(phase.rawValue, privacy: .public) backend=\(backend.rawValue, privacy: .public)"
            )
        }
        switch backend {
        case .fluidPrivateEvents:
            fluid.postPinch(magnificationDelta: magnificationDelta, phase: phase)
            if phase == .began {
                AppLog.backend.info("Action fired: pinchZoom via fluid kIOHIDEventTypeZoom")
            }

        case .keyboardShortcuts:
            if phase == .began || phase == .ended || phase == .cancelled {
                shortcutPinchAccum = 0
                return
            }
            shortcutPinchAccum += magnificationDelta
            let stepThreshold = 0.18
            while shortcutPinchAccum >= stepThreshold {
                AppLog.backend.info("Action fired: Zoom In via Cmd+=")
                postKeyStroke(keyCode: KeyCode.equal, flags: .maskCommand)
                shortcutPinchAccum -= stepThreshold
            }
            while shortcutPinchAccum <= -stepThreshold {
                AppLog.backend.info("Action fired: Zoom Out via Cmd+-")
                postKeyStroke(keyCode: KeyCode.minus, flags: .maskCommand)
                shortcutPinchAccum += stepThreshold
            }
        }
    }

    private func handleRotate(
        rotationDegrees: Double,
        phase: GesturePhase,
        backend: GestureBackend
    ) {
        if phase == .began || phase == .ended {
            AppLog.gesture.info(
                "Gesture rotate phase=\(phase.rawValue, privacy: .public) backend=\(backend.rawValue, privacy: .public)"
            )
        }
        switch backend {
        case .fluidPrivateEvents:
            fluid.postRotation(degrees: rotationDegrees, phase: phase)
            if phase == .began {
                AppLog.backend.info("Action fired: rotate via fluid kIOHIDEventTypeRotation")
            }

        case .keyboardShortcuts:
            if phase == .began || phase == .ended || phase == .cancelled {
                shortcutRotateAccum = 0
                return
            }
            shortcutRotateAccum += rotationDegrees
            let stepDegrees = 45.0
            // Positive = CCW (Cmd+L in Preview/Photos), Negative = CW (Cmd+R).
            while shortcutRotateAccum >= stepDegrees {
                AppLog.backend.info("Action fired: Rotate CCW via Cmd+L")
                postKeyStroke(keyCode: KeyCode.l, flags: .maskCommand)
                shortcutRotateAccum -= stepDegrees
            }
            while shortcutRotateAccum <= -stepDegrees {
                AppLog.backend.info("Action fired: Rotate CW via Cmd+R")
                postKeyStroke(keyCode: KeyCode.r, flags: .maskCommand)
                shortcutRotateAccum += stepDegrees
            }
        }
    }

    private func handleSmartZoom(backend: GestureBackend) {
        AppLog.gesture.info("Gesture smartZoom backend=\(backend.rawValue, privacy: .public)")
        switch backend {
        case .fluidPrivateEvents:
            AppLog.backend.info("Action fired: Smart Zoom via fluid kIOHIDEventTypeZoomToggle")
            fluid.postSmartZoom()
        case .keyboardShortcuts:
            AppLog.backend.info("Action fired: Smart Zoom / Reset Zoom via Cmd+0")
            postKeyStroke(keyCode: KeyCode.zero, flags: .maskCommand)
        }
    }

    private func handleNavigationSwipe(direction: NavigationDirection, backend: GestureBackend) {
        AppLog.gesture.info(
            "Gesture navigationSwipe dir=\(String(describing: direction), privacy: .public) backend=\(backend.rawValue, privacy: .public)"
        )
        switch backend {
        case .fluidPrivateEvents:
            AppLog.backend.info(
                "Action fired: Navigation Swipe via fluid kIOHIDEventTypeNavigationSwipe dir=\(String(describing: direction), privacy: .public)"
            )
            fluid.postNavigationSwipe(direction: direction)
        case .keyboardShortcuts:
            let key = (direction == .back) ? KeyCode.leftBracket : KeyCode.rightBracket
            let label = (direction == .back) ? "Cmd+[" : "Cmd+]"
            AppLog.backend.info("Action fired: Navigation Swipe via \(label, privacy: .public)")
            postKeyStroke(keyCode: key, flags: .maskCommand)
        }
    }

    private func handleDockSwipe(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase,
        committedDirection: SwipeDirection?,
        backend: GestureBackend,
        naturalScrolling: Bool,
        systemNaturalScrolling: Bool
    ) {
        if phase == .began {
            let effectiveBackend: String
            if backend == .fluidPrivateEvents {
                effectiveBackend = fluid.isDockSwipeFluidVerified
                    ? fluid.dockSwipePath.rawValue
                    : "\(fluid.dockSwipePath.rawValue)+deterministic-commit"
            } else {
                effectiveBackend = "deterministic-actions"
            }
            AppLog.gesture.info(
                "Gesture dockSwipe began axis=\(axis.rawValue, privacy: .public) backend=\(effectiveBackend, privacy: .public)"
            )
        } else if phase == .ended || phase == .cancelled {
            AppLog.gesture.info(
                "Gesture dockSwipe end axis=\(axis.rawValue, privacy: .public) phase=\(phase.rawValue, privacy: .public) progress=\(progress, format: .fixed(precision: 2), privacy: .public) committed=\(String(describing: committedDirection), privacy: .public)"
            )
        }

        if backend == .fluidPrivateEvents {
            let posted = fluid.postDockSwipe(
                axis: axis,
                progress: progress,
                velocity: velocity,
                phase: phase,
                committedDirection: committedDirection,
                naturalScrolling: naturalScrolling,
                systemNaturalScrolling: systemNaturalScrolling
            )
            // Only skip the deterministic commit action when the fluid path is verified (legacy macOS 14-26).
            // On macOS 27+ (iohid-skylight) or unavailable, always fire the deterministic action on commit
            // so Mission Control / App Expose / Spaces / Show Desktop / Launchpad never silently no-op.
            if posted && fluid.isDockSwipeFluidVerified {
                if phase == .ended, let direction = committedDirection {
                    AppLog.backend.info(
                        "Action fired: DockSwipe committed via verified fluid \(self.fluid.dockSwipePath.rawValue, privacy: .public) direction=\(String(describing: direction), privacy: .public)"
                    )
                }
                return
            }
            if !didLogExperimentalCommitFallback {
                didLogExperimentalCommitFallback = true
                AppLog.backend.info(
                    "Fluid DockSwipe path \(self.fluid.dockSwipePath.rawValue, privacy: .public) is unverified on this macOS; firing deterministic macOS action on commit"
                )
            }
        }

        guard phase == .ended, let direction = committedDirection else { return }
        postDockSwipeDeterministic(direction: direction, naturalScrolling: naturalScrolling)
    }

    private func postDockSwipeDeterministic(direction: SwipeDirection, naturalScrolling: Bool) {
        switch direction {
        case .up:
            let missionControlURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            if FileManager.default.fileExists(atPath: missionControlURL.path) {
                AppLog.backend.info(
                    "Action fired: Mission Control via openApplication(\(missionControlURL.path, privacy: .public))"
                )
                NSWorkspace.shared.openApplication(
                    at: missionControlURL,
                    configuration: NSWorkspace.OpenConfiguration(),
                    completionHandler: nil
                )
            } else {
                AppLog.backend.info(
                    "Action fired: Mission Control via Ctrl+Up (wrapped kVK_Control, flags=ctrl+fn+numpad)"
                )
                postKeyStroke(keyCode: KeyCode.upArrow, flags: .maskControl)
            }

        case .down:
            if let sendDockNotification = coreDockSendNotification {
                AppLog.backend.info(
                    "Action fired: App Expose via CoreDockSendNotification(com.apple.expose.front.awake)"
                )
                sendDockNotification("com.apple.expose.front.awake" as CFString, nil)
            } else {
                AppLog.backend.info(
                    "Action fired: App Expose via Ctrl+Down (wrapped kVK_Control, flags=ctrl+fn+numpad)"
                )
                postKeyStroke(keyCode: KeyCode.downArrow, flags: .maskControl)
            }

        case .left:
            let key = naturalScrolling ? KeyCode.rightArrow : KeyCode.leftArrow
            let arrowName = naturalScrolling ? "Right" : "Left"
            AppLog.backend.info(
                "Action fired: Switch Space via Ctrl+\(arrowName, privacy: .public) (swipe=left, natural=\(naturalScrolling, privacy: .public), wrapped kVK_Control, flags=ctrl+fn+numpad)"
            )
            postKeyStroke(keyCode: key, flags: .maskControl)

        case .right:
            let key = naturalScrolling ? KeyCode.leftArrow : KeyCode.rightArrow
            let arrowName = naturalScrolling ? "Left" : "Right"
            AppLog.backend.info(
                "Action fired: Switch Space via Ctrl+\(arrowName, privacy: .public) (swipe=right, natural=\(naturalScrolling, privacy: .public), wrapped kVK_Control, flags=ctrl+fn+numpad)"
            )
            postKeyStroke(keyCode: key, flags: .maskControl)

        case .spread:
            if let sendDockNotification = coreDockSendNotification {
                AppLog.backend.info(
                    "Action fired: Show Desktop via CoreDockSendNotification(com.apple.showdesktop.awake)"
                )
                sendDockNotification("com.apple.showdesktop.awake" as CFString, nil)
            } else {
                AppLog.backend.info("Action fired: Show Desktop via F11 (flags=fn)")
                postKeyStroke(keyCode: KeyCode.f11, flags: [])
            }

        case .pinchIn:
            openAppsOrLaunchpad()
        }
    }

    private func openAppsOrLaunchpad() {
        let candidates = [
            URL(fileURLWithPath: "/System/Applications/Apps.app"),
            URL(fileURLWithPath: "/System/Applications/Launchpad.app"),
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            AppLog.backend.info(
                "Action fired: Apps/Launchpad via openApplication(\(url.path, privacy: .public))"
            )
            NSWorkspace.shared.openApplication(
                at: url,
                configuration: NSWorkspace.OpenConfiguration(),
                completionHandler: nil
            )
            return
        }
        AppLog.backend.info("Action fired: Apps/Launchpad via F4 (flags=fn)")
        postKeyStroke(keyCode: KeyCode.f4, flags: .maskSecondaryFn)
    }

    private func toggleNotificationCenter() {
        // On macOS 27.2+, AXPress on the clock can flash Notification Center open and shut;
        // clicking the clock's frame via CGEvent and restoring the cursor toggles it cleanly.
        if let clockCenter = menuBarClockCenter() {
            let savedCursor = currentCursorLocation()
            if let down = CGEvent(
                mouseEventSource: source,
                mouseType: .leftMouseDown,
                mouseCursorPosition: clockCenter,
                mouseButton: .left
            ),
               let up = CGEvent(
                mouseEventSource: source,
                mouseType: .leftMouseUp,
                mouseCursorPosition: clockCenter,
                mouseButton: .left
            ) {
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                if let restore = CGEvent(
                    mouseEventSource: source,
                    mouseType: .mouseMoved,
                    mouseCursorPosition: savedCursor,
                    mouseButton: .left
                ) {
                    restore.post(tap: .cghidEventTap)
                }
                AppLog.backend.info("Toggled Notification Center via menu-bar clock click")
                return
            }
        }
        // Fallback: macOS Fn+N Notification Center shortcut.
        AppLog.backend.info("Toggled Notification Center via Fn+N fallback")
        postKeyStroke(keyCode: KeyCode.n, flags: .maskSecondaryFn)
    }

    private func menuBarClockCenter() -> CGPoint? {
        guard let cc = NSWorkspace.shared.runningApplications.first(
            where: { $0.bundleIdentifier == "com.apple.controlcenter" }
        ) else { return nil }

        let appElement = AXUIElementCreateApplication(cc.processIdentifier)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef,
              CFGetTypeID(menuBar) == AXUIElementGetTypeID()
        else { return nil }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let items = childrenRef as? [AXUIElement]
        else { return nil }

        for item in items {
            var idRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXIdentifierAttribute as CFString, &idRef) == .success,
                  let identifier = idRef as? String,
                  identifier.lowercased().contains("clock")
            else { continue }

            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posVal = posRef,
                  let sizeVal = sizeRef,
                  CFGetTypeID(posVal) == AXValueGetTypeID(),
                  CFGetTypeID(sizeVal) == AXValueGetTypeID()
            else { continue }

            var pos = CGPoint.zero
            var size = CGSize.zero
            if AXValueGetValue(posVal as! AXValue, .cgPoint, &pos),
               AXValueGetValue(sizeVal as! AXValue, .cgSize, &size),
               size.width > 0, size.height > 0
            {
                return CGPoint(x: pos.x + size.width * 0.5, y: pos.y + size.height * 0.5)
            }
        }
        return nil
    }

    // MARK: - App Switcher Scrub (Cmd+Tab)

    private func beginAppSwitcher() {
        guard !isCommandHeldForSwitcher else { return }
        isCommandHeldForSwitcher = true
        if let cmdDown = CGEvent(keyboardEventSource: keyboardSource, virtualKey: KeyCode.command, keyDown: true) {
            cmdDown.flags = .maskCommand
            cmdDown.post(tap: .cghidEventTap)
        }
    }

    private func stepAppSwitcher(direction: HorizontalDirection) {
        if !isCommandHeldForSwitcher {
            beginAppSwitcher()
        }
        let flags: CGEventFlags = (direction == .right)
            ? .maskCommand
            : [.maskCommand, .maskShift]
        postKeyStroke(keyCode: KeyCode.tab, flags: flags, wrapModifiers: false)
    }

    private func commitAppSwitcher() {
        guard isCommandHeldForSwitcher else { return }
        isCommandHeldForSwitcher = false
        if let cmdUp = CGEvent(keyboardEventSource: keyboardSource, virtualKey: KeyCode.command, keyDown: false) {
            cmdUp.flags = []
            cmdUp.post(tap: .cghidEventTap)
        }
    }

    private func cancelAppSwitcher() {
        guard isCommandHeldForSwitcher else { return }
        postKeyStroke(keyCode: KeyCode.escape, flags: .maskCommand, wrapModifiers: false)
        commitAppSwitcher()
    }

    // MARK: - Keyboard Helper

    private func postKeyStroke(
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        wrapModifiers: Bool = true
    ) {
        let steps = KeyStrokeSynthesizer.eventSequence(
            keyCode: UInt16(keyCode),
            requestedFlags: MacEventFlags(rawValue: flags.rawValue),
            wrapModifiers: wrapModifiers
        )
        for step in steps {
            guard let event = CGEvent(
                keyboardEventSource: keyboardSource,
                virtualKey: CGKeyCode(step.keyCode),
                keyDown: step.isKeyDown
            ) else { continue }
            event.flags = CGEventFlags(rawValue: step.flags.rawValue)
            event.post(tap: .cghidEventTap)
            if step.keyCode == UInt16(keyCode) && step.isKeyDown {
                usleep(6_000)
            }
        }
    }
}
#endif
