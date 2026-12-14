import Foundation
import XCTest
@testable import TrackpadCore

final class SettingsAndEdgeCasesTests: XCTestCase {
    func testAbsoluteModeDefaultsToRelativeAndRequiresOneSecondHold() {
        let engine = TrackpadEngine()
        XCTAssertFalse(engine.settings.absoluteMode, "Default cursor mode must be relative (non-absolute)")

        // Accidental brief press (0.4s) must NOT toggle absolute mode.
        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.00, isAbsoluteModeToggleComboPressed: true)).isEmpty)
        XCTAssertTrue(engine.tick(timestamp: 0.40).isEmpty)
        XCTAssertTrue(engine.process(TouchSample(timestamp: 0.45, isAbsoluteModeToggleComboPressed: false)).isEmpty)
        XCTAssertFalse(engine.settings.absoluteMode)

        // Deliberate 1.0s hold (even without touching the pad -> fired via tick) toggles on.
        XCTAssertTrue(engine.process(TouchSample(timestamp: 1.00, isAbsoluteModeToggleComboPressed: true)).isEmpty)
        XCTAssertTrue(engine.tick(timestamp: 1.90).isEmpty)
        let toggledOn = engine.tick(timestamp: 2.00)
        XCTAssertEqual(toggledOn, [.absoluteModeToggled(enabled: true)])
        XCTAssertTrue(engine.settings.absoluteMode)

        // Continuing to hold must not re-toggle.
        XCTAssertTrue(engine.tick(timestamp: 3.50).isEmpty)
        XCTAssertTrue(engine.process(TouchSample(timestamp: 3.60, isAbsoluteModeToggleComboPressed: true)).isEmpty)
        XCTAssertTrue(engine.settings.absoluteMode)

        // Release and hold for another 1.0s -> toggles back off.
        _ = engine.process(TouchSample(timestamp: 4.00, isAbsoluteModeToggleComboPressed: false))
        _ = engine.process(TouchSample(timestamp: 4.10, isAbsoluteModeToggleComboPressed: true))
        let toggledOff = engine.tick(timestamp: 5.10)
        XCTAssertEqual(toggledOff, [.absoluteModeToggled(enabled: false)])
        XCTAssertFalse(engine.settings.absoluteMode)
    }

    func testPauseToggleSuppressesInputAndCleansUpActiveDrag() {
        let engine = TrackpadEngine()
        // Start physical click-drag.
        let down = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.5, y: 0.5),
            isPadButtonPressed: true
        ))
        XCTAssertEqual(down, [.leftMouseDown(clickCount: 1)])

        // Trigger pause combo mid-drag -> must emit leftMouseUp AND pauseToggled(true).
        let paused = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.5, y: 0.5),
            isPadButtonPressed: true,
            isPauseToggleComboPressed: true
        ))
        XCTAssertEqual(paused, [.leftMouseUp(clickCount: 1), .pauseToggled(paused: true)])

        // While paused, movement produces nothing.
        let ignored = engine.process(TouchSample(
            timestamp: 0.04,
            primary: TouchPoint(slot: 0, x: 0.8, y: 0.8),
            isPauseToggleComboPressed: false
        ))
        XCTAssertTrue(ignored.isEmpty)

        // Unpause combo works even while paused.
        let unpaused = engine.process(TouchSample(timestamp: 0.06, isPauseToggleComboPressed: true))
        XCTAssertEqual(unpaused, [.pauseToggled(paused: false)])
        XCTAssertFalse(engine.settings.isPaused)
    }

    func testResetCleanlyClosesOpenStatefulGestures() {
        // 1. Mid-pinch reset
        let pinchEngine = TrackpadEngine()
        _ = pinchEngine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.42, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.58, y: 0.5)
        ))
        _ = pinchEngine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.25, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.75, y: 0.5)
        ))
        XCTAssertEqual(pinchEngine.reset(), [.pinchZoom(magnificationDelta: 0, phase: .ended)])

        // 2. Mid-dock-swipe reset
        let dockEngine = TrackpadEngine()
        _ = dockEngine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.8),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.8),
            isThreeFingerModifierHeld: true
        ))
        _ = dockEngine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.4),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.4),
            isThreeFingerModifierHeld: true
        ))
        let dockReset = dockEngine.reset()
        if case let .dockSwipe(axis, _, _, phase, committed) = dockReset.first {
            XCTAssertEqual(axis, .vertical)
            XCTAssertEqual(phase, .cancelled)
            XCTAssertNil(committed)
        } else {
            XCTFail("Expected cancelled dockSwipe on reset")
        }

        // 3. Mid-App-Switcher reset
        let switcherEngine = TrackpadEngine()
        _ = switcherEngine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.2, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.3, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        _ = switcherEngine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.35, y: 0.5),
            secondary: TouchPoint(slot: 1, x: 0.45, y: 0.5),
            isAppSwitcherModifierHeld: true
        ))
        XCTAssertEqual(switcherEngine.reset(), [.appSwitcherCancel])
    }

    func testSettingsCodableRoundTrip() throws {
        var original = TrackpadSettings.default
        original.sensitivity = 1.65
        original.acceleration = 0.75
        original.scrollSpeed = 1.3
        original.momentumEnabled = false
        original.tapToClickEnabled = false
        original.absoluteMode = true
        original.threeFingerModifier = .l2
        original.appSwitcherModifier = .r2
        original.threeFingerHorizontalMode = .appSwitcher
        original.twoFingerSwipeMode = .navigationSwipeEvent
        original.gestureBackend = .fluidPrivateEvents
        original.naturalScrollingMode = .alwaysOff

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TrackpadSettings.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.gestureBackend, .fluidPrivateEvents,
                       "Explicit schema v2 opt-in to experimental fluid backend must be preserved")
    }

    func testDefaultBackendIsDeterministicAndMigratesLegacyV1Settings() throws {
        // Fresh installs default to the deterministic public-API backend.
        XCTAssertEqual(TrackpadSettings.default.gestureBackend, .keyboardShortcuts)
        XCTAssertEqual(TrackpadSettings.default.settingsSchemaVersion, TrackpadSettings.currentSchemaVersion)

        // Legacy v1 JSON saved before schema versioning had gestureBackend = fluidPrivateEvents.
        let legacyV1JSON = """
        {
            "sensitivity": 1.25,
            "gestureBackend": "fluidPrivateEvents"
        }
        """.data(using: .utf8)!

        let migrated = try JSONDecoder().decode(TrackpadSettings.self, from: legacyV1JSON)
        XCTAssertEqual(migrated.sensitivity, 1.25, accuracy: 0.0001)
        XCTAssertEqual(migrated.gestureBackend, .keyboardShortcuts,
                       "Existing v1 installs must migrate off the unverified fluid default")
        XCTAssertEqual(migrated.settingsSchemaVersion, 2)
    }

    func testSettlingAfterMultiTouchPreventsSpuriousCursorDriftAndTap() {
        let engine = TrackpadEngine()
        // Scroll with 2 fingers
        _ = engine.process(TouchSample(
            timestamp: 0.00,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.4),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.4)
        ))
        _ = engine.process(TouchSample(
            timestamp: 0.02,
            primary: TouchPoint(slot: 0, x: 0.4, y: 0.6),
            secondary: TouchPoint(slot: 1, x: 0.6, y: 0.6)
        ))
        // Lift secondary finger slightly earlier than primary finger (staggered lift)
        let lift1 = engine.process(TouchSample(
            timestamp: 0.04,
            primary: TouchPoint(slot: 0, x: 0.405, y: 0.61)
        ))
        XCTAssertEqual(lift1, [.scroll(deltaX: 0, deltaY: 0, phase: .ended, momentumPhase: .none)])

        // Remaining finger wobbles slightly 15ms later then lifts -> must NOT move cursor or fire click!
        let wobble = engine.process(TouchSample(
            timestamp: 0.055,
            primary: TouchPoint(slot: 0, x: 0.41, y: 0.62)
        ))
        XCTAssertTrue(wobble.isEmpty)

        let lift2 = engine.process(TouchSample(timestamp: 0.07))
        XCTAssertTrue(lift2.isEmpty)
        // Settling must not emit spurious clicks or cursor moves (momentum scroll events are expected).
        let afterTick = engine.tick(timestamp: 0.40)
        XCTAssertFalse(afterTick.contains {
            if case .leftClick = $0 { return true }
            if case .moveCursorRelative = $0 { return true }
            return false
        })
    }

    func testArrowKeyShortcutFlagsAndModifierWrapping() {
        let arrowKeys: [UInt16] = [
            MacVirtualKey.upArrow,
            MacVirtualKey.downArrow,
            MacVirtualKey.leftArrow,
            MacVirtualKey.rightArrow,
        ]
        let expectedArrowFlags: MacEventFlags = [.control, .secondaryFn, .numericPad]

        for arrow in arrowKeys {
            // Effective flags must include Control + SecondaryFn + NumericPad so WindowServer SymbolicHotKeys match.
            let effective = KeyStrokeSynthesizer.effectiveFlags(for: arrow, requestedFlags: .control)
            XCTAssertEqual(effective, expectedArrowFlags)

            // Sequence must wrap the arrow keyDown/keyUp with real kVK_Control keyDown before and keyUp after.
            let steps = KeyStrokeSynthesizer.eventSequence(keyCode: arrow, requestedFlags: .control)
            XCTAssertEqual(steps, [
                KeyEventStep(keyCode: MacVirtualKey.control, isKeyDown: true, flags: .control),
                KeyEventStep(keyCode: arrow, isKeyDown: true, flags: expectedArrowFlags),
                KeyEventStep(keyCode: arrow, isKeyDown: false, flags: expectedArrowFlags),
                KeyEventStep(keyCode: MacVirtualKey.control, isKeyDown: false, flags: []),
            ])
        }

        // Function keys (F11 / F4) must include SecondaryFn without NumericPad.
        XCTAssertEqual(
            KeyStrokeSynthesizer.effectiveFlags(for: MacVirtualKey.f11, requestedFlags: []),
            [.secondaryFn]
        )

        // Regular letter shortcuts (e.g. Cmd+L) must NOT add SecondaryFn or NumericPad, and must wrap Cmd.
        let cmdL = KeyStrokeSynthesizer.eventSequence(keyCode: MacVirtualKey.l, requestedFlags: .command)
        XCTAssertEqual(cmdL, [
            KeyEventStep(keyCode: MacVirtualKey.command, isKeyDown: true, flags: .command),
            KeyEventStep(keyCode: MacVirtualKey.l, isKeyDown: true, flags: .command),
            KeyEventStep(keyCode: MacVirtualKey.l, isKeyDown: false, flags: .command),
            KeyEventStep(keyCode: MacVirtualKey.command, isKeyDown: false, flags: []),
        ])

        // App Switcher Tab step with wrapModifiers: false must not synthesize Cmd up/down around Tab.
        let switcherTab = KeyStrokeSynthesizer.eventSequence(
            keyCode: MacVirtualKey.tab,
            requestedFlags: .command,
            wrapModifiers: false
        )
        XCTAssertEqual(switcherTab, [
            KeyEventStep(keyCode: MacVirtualKey.tab, isKeyDown: true, flags: .command),
            KeyEventStep(keyCode: MacVirtualKey.tab, isKeyDown: false, flags: .command),
        ])
    }
}
