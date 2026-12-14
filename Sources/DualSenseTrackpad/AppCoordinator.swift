#if os(macOS)
import AppKit
import Combine
import Foundation
import os
import TrackpadCore

/// Top-level coordinator wiring `ControllerManager` -> `TrackpadEngine` -> `EventInjector`
/// alongside settings persistence, Accessibility checks, and a 120Hz momentum/timer tick.
@MainActor
public final class AppCoordinator: ObservableObject {
    public let settingsStore: SettingsStore
    public let accessibility: AccessibilityManager
    public let controllerManager: ControllerManager

    private let systemScroll: SystemScrollPreferences
    private let engine: TrackpadEngine
    private let injector: EventInjector

    private var tickTimer: DispatchSourceTimer?
    private var cancellables: Set<AnyCancellable> = []
    private var terminateObserver: NSObjectProtocol?

    public init() {
        let store = SettingsStore()
        let access = AccessibilityManager()
        let sysScroll = SystemScrollPreferences()
        let controller = ControllerManager()

        self.settingsStore = store
        self.accessibility = access
        self.systemScroll = sysScroll
        self.controllerManager = controller
        self.engine = TrackpadEngine(
            settings: store.settings,
            systemNaturalScrolling: sysScroll.isNaturalScrollingEnabled
        )
        self.injector = EventInjector()

        controller.threeFingerModifier = store.settings.threeFingerModifier
        controller.fourFingerModifier = store.settings.fourFingerModifier
        controller.appSwitcherModifier = store.settings.appSwitcherModifier

        store.onChange = { [weak self] newSettings in
            guard let self else { return }
            let wasPaused = self.engine.settings.isPaused
            self.engine.settings = newSettings
            self.controllerManager.threeFingerModifier = newSettings.threeFingerModifier
            self.controllerManager.fourFingerModifier = newSettings.fourFingerModifier
            self.controllerManager.appSwitcherModifier = newSettings.appSwitcherModifier
            if newSettings.isPaused && !wasPaused {
                self.dispatchActions(self.engine.reset())
            }
            self.objectWillChange.send()
        }

        sysScroll.onChange = { [weak self] isNatural in
            self?.engine.systemNaturalScrolling = isNatural
        }

        controller.onSample = { [weak self] sample in
            self?.handleSample(sample)
        }

        controller.onDisconnect = { [weak self] in
            guard let self else { return }
            self.dispatchActions(self.engine.reset())
            self.injector.releaseAllHeldInputs()
        }

        // Forward nested ObservableObject updates so MenuBarExtra icon updates live.
        controller.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        access.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.shutdown()
            }
        }

        controller.start()
        startTickTimer()

        if !access.isTrusted {
            access.requestPermissionPrompt()
        }
    }

    public var menuBarIconName: String {
        if !accessibility.isTrusted {
            return "exclamationmark.triangle"
        }
        if settingsStore.settings.isPaused {
            return "pause.circle"
        }
        if controllerManager.isConnected {
            return "gamecontroller.fill"
        }
        return "gamecontroller"
    }

    public func togglePaused() {
        settingsStore.settings.isPaused.toggle()
    }

    public func toggleAbsoluteMode() {
        settingsStore.settings.absoluteMode.toggle()
    }

    private func handleSample(_ sample: TouchSample) {
        guard accessibility.isTrusted else { return }
        let actions = engine.process(sample)
        dispatchActions(actions)
    }

    private func handleTick() {
        guard accessibility.isTrusted, controllerManager.isConnected else { return }
        let actions = engine.tick(timestamp: ProcessInfo.processInfo.systemUptime)
        if !actions.isEmpty {
            dispatchActions(actions)
        }
    }

    private func dispatchActions(_ actions: [TrackpadAction]) {
        let currentSettings = engine.settings
        let sysNatural = systemScroll.isNaturalScrollingEnabled

        for action in actions {
            switch action {
            case let .absoluteModeToggled(enabled):
                AppLog.gesture.info("Absolute mode toggled via L3+R3 hold: enabled=\(enabled, privacy: .public)")
                if settingsStore.settings.absoluteMode != enabled {
                    settingsStore.settings.absoluteMode = enabled
                }
            case let .pauseToggled(paused):
                AppLog.gesture.info("Trackpad pause toggled: paused=\(paused, privacy: .public)")
                if settingsStore.settings.isPaused != paused {
                    settingsStore.settings.isPaused = paused
                }
            default:
                injector.perform(action, settings: currentSettings, systemNaturalScrolling: sysNatural)
            }
        }
    }

    private func startTickTimer() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // 120Hz frame tick for smooth inertial scroll coasting and crisp tap timeouts.
        timer.schedule(deadline: .now(), repeating: .microseconds(8333), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        timer.resume()
        tickTimer = timer
    }

    private func shutdown() {
        tickTimer?.cancel()
        tickTimer = nil
        controllerManager.stop()
        accessibility.stop()
        systemScroll.stop()
        dispatchActions(engine.reset())
        injector.releaseAllHeldInputs()
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
            self.terminateObserver = nil
        }
    }
}
#endif
