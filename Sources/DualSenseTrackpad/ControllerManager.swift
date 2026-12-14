#if os(macOS)
import Combine
import Foundation
import GameController
import os
import TrackpadCore

/// Discovers and reads live touchpad & button state from a connected PS5 DualSense
/// (or DualShock 4) controller via Apple's `GameController` framework.
@MainActor
public final class ControllerManager: ObservableObject {
    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var controllerName: String = "No Controller"
    @Published public private(set) var batteryLevel: Float?

    public var threeFingerModifier: ModifierButton = .l1
    public var fourFingerModifier: ModifierButton = .l1AndR1
    public var appSwitcherModifier: ModifierButton = .r1

    public var onSample: ((TouchSample) -> Void)?
    public var onDisconnect: (() -> Void)?

    private struct AttachedPad {
        let controller: GCController
        let gamepad: GCExtendedGamepad
        let primaryPad: GCControllerDirectionPad
        let secondaryPad: GCControllerDirectionPad
        let padButton: GCControllerButtonInput
        let padKind: String
    }

    private var attached: AttachedPad?
    private var touchFilter = DualSenseTouchFilter()
    private let reportModeEnabler = HIDReportModeEnabler()
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?

    public init() {}

    public func start() {
        // Essential for a menu bar app so DualSense events still arrive while other apps are focused.
        GCController.shouldMonitorBackgroundEvents = true

        // Over Bluetooth the controller can stay in a basic mode that sends no touchpad data.
        reportModeEnabler.start()

        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.attachIfCompatible(controller)
            }
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.handleDisconnect(controller)
            }
        }

        // Attach any controller already paired before app launch.
        for controller in GCController.controllers() {
            if attachIfCompatible(controller) {
                break
            }
        }
    }

    public func stop() {
        if let connectObserver {
            NotificationCenter.default.removeObserver(connectObserver)
            self.connectObserver = nil
        }
        if let disconnectObserver {
            NotificationCenter.default.removeObserver(disconnectObserver)
            self.disconnectObserver = nil
        }
        reportModeEnabler.stop()
        detachCurrent()
    }

    @discardableResult
    private func attachIfCompatible(_ controller: GCController) -> Bool {
        if attached?.controller === controller {
            return true
        }

        let pad: AttachedPad?
        if let dualSense = controller.extendedGamepad as? GCDualSenseGamepad {
            pad = AttachedPad(
                controller: controller,
                gamepad: dualSense,
                primaryPad: dualSense.touchpadPrimary,
                secondaryPad: dualSense.touchpadSecondary,
                padButton: dualSense.touchpadButton,
                padKind: "GCDualSenseGamepad"
            )
        } else if let dualShock = controller.extendedGamepad as? GCDualShockGamepad {
            pad = AttachedPad(
                controller: controller,
                gamepad: dualShock,
                primaryPad: dualShock.touchpadPrimary,
                secondaryPad: dualShock.touchpadSecondary,
                padButton: dualShock.touchpadButton,
                padKind: "GCDualShockGamepad"
            )
        } else {
            pad = nil
        }

        guard let pad else { return false }

        detachCurrent()
        touchFilter.reset()
        controller.handlerQueue = .main
        attached = pad
        isConnected = true
        let name = controller.vendorName ?? "DualSense Wireless Controller"
        controllerName = name
        batteryLevel = controller.battery?.batteryLevel

        AppLog.controller.info(
            "Controller attached: name=\(name, privacy: .public) profile=\(pad.padKind, privacy: .public)"
        )

        // The extended-gamepad handler doesn't fire for DualSense touchpad elements,
        // so the touchpad surfaces and click need their own handlers.
        pad.gamepad.valueChangedHandler = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.emitCurrentSample() }
        }
        pad.primaryPad.valueChangedHandler = { [weak self] _, _, _ in
            Task { @MainActor [weak self] in self?.emitCurrentSample() }
        }
        pad.secondaryPad.valueChangedHandler = { [weak self] _, _, _ in
            Task { @MainActor [weak self] in self?.emitCurrentSample() }
        }
        pad.padButton.valueChangedHandler = { [weak self] _, _, _ in
            Task { @MainActor [weak self] in self?.emitCurrentSample() }
        }
        return true
    }

    private func handleDisconnect(_ controller: GCController) {
        guard attached?.controller === controller else { return }
        let name = controllerName
        detachCurrent()
        AppLog.controller.info("Controller disconnected: name=\(name, privacy: .public)")
        onDisconnect?()

        // Fall back to another connected DualSense if one is available.
        for candidate in GCController.controllers() where candidate !== controller {
            if attachIfCompatible(candidate) {
                return
            }
        }
    }

    private func detachCurrent() {
        if let current = attached {
            current.gamepad.valueChangedHandler = nil
            current.primaryPad.valueChangedHandler = nil
            current.secondaryPad.valueChangedHandler = nil
            current.padButton.valueChangedHandler = nil
        }
        touchFilter.reset()
        attached = nil
        isConnected = false
        controllerName = "No Controller"
        batteryLevel = nil
    }

    private func emitCurrentSample() {
        guard let pad = attached else { return }

        if let level = pad.controller.battery?.batteryLevel, level != batteryLevel {
            batteryLevel = level
        }

        let primary = touchFilter.filter(
            slot: 0,
            rawX: pad.primaryPad.xAxis.value,
            rawY: pad.primaryPad.yAxis.value
        )
        let secondary = touchFilter.filter(
            slot: 1,
            rawX: pad.secondaryPad.xAxis.value,
            rawY: pad.secondaryPad.yAxis.value
        )

        let gp = pad.gamepad
        let l3 = gp.leftThumbstickButton?.isPressed ?? false
        let r3 = gp.rightThumbstickButton?.isPressed ?? false
        let create = gp.buttonOptions?.isPressed ?? false
        let options = gp.buttonMenu.isPressed

        let sample = TouchSample(
            timestamp: ProcessInfo.processInfo.systemUptime,
            primary: primary,
            secondary: secondary,
            isPadButtonPressed: pad.padButton.isPressed,
            isThreeFingerModifierHeld: isModifierPressed(threeFingerModifier, on: gp),
            isFourFingerModifierHeld: isModifierPressed(fourFingerModifier, on: gp),
            isAppSwitcherModifierHeld: isModifierPressed(appSwitcherModifier, on: gp),
            isAbsoluteModeToggleComboPressed: l3 && r3,
            isPauseToggleComboPressed: create && options
        )

        onSample?(sample)
    }

    private func isModifierPressed(_ modifier: ModifierButton, on gamepad: GCExtendedGamepad) -> Bool {
        switch modifier {
        case .l1: return gamepad.leftShoulder.isPressed
        case .r1: return gamepad.rightShoulder.isPressed
        case .l1AndR1: return gamepad.leftShoulder.isPressed && gamepad.rightShoulder.isPressed
        case .l2: return gamepad.leftTrigger.value > 0.35
        case .r2: return gamepad.rightTrigger.value > 0.35
        case .l3: return gamepad.leftThumbstickButton?.isPressed ?? false
        case .r3: return gamepad.rightThumbstickButton?.isPressed ?? false
        case .create: return gamepad.buttonOptions?.isPressed ?? false
        case .options: return gamepad.buttonMenu.isPressed
        case .none: return false
        }
    }
}
#endif
