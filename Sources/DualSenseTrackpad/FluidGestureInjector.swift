#if os(macOS)
import CoreGraphics
import Darwin
import Foundation
import os
import TrackpadCore

/// Synthesizes macOS fluid gesture and DockControl events so Mission Control, App Expose,
/// Space switching, Show Desktop, Launchpad/Apps, Pinch-to-Zoom, Rotate, Smart Zoom, and
/// Navigation Swipes run with native finger-following macOS animations from user space
/// (no kext, no SIP changes, no third-party binaries).
///
/// - On macOS 27+, DockSwipe events attach a real `IOHIDEvent` (`kIOHIDEventTypeDockSwipe` +
///   optional `kIOHIDEventTypeVelocity` child) to the type-30 `CGEvent` via SkyLight's
///   `SLEventSetIOHIDEvent` loaded at runtime via `dlsym`.
/// - On macOS 14-26, DockSwipe events use the legacy paired type-30/type-29 `CGEvent` fields.
/// - If the macOS 27+ private bridge cannot be resolved or fails self-check, `postDockSwipe`
///   returns `false` so `EventInjector` automatically falls back to keyboard shortcuts.
@MainActor
public final class FluidGestureInjector {
    public enum DockSwipePath: String, Sendable {
        case iohidSkyLight = "iohid-skylight"
        case legacyCGEvent = "legacy-cgevent"
        case unavailable = "unavailable"
    }

    private enum PrivateField {
        static let marker41 = CGEventField(rawValue: 41)!
        static let eventType = CGEventField(rawValue: 55)!
        static let gestureHIDType = CGEventField(rawValue: 110)!
        static let magnification = CGEventField(rawValue: 113)!
        static let rotation = CGEventField(rawValue: 114)!
        static let swipeMask = CGEventField(rawValue: 115)!
        static let dockSwipeAxisDenormal = CGEventField(rawValue: 119)!
        static let dockSwipeMotion = CGEventField(rawValue: 123)!
        static let dockSwipeProgress = CGEventField(rawValue: 124)!
        static let dockSwipeVelocityX = CGEventField(rawValue: 129)!
        static let dockSwipeVelocityY = CGEventField(rawValue: 130)!
        static let gesturePhase = CGEventField(rawValue: 132)!
        static let gesturePhaseAlias = CGEventField(rawValue: 134)!
        static let dockSwipeProgressFloatBits = CGEventField(rawValue: 135)!
        static let dockSwipeInvertedFromDevice = CGEventField(rawValue: 136)!
        static let dockSwipeAxisDenormalAlias = CGEventField(rawValue: 139)!
        static let dockSwipeMotionAlias = CGEventField(rawValue: 165)!
    }

    private enum PrivateEventType {
        static let gesture: UInt32 = 29      // NSEventTypeGesture
        static let dockControl: UInt32 = 30  // DockControl / NSEventTypeMagnify carrier
    }

    private enum HIDGestureType {
        static let rotation: Int64 = 5          // kIOHIDEventTypeRotation
        static let zoom: Int64 = 8              // kIOHIDEventTypeZoom
        static let velocity: UInt32 = 9         // kIOHIDEventTypeVelocity
        static let navigationSwipe: Int64 = 16  // kIOHIDEventTypeNavigationSwipe
        static let zoomToggle: Int64 = 22       // kIOHIDEventTypeZoomToggle (Smart Zoom)
        static let dockSwipe: Int64 = 23        // kIOHIDEventTypeDockSwipe
    }

    private enum HIDEventField {
        static let dockSwipeMotion: UInt32 = (23 << 16) | 1
        static let dockSwipeProgress: UInt32 = (23 << 16) | 2
        static let dockSwipeFlavor: UInt32 = (23 << 16) | 5
        static let dockPrimaryFlavor: CFIndex = 3
        static let phaseShift: UInt32 = 24

        static let velocityX: UInt32 = (9 << 16) | 0
        static let velocityY: UInt32 = (9 << 16) | 1
        static let velocityZ: UInt32 = (9 << 16) | 2
    }

