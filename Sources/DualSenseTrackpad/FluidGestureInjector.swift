#if os(macOS)
import CoreGraphics
import Foundation
import TrackpadCore

/// Synthesizes macOS undocumented gesture and DockControl `CGEvent`s so Mission Control,
/// App Expose, Space switching, Pinch-to-Zoom, Smart Zoom, and Navigation Swipes run with
/// native finger-following macOS animations from user space (no kext, no SIP changes).
///
/// Field conventions are well-known community-documented CoreGraphics/WindowServer fields
/// (macOS 14 - 26; see README for macOS 27+ notes and public keyboard-shortcut fallback).
@MainActor
public final class FluidGestureInjector {
    private enum PrivateField {
        static let marker41 = CGEventField(rawValue: 41)!
        static let eventType = CGEventField(rawValue: 55)!
        static let gestureHIDType = CGEventField(rawValue: 110)!
        static let magnification = CGEventField(rawValue: 113)!
        static let swipeMask = CGEventField(rawValue: 115)!
        static let dockSwipeMotion = CGEventField(rawValue: 123)!
        static let dockSwipeProgress = CGEventField(rawValue: 124)!
        static let dockSwipeVelocityX = CGEventField(rawValue: 129)!
        static let dockSwipeVelocityY = CGEventField(rawValue: 130)!
        static let gesturePhase = CGEventField(rawValue: 132)!
        static let gesturePhaseAlias = CGEventField(rawValue: 134)!
        static let dockSwipeProgressFloatBits = CGEventField(rawValue: 135)!
        static let dockSwipeZoomDeltaX = CGEventField(rawValue: 139)!
    }

    private enum PrivateEventType {
        static let gesture: Int64 = 29      // NSEventTypeGesture
        static let dockControl: Int64 = 30  // DockControl / NSEventTypeMagnify raw slot
    }

    private enum HIDGestureType {
        static let zoom: Int64 = 8              // kIOHIDEventTypeZoom
        static let navigationSwipe: Int64 = 16  // kIOHIDEventTypeNavigationSwipe
        static let zoomToggle: Int64 = 22       // kIOHIDEventTypeZoomToggle (Smart Zoom)
        static let dockSwipe: Int64 = 23        // kIOHIDEventTypeDockSwipe
    }

    private enum SwipeMask {
        static let none: Int64 = 0
        static let left: Int64 = 1 << 2   // Back in Safari/Finder
        static let right: Int64 = 1 << 3  // Forward in Safari/Finder
    }

    private let source: CGEventSource?
    private var isPinchOpen: Bool = false
    private var dockSwipeGeneration: UInt64 = 0

    public init(source: CGEventSource?) {
        self.source = source
    }

    // MARK: - Pinch-to-Zoom (Native Magnify)

