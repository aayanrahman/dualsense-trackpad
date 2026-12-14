/// Pure-Swift representation of macOS virtual keycodes, `CGEventFlags` raw bitmasks,
/// and the exact keyDown/keyUp event sequence required for WindowServer SymbolicHotKeys
/// (Mission Control, App Expose, Spaces switching, etc.).
///
/// Kept in `TrackpadCore` (zero Apple framework imports) so arrow-key flags and modifier
/// wrapping are deterministically unit-tested on both macOS and Linux.
public struct MacEventFlags: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let shift       = MacEventFlags(rawValue: 0x0002_0000) // kCGEventFlagMaskShift
    public static let control     = MacEventFlags(rawValue: 0x0004_0000) // kCGEventFlagMaskControl
    public static let alternate   = MacEventFlags(rawValue: 0x0008_0000) // kCGEventFlagMaskAlternate
    public static let command     = MacEventFlags(rawValue: 0x0010_0000) // kCGEventFlagMaskCommand
    public static let numericPad  = MacEventFlags(rawValue: 0x0020_0000) // kCGEventFlagMaskNumericPad
    public static let secondaryFn = MacEventFlags(rawValue: 0x0080_0000) // kCGEventFlagMaskSecondaryFn
}

/// Carbon / HIToolbox virtual keycodes used by DualSenseTrackpad shortcuts.
public enum MacVirtualKey {
    public static let d: UInt16            = 0x02
    public static let r: UInt16            = 0x0F
    public static let equal: UInt16        = 0x18
    public static let minus: UInt16        = 0x1B
    public static let zero: UInt16         = 0x1D
    public static let rightBracket: UInt16 = 0x1E
    public static let leftBracket: UInt16  = 0x21
    public static let l: UInt16            = 0x25
    public static let n: UInt16            = 0x2D
    public static let tab: UInt16          = 0x30
    public static let escape: UInt16       = 0x35

    // Modifier keys
    public static let command: UInt16      = 0x37 // kVK_Command
    public static let shift: UInt16        = 0x38 // kVK_Shift
    public static let option: UInt16       = 0x3A // kVK_Option
    public static let control: UInt16      = 0x3B // kVK_Control

    // Function & navigation keys
    public static let f11: UInt16          = 0x67 // kVK_F11
    public static let f4: UInt16           = 0x76 // kVK_F4
    public static let leftArrow: UInt16    = 0x7B // kVK_LeftArrow
    public static let rightArrow: UInt16   = 0x7C // kVK_RightArrow
    public static let downArrow: UInt16    = 0x7D // kVK_DownArrow
    public static let upArrow: UInt16      = 0x7E // kVK_UpArrow

    public static func isArrowKey(_ keyCode: UInt16) -> Bool {
        keyCode == leftArrow || keyCode == rightArrow || keyCode == downArrow || keyCode == upArrow
    }

    public static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        keyCode == f4 || keyCode == f11
    }
}

/// A single synthetic keyboard event step (`keyDown` or `keyUp`) with its exact flags.
public struct KeyEventStep: Sendable, Equatable {
    public let keyCode: UInt16
    public let isKeyDown: Bool
    public let flags: MacEventFlags

    public init(keyCode: UInt16, isKeyDown: Bool, flags: MacEventFlags) {
        self.keyCode = keyCode
        self.isKeyDown = isKeyDown
        self.flags = flags
    }
}

/// Resolves exact macOS flags and modifier-wrapped key sequences for synthetic shortcuts.
public enum KeyStrokeSynthesizer {
    /// Returns the effective flags for a keystroke.
    /// Real Apple keyboards always set `secondaryFn | numericPad` on arrow keys and `secondaryFn`
    /// on function keys; WindowServer's SymbolicHotKeys require these bits to match `Ctrl+Arrow`.
    public static func effectiveFlags(for keyCode: UInt16, requestedFlags: MacEventFlags) -> MacEventFlags {
        var flags = requestedFlags
        if MacVirtualKey.isArrowKey(keyCode) {
            flags.insert([.secondaryFn, .numericPad])
        } else if MacVirtualKey.isFunctionKey(keyCode) {
            flags.insert(.secondaryFn)
        }
        return flags
    }

    /// Produces the full ordered sequence of keyboard events to inject via `CGEvent`,
    /// wrapping the main key with real modifier `keyDown` / `keyUp` events so WindowServer
    /// global hotkeys match reliably.
    public static func eventSequence(
        keyCode: UInt16,
        requestedFlags: MacEventFlags,
        wrapModifiers: Bool = true
    ) -> [KeyEventStep] {
        let keyFlags = effectiveFlags(for: keyCode, requestedFlags: requestedFlags)
        let modifierKeys: [(flag: MacEventFlags, keyCode: UInt16)] = [
            (.control, MacVirtualKey.control),
            (.alternate, MacVirtualKey.option),
            (.shift, MacVirtualKey.shift),
            (.command, MacVirtualKey.command),
        ]

        var steps: [KeyEventStep] = []
        var activeModFlags: MacEventFlags = []
        var pressedModifiers: [(flag: MacEventFlags, keyCode: UInt16)] = []

        if wrapModifiers {
            for mod in modifierKeys where requestedFlags.contains(mod.flag) {
                activeModFlags.insert(mod.flag)
                pressedModifiers.append(mod)
                steps.append(KeyEventStep(keyCode: mod.keyCode, isKeyDown: true, flags: activeModFlags))
            }
        }

        steps.append(KeyEventStep(keyCode: keyCode, isKeyDown: true, flags: keyFlags))
        steps.append(KeyEventStep(keyCode: keyCode, isKeyDown: false, flags: keyFlags))

        if wrapModifiers {
            for mod in pressedModifiers.reversed() {
                activeModFlags.remove(mod.flag)
                steps.append(KeyEventStep(keyCode: mod.keyCode, isKeyDown: false, flags: activeModFlags))
            }
        }

        return steps
    }
}