    private enum SwipeMask {
        static let none: Int64 = 0
        static let left: Int64 = 1 << 2   // Back in Safari/Finder
        static let right: Int64 = 1 << 3  // Forward in Safari/Finder
    }

    /// Runtime-resolved IOKit + SkyLight bridge for macOS 27+ DockSwipe `IOHIDEvent` attachment.
    private struct DockSwipeHIDBridge {
        typealias EventCreateFn = @convention(c) (CFAllocator?, UInt32, UInt64, UInt32) -> Unmanaged<CFTypeRef>?
        typealias EventSetIntFn = @convention(c) (CFTypeRef, UInt32, CFIndex) -> Void
        typealias EventSetDoubleFn = @convention(c) (CFTypeRef, UInt32, Double) -> Void
        typealias EventAppendFn = @convention(c) (CFTypeRef, CFTypeRef, UInt32) -> Void
        typealias SetIOHIDEventFn = @convention(c) (CGEvent, CFTypeRef) -> Void
        typealias CopyIOHIDEventFn = @convention(c) (CGEvent) -> Unmanaged<CFTypeRef>?

        let create: EventCreateFn
        let setInt: EventSetIntFn
        let setDouble: EventSetDoubleFn
        let append: EventAppendFn
        let setIOHIDEvent: SetIOHIDEventFn
        let copyIOHIDEvent: CopyIOHIDEventFn?

        static func loadAndVerify() -> DockSwipeHIDBridge? {
            func loadSymbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String, as type: T.Type) -> T? {
                guard let ptr = dlsym(handle, name) else { return nil }
                return unsafeBitCast(ptr, to: T.self)
            }

            let iokitPath = "/System/Library/Frameworks/IOKit.framework/IOKit"
            let skyLightPath = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
            guard let iokit = dlopen(iokitPath, RTLD_LAZY | RTLD_LOCAL),
                  let skyLight = dlopen(skyLightPath, RTLD_LAZY | RTLD_LOCAL)
            else {
                return nil
            }

            guard let create = loadSymbol(iokit, "IOHIDEventCreate", as: EventCreateFn.self),
                  let setInt = loadSymbol(iokit, "IOHIDEventSetIntegerValue", as: EventSetIntFn.self),
                  let setDouble = loadSymbol(iokit, "IOHIDEventSetDoubleValue", as: EventSetDoubleFn.self)
                      ?? loadSymbol(iokit, "IOHIDEventSetFloatValue", as: EventSetDoubleFn.self),
                  let append = loadSymbol(iokit, "IOHIDEventAppendEvent", as: EventAppendFn.self),
                  let setIOHIDEvent = loadSymbol(skyLight, "SLEventSetIOHIDEvent", as: SetIOHIDEventFn.self)
            else {
                return nil
            }

            let copyIOHIDEvent = loadSymbol(skyLight, "SLEventCopyIOHIDEvent", as: CopyIOHIDEventFn.self)
            let bridge = DockSwipeHIDBridge(
                create: create,
                setInt: setInt,
                setDouble: setDouble,
                append: append,
                setIOHIDEvent: setIOHIDEvent,
                copyIOHIDEvent: copyIOHIDEvent
            )

            // Lightweight round-trip self-test so we fail closed to shortcuts if the ABI ever shifts.
            guard bridge.selfTest() else { return nil }
            return bridge
        }

