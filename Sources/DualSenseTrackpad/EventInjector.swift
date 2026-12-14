#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import TrackpadCore

/// Translates `TrackpadCore.TrackpadAction` commands into native macOS `CGEvent`s,
/// supporting both fluid private gesture synthesis and public keyboard-shortcut fallback.
@MainActor
public final class EventInjector {
    // Virtual keycodes (macOS HIToolbox Carbon / Events.h values, no Carbon import required).
    private enum KeyCode {
        static let tab: CGKeyCode = 0x30
        static let escape: CGKeyCode = 0x35
        static let command: CGKeyCode = 0x37
        static let leftBracket: CGKeyCode = 0x21   // '['
        static let rightBracket: CGKeyCode = 0x1E  // ']'
        static let equal: CGKeyCode = 0x18         // '=' / '+'
        static let minus: CGKeyCode = 0x1B         // '-'
        static let zero: CGKeyCode = 0x1D          // '0'
        static let leftArrow: CGKeyCode = 0x7B
        static let rightArrow: CGKeyCode = 0x7C
        static let downArrow: CGKeyCode = 0x7D
        static let upArrow: CGKeyCode = 0x7E
    }

    private static let scrollInvertedField = CGEventField(rawValue: 137)!

    private let source: CGEventSource?
    private let fluid: FluidGestureInjector

    private var isLeftButtonDown: Bool = false
    private var isCommandHeldForSwitcher: Bool = false

    private var cursorFracX: Double = 0
    private var cursorFracY: Double = 0
    private var scrollFracX: Double = 0
    private var scrollFracY: Double = 0
    private var shortcutPinchAccum: Double = 0

    public init() {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        self.source = eventSource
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
            postMouseButton(type: .leftMouseDown, button: .left, clickCount: clickCount)

        case let .leftMouseUp(clickCount):
            isLeftButtonDown = false
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: clickCount)

        case let .leftClick(clickCount):
            postMouseButton(type: .leftMouseDown, button: .left, clickCount: clickCount)
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: clickCount)

        case .rightClick:
            postMouseButton(type: .rightMouseDown, button: .right, clickCount: 1)
            postMouseButton(type: .rightMouseUp, button: .right, clickCount: 1)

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
                naturalScrolling: natural
            )

        case .appSwitcherBegin:
            beginAppSwitcher()

        case let .appSwitcherStep(direction):
            stepAppSwitcher(direction: direction)

        case .appSwitcherCommit:
            commitAppSwitcher()

        case .appSwitcherCancel:
            cancelAppSwitcher()

        case .absoluteModeToggled, .pauseToggled:
            break
        }
    }

    /// Releases any held synthetic modifiers/buttons (e.g. on app termination).
    public func releaseAllHeldInputs() {
        fluid.closePinchIfNeeded()
        if isLeftButtonDown {
            isLeftButtonDown = false
            postMouseButton(type: .leftMouseUp, button: .left, clickCount: 1)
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

    private func postMouseButton(type: CGEventType, button: CGMouseButton, clickCount: Int) {
        let location = currentCursorLocation()
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: location,
            mouseButton: button
        ) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(max(clickCount, 1)))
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

        // Clamp to the display that currently contains the cursor (or nearest display).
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

    // MARK: - Pinch, Smart Zoom, Navigation Swipe, Dock Swipe

    private func handlePinchZoom(
        magnificationDelta: Double,
        phase: GesturePhase,
        backend: GestureBackend
    ) {
        switch backend {
        case .fluidPrivateEvents:
            fluid.postPinch(magnificationDelta: magnificationDelta, phase: phase)

        case .keyboardShortcuts:
            if phase == .began || phase == .ended || phase == .cancelled {
                shortcutPinchAccum = 0
                return
            }
            shortcutPinchAccum += magnificationDelta
            let stepThreshold = 0.18
            while shortcutPinchAccum >= stepThreshold {
                postKeyStroke(keyCode: KeyCode.equal, flags: .maskCommand)
                shortcutPinchAccum -= stepThreshold
            }
            while shortcutPinchAccum <= -stepThreshold {
                postKeyStroke(keyCode: KeyCode.minus, flags: .maskCommand)
                shortcutPinchAccum += stepThreshold
            }
        }
    }

    private func handleSmartZoom(backend: GestureBackend) {
        switch backend {
        case .fluidPrivateEvents:
            fluid.postSmartZoom()
        case .keyboardShortcuts:
            postKeyStroke(keyCode: KeyCode.zero, flags: .maskCommand)
        }
    }

    private func handleNavigationSwipe(direction: NavigationDirection, backend: GestureBackend) {
        switch backend {
        case .fluidPrivateEvents:
            fluid.postNavigationSwipe(direction: direction)
        case .keyboardShortcuts:
            let key = (direction == .back) ? KeyCode.leftBracket : KeyCode.rightBracket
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
        naturalScrolling: Bool
    ) {
        switch backend {
        case .fluidPrivateEvents:
            fluid.postDockSwipe(
                axis: axis,
                progress: progress,
                velocity: velocity,
                phase: phase,
                naturalScrolling: naturalScrolling
            )

        case .keyboardShortcuts:
            guard phase == .ended, let direction = committedDirection else { return }
            switch direction {
            case .up:
                // Mission Control default macOS shortcut: Control + Up Arrow.
                postKeyStroke(keyCode: KeyCode.upArrow, flags: .maskControl)
            case .down:
                // Application Windows (App Expose) default macOS shortcut: Control + Down Arrow.
                postKeyStroke(keyCode: KeyCode.downArrow, flags: .maskControl)
            case .left:
                // Natural scrolling: swipe fingers left -> move to space on right (Control + Right).
                let key = naturalScrolling ? KeyCode.rightArrow : KeyCode.leftArrow
                postKeyStroke(keyCode: key, flags: .maskControl)
            case .right:
                let key = naturalScrolling ? KeyCode.leftArrow : KeyCode.rightArrow
                postKeyStroke(keyCode: key, flags: .maskControl)
            }
        }
    }

    // MARK: - App Switcher Scrub (Cmd+Tab)

    private func beginAppSwitcher() {
        guard !isCommandHeldForSwitcher else { return }
        isCommandHeldForSwitcher = true
        if let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: KeyCode.command, keyDown: true) {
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
        postKeyStroke(keyCode: KeyCode.tab, flags: flags)
    }

    private func commitAppSwitcher() {
        guard isCommandHeldForSwitcher else { return }
        isCommandHeldForSwitcher = false
        if let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: KeyCode.command, keyDown: false) {
            cmdUp.flags = []
            cmdUp.post(tap: .cghidEventTap)
        }
    }

    private func cancelAppSwitcher() {
        guard isCommandHeldForSwitcher else { return }
        postKeyStroke(keyCode: KeyCode.escape, flags: .maskCommand)
        commitAppSwitcher()
    }

    // MARK: - Keyboard Helper

    private func postKeyStroke(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
#endif