    public func postPinch(magnificationDelta: Double, phase: GesturePhase) {
        if phase == .began {
            isPinchOpen = true
        } else if phase == .ended || phase == .cancelled {
            guard isPinchOpen else { return }
            isPinchOpen = false
        }

        guard let event = CGEvent(source: source) else { return }
        if let gestureType = CGEventType(rawValue: UInt32(PrivateEventType.gesture)) {
            event.type = gestureType
        }
        event.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.gesture)
        event.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.zoom)
        event.setIntegerValueField(PrivateField.gesturePhase, value: phase.rawValue)
        event.setDoubleValueField(PrivateField.magnification, value: magnificationDelta)
        event.post(tap: .cghidEventTap)
    }

    public func closePinchIfNeeded() {
        if isPinchOpen {
            postPinch(magnificationDelta: 0, phase: .ended)
        }
    }

    // MARK: - Smart Zoom (Two-Finger Double-Tap)

    public func postSmartZoom() {
        guard let event = CGEvent(source: source) else { return }
        if let gestureType = CGEventType(rawValue: UInt32(PrivateEventType.gesture)) {
            event.type = gestureType
        }
        event.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.gesture)
        event.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.zoomToggle)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Navigation Swipe (Back / Forward)

    public func postNavigationSwipe(direction: NavigationDirection) {
        let mask: Int64 = (direction == .back) ? SwipeMask.left : SwipeMask.right

        guard let began = CGEvent(source: source),
              let ended = CGEvent(source: source)
        else { return }

        began.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.gesture)
        began.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.navigationSwipe)
        began.setIntegerValueField(PrivateField.gesturePhase, value: GesturePhase.began.rawValue)
        began.setIntegerValueField(PrivateField.swipeMask, value: mask)
        began.post(tap: .cgSessionEventTap)

        ended.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.gesture)
        ended.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.navigationSwipe)
        ended.setIntegerValueField(PrivateField.gesturePhase, value: GesturePhase.ended.rawValue)
        ended.setIntegerValueField(PrivateField.swipeMask, value: SwipeMask.none)
        ended.post(tap: .cgSessionEventTap)
    }

    // MARK: - Fluid Dock Swipe (Mission Control, App Expose, Spaces)

    public func postDockSwipe(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase,
        naturalScrolling: Bool
    ) {
        // Horizontal space direction aligns with natural scrolling preference on macOS.
        let directedProgress: Double
        let directedVelocity: Double
        switch axis {
        case .vertical:
            directedProgress = progress
            directedVelocity = velocity
        case .horizontal:
            let sign = naturalScrolling ? 1.0 : -1.0
            directedProgress = progress * sign
            directedVelocity = velocity * sign
        }

        if phase == .began {
            dockSwipeGeneration &+= 1
        }

        emitDockSwipePair(
            axis: axis,
            progress: directedProgress,
            velocity: directedVelocity,
            phase: phase
        )

        // Guard against WindowServer dropping a terminal end event under load (stuck animation).
        if phase == .ended || phase == .cancelled {
            let gen = dockSwipeGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, self.dockSwipeGeneration == gen else { return }
                self.emitDockSwipePair(
                    axis: axis,
                    progress: directedProgress,
                    velocity: directedVelocity,
                    phase: phase
                )
            }
        }
    }

    private func emitDockSwipePair(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase
    ) {
        guard let companion = CGEvent(source: source),
              let dockEvent = CGEvent(source: source)
        else { return }

        let markerValue: Int64 = 33231

        // Companion type-29 gesture marker expected alongside DockControl type-30 events.
        companion.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.gesture)
        companion.setIntegerValueField(PrivateField.marker41, value: markerValue)

        // Main DockControl type-30 event carrying kIOHIDEventTypeDockSwipe (23).
        dockEvent.setIntegerValueField(PrivateField.eventType, value: PrivateEventType.dockControl)
        dockEvent.setIntegerValueField(PrivateField.marker41, value: markerValue)
        dockEvent.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.dockSwipe)
        dockEvent.setIntegerValueField(PrivateField.dockSwipeMotion, value: axis.rawValue)
        dockEvent.setIntegerValueField(PrivateField.gesturePhase, value: phase.rawValue)
        dockEvent.setIntegerValueField(PrivateField.gesturePhaseAlias, value: phase.rawValue)
        dockEvent.setDoubleValueField(PrivateField.dockSwipeProgress, value: progress)

        // WindowServer reads field 135 as the unsigned 32-bit IEEE-754 float bit pattern of progress.
        let float32Bits = Float32(progress).bitPattern
        dockEvent.setIntegerValueField(PrivateField.dockSwipeProgressFloatBits, value: Int64(float32Bits))
        // Dock's gesture filter expects field 139 to be non-zero (FLT_TRUE_MIN); zero causes silent drop.
        dockEvent.setDoubleValueField(PrivateField.dockSwipeZoomDeltaX, value: Double(Float.leastNonzeroMagnitude))

        switch axis {
        case .horizontal:
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityX, value: velocity)
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityY, value: 0.0)
        case .vertical:
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityX, value: 0.0)
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityY, value: velocity)
        }

        dockEvent.post(tap: .cgSessionEventTap)
        companion.post(tap: .cgSessionEventTap)
    }
}
#endif