        private func selfTest() -> Bool {
            guard let cgEvent = CGEvent(source: nil),
                  let hidEvent = create(nil, UInt32(HIDGestureType.dockSwipe), 0, UInt32(GesturePhase.began.rawValue) << HIDEventField.phaseShift)?.takeRetainedValue()
            else {
                return false
            }
            cgEvent.type = unsafeBitCast(PrivateEventType.dockControl, to: CGEventType.self)
            setInt(hidEvent, HIDEventField.dockSwipeMotion, CFIndex(DockSwipeAxis.vertical.rawValue))
            setInt(hidEvent, HIDEventField.dockSwipeFlavor, HIDEventField.dockPrimaryFlavor)
            setDouble(hidEvent, HIDEventField.dockSwipeProgress, 0.25)
            setIOHIDEvent(cgEvent, hidEvent)

            if let copyIOHIDEvent {
                guard copyIOHIDEvent(cgEvent)?.takeRetainedValue() != nil else {
                    return false
                }
            }
            return true
        }
    }

    private let source: CGEventSource?
    private let hidBridge: DockSwipeHIDBridge?
    public let dockSwipePath: DockSwipePath

    private var isPinchOpen: Bool = false
    private var isRotateOpen: Bool = false
    private var dockSwipeGeneration: UInt64 = 0

    public var isDockSwipeFluidAvailable: Bool {
        dockSwipePath != .unavailable
    }

    public init(source: CGEventSource?) {
        self.source = source
        let majorVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if majorVersion >= 27 {
            if let bridge = DockSwipeHIDBridge.loadAndVerify() {
                self.hidBridge = bridge
                self.dockSwipePath = .iohidSkyLight
                AppLog.backend.info(
                    "Fluid DockSwipe backend initialized: path=\(self.dockSwipePath.rawValue, privacy: .public) macOS=\(majorVersion, privacy: .public)"
                )
            } else {
                self.hidBridge = nil
                self.dockSwipePath = .unavailable
                AppLog.backend.warning(
                    "macOS \(majorVersion, privacy: .public) SkyLight/IOHID DockSwipe bridge unavailable; will auto-fall back to keyboard shortcuts"
                )
            }
        } else {
            self.hidBridge = nil
            self.dockSwipePath = .legacyCGEvent
            AppLog.backend.info(
                "Fluid DockSwipe backend initialized: path=\(self.dockSwipePath.rawValue, privacy: .public) macOS=\(majorVersion, privacy: .public)"
            )
        }
    }

    private func makeEvent(type rawType: UInt32) -> CGEvent? {
        guard let event = CGEvent(source: source) ?? CGEvent(source: nil) else { return nil }
        event.type = unsafeBitCast(rawType, to: CGEventType.self)
        event.setIntegerValueField(PrivateField.eventType, value: Int64(rawType))
        return event
    }

    // MARK: - Pinch-to-Zoom (Native Magnify)

    public func postPinch(magnificationDelta: Double, phase: GesturePhase) {
        if phase == .began {
            isPinchOpen = true
        } else if phase == .ended || phase == .cancelled {
            guard isPinchOpen else { return }
            isPinchOpen = false
        }

        guard let event = makeEvent(type: PrivateEventType.gesture) else { return }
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

    // MARK: - Two-Finger Rotate (Native Rotation)

    public func postRotation(degrees: Double, phase: GesturePhase) {
        if phase == .began {
            isRotateOpen = true
        } else if phase == .ended || phase == .cancelled {
            guard isRotateOpen else { return }
            isRotateOpen = false
        }

        guard let event = makeEvent(type: PrivateEventType.gesture) else { return }
        event.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.rotation)
        event.setIntegerValueField(PrivateField.gesturePhase, value: phase.rawValue)
        event.setDoubleValueField(PrivateField.rotation, value: degrees)
        event.post(tap: .cghidEventTap)
    }

    public func closeRotateIfNeeded() {
        if isRotateOpen {
            postRotation(degrees: 0, phase: .ended)
        }
    }

    // MARK: - Smart Zoom (Two-Finger Double-Tap)

    public func postSmartZoom() {
        guard let event = makeEvent(type: PrivateEventType.gesture) else { return }
        event.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.zoomToggle)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Navigation Swipe (Back / Forward)

    public func postNavigationSwipe(direction: NavigationDirection) {
        let mask: Int64 = (direction == .back) ? SwipeMask.left : SwipeMask.right

        guard let began = makeEvent(type: PrivateEventType.gesture),
              let ended = makeEvent(type: PrivateEventType.gesture)
        else { return }

        began.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.navigationSwipe)
        began.setIntegerValueField(PrivateField.gesturePhase, value: GesturePhase.began.rawValue)
        began.setIntegerValueField(PrivateField.swipeMask, value: mask)
        began.post(tap: .cgSessionEventTap)

        ended.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.navigationSwipe)
        ended.setIntegerValueField(PrivateField.gesturePhase, value: GesturePhase.ended.rawValue)
        ended.setIntegerValueField(PrivateField.swipeMask, value: SwipeMask.none)
        ended.post(tap: .cgSessionEventTap)
    }

    // MARK: - Fluid Dock Swipe (Mission Control, App Expose, Spaces, Show Desktop, Launchpad/Apps)

    /// Attempts to post a fluid DockSwipe event. Returns `false` if the fluid path is unavailable
    /// on this OS version so the caller can automatically fall back to keyboard shortcuts.
    @discardableResult
    public func postDockSwipe(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase,
        committedDirection: SwipeDirection?,
        naturalScrolling: Bool,
        systemNaturalScrolling: Bool
    ) -> Bool {
        guard dockSwipePath != .unavailable else {
            return false
        }

        // Downgrade an uncommitted end (user slid back to origin) to cancelled so Dock snaps back cleanly.
        let effectivePhase: GesturePhase = (phase == .ended && committedDirection == nil) ? .cancelled : phase

        // Normalize progress and exit velocity together (same sign) to avoid end-of-transition rebound.
        let directedProgress: Double
        let directedVelocity: Double
        switch axis {
        case .vertical, .pinch:
            directedProgress = progress
            directedVelocity = velocity
        case .horizontal:
            let sign: Double
            switch dockSwipePath {
            case .iohidSkyLight:
                // macOS 27 WindowServer applies systemNaturalScrolling itself on IOHIDEvent DockSwipes.
                sign = (naturalScrolling == systemNaturalScrolling) ? 1.0 : -1.0
            case .legacyCGEvent:
                sign = naturalScrolling ? 1.0 : -1.0
            case .unavailable:
                sign = 1.0
            }
            directedProgress = progress * sign
            directedVelocity = velocity * sign
        }

        if effectivePhase == .began {
            dockSwipeGeneration &+= 1
        }

        let posted = emitDockSwipe(
            axis: axis,
            progress: directedProgress,
            velocity: directedVelocity,
            phase: effectivePhase
        )
        guard posted else { return false }

        // Guard against WindowServer dropping a terminal end event under load (stuck animation).
        if effectivePhase == .ended || effectivePhase == .cancelled {
            let gen = dockSwipeGeneration
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard let self, self.dockSwipeGeneration == gen else { return }
                _ = self.emitDockSwipe(
                    axis: axis,
                    progress: directedProgress,
                    velocity: directedVelocity,
                    phase: effectivePhase
                )
            }
        }
        return true
    }

    private func emitDockSwipe(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase
    ) -> Bool {
        switch dockSwipePath {
        case .iohidSkyLight:
            return emitDockSwipeIOHID(axis: axis, progress: progress, velocity: velocity, phase: phase)
        case .legacyCGEvent:
            return emitDockSwipeLegacy(axis: axis, progress: progress, velocity: velocity, phase: phase)
        case .unavailable:
            return false
        }
    }

    private func emitDockSwipeIOHID(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase
    ) -> Bool {
        guard let bridge = hidBridge,
              let dockEvent = makeEvent(type: PrivateEventType.dockControl)
        else { return false }

        let options = UInt32(phase.rawValue) << HIDEventField.phaseShift
        guard let hidEvent = bridge.create(nil, UInt32(HIDGestureType.dockSwipe), 0, options)?.takeRetainedValue() else {
            return false
        }

        bridge.setInt(hidEvent, HIDEventField.dockSwipeMotion, CFIndex(axis.rawValue))
        bridge.setInt(hidEvent, HIDEventField.dockSwipeFlavor, HIDEventField.dockPrimaryFlavor)
        bridge.setDouble(hidEvent, HIDEventField.dockSwipeProgress, progress)

        if phase == .ended || phase == .cancelled,
           let velEvent = bridge.create(nil, HIDGestureType.velocity, 0, 0)?.takeRetainedValue()
        {
            switch axis {
            case .horizontal:
                bridge.setDouble(velEvent, HIDEventField.velocityX, velocity)
                bridge.setDouble(velEvent, HIDEventField.velocityY, 0.0)
            case .vertical:
                bridge.setDouble(velEvent, HIDEventField.velocityX, 0.0)
                bridge.setDouble(velEvent, HIDEventField.velocityY, velocity)
            case .pinch:
                bridge.setDouble(velEvent, HIDEventField.velocityX, velocity)
                bridge.setDouble(velEvent, HIDEventField.velocityY, velocity)
            }
            bridge.setDouble(velEvent, HIDEventField.velocityZ, 0.0)
            bridge.append(hidEvent, velEvent, 0)
        }

        // Populate standard gesture metadata fields alongside the attached IOHIDEvent.
        dockEvent.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.dockSwipe)
        dockEvent.setIntegerValueField(PrivateField.dockSwipeMotion, value: axis.rawValue)
        dockEvent.setIntegerValueField(PrivateField.gesturePhase, value: phase.rawValue)
        dockEvent.setDoubleValueField(PrivateField.dockSwipeProgress, value: progress)

        // SLEventSetIOHIDEvent copies/retains internally; no extra CFRetain (avoids per-event leak).
        bridge.setIOHIDEvent(dockEvent, hidEvent)
        dockEvent.post(tap: .cgSessionEventTap)
        return true
    }

    private func emitDockSwipeLegacy(
        axis: DockSwipeAxis,
        progress: Double,
        velocity: Double,
        phase: GesturePhase
    ) -> Bool {
        guard let companion = makeEvent(type: PrivateEventType.gesture),
              let dockEvent = makeEvent(type: PrivateEventType.dockControl)
        else { return false }

        let markerValue: Int64 = 33231
        companion.setIntegerValueField(PrivateField.marker41, value: markerValue)

        dockEvent.setIntegerValueField(PrivateField.marker41, value: markerValue)
        dockEvent.setIntegerValueField(PrivateField.gestureHIDType, value: HIDGestureType.dockSwipe)
        dockEvent.setIntegerValueField(PrivateField.dockSwipeMotion, value: axis.rawValue)
        dockEvent.setIntegerValueField(PrivateField.dockSwipeMotionAlias, value: axis.rawValue)
        dockEvent.setIntegerValueField(PrivateField.gesturePhase, value: phase.rawValue)
        dockEvent.setIntegerValueField(PrivateField.gesturePhaseAlias, value: phase.rawValue)
        dockEvent.setDoubleValueField(PrivateField.dockSwipeProgress, value: progress)
        dockEvent.setIntegerValueField(PrivateField.dockSwipeInvertedFromDevice, value: 0)

        let float32Bits = Float32(progress).bitPattern
        dockEvent.setIntegerValueField(PrivateField.dockSwipeProgressFloatBits, value: Int64(float32Bits))

        // IEEE-754 denormal whose raw 32-bit pattern equals the integer axis (1, 2, or 3).
        let axisDenormal = Double(Float32(bitPattern: UInt32(axis.rawValue)))
        dockEvent.setDoubleValueField(PrivateField.dockSwipeAxisDenormal, value: axisDenormal)
        dockEvent.setDoubleValueField(PrivateField.dockSwipeAxisDenormalAlias, value: axisDenormal)

        switch axis {
        case .horizontal:
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityX, value: velocity)
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityY, value: 0.0)
        case .vertical:
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityX, value: 0.0)
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityY, value: velocity)
        case .pinch:
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityX, value: velocity)
            dockEvent.setDoubleValueField(PrivateField.dockSwipeVelocityY, value: velocity)
        }

        dockEvent.post(tap: .cgSessionEventTap)
        companion.post(tap: .cgSessionEventTap)
        return true
    }
}
#endif
