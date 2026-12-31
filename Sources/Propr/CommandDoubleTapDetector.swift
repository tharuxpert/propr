import AppKit

/// Recognizes a double tap of a single modifier key on its own.
///
/// A tap is the modifier key going down and back up with nothing else in between:
/// no other modifier, no key, no click. Counting raw "flags are modifier only"
/// events is not enough — releasing Shift out of a chord reports exactly that, and
/// two consecutive shortcuts never change the flags beyond the modifier at all.
@MainActor
final class ModifierDoubleTapDetector {
    /// Longest a single press may be held and still count as a tap.
    static let maximumTapDuration: TimeInterval = 0.35
    /// Longest gap between the two taps' releases.
    static let doubleTapWindow: TimeInterval = 0.45

    private static let modifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]

    let keyCodes: Set<UInt16>
    let modifierFlag: NSEvent.ModifierFlags

    private var pressedAt: TimeInterval?
    private var usedInChord = false
    private var lastTapAt: TimeInterval?

    init(keyCodes: Set<UInt16>, modifierFlag: NSEvent.ModifierFlags) {
        self.keyCodes = keyCodes
        self.modifierFlag = modifierFlag
    }

    static var command: ModifierDoubleTapDetector {
        ModifierDoubleTapDetector(keyCodes: CommandDoubleTapDetector.keyCodes, modifierFlag: .command)
    }

    static var control: ModifierDoubleTapDetector {
        ModifierDoubleTapDetector(keyCodes: ControlDoubleTapDetector.keyCodes, modifierFlag: .control)
    }

    /// Returns true when this event completes a double tap.
    func flagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, at time: TimeInterval) -> Bool {
        let relevantFlags = flags.intersection(Self.modifiers)

        guard keyCodes.contains(keyCode) else {
            interrupt()
            return false
        }

        if relevantFlags.contains(modifierFlag) {
            if pressedAt == nil {
                pressedAt = time
                usedInChord = relevantFlags != [modifierFlag]
            } else {
                // The other matching modifier key joined, or one of two was released.
                usedInChord = true
            }
            return false
        }

        guard let start = pressedAt else { return false }
        pressedAt = nil
        defer { usedInChord = false }

        guard !usedInChord,
            relevantFlags.isEmpty,
            time >= start,
            time - start <= Self.maximumTapDuration
        else {
            lastTapAt = nil
            return false
        }

        if let last = lastTapAt, time - last <= Self.doubleTapWindow {
            lastTapAt = nil
            return true
        }
        lastTapAt = time
        return false
    }

    /// Any key press or click while the modifier is held, or between taps, breaks the sequence.
    func interrupt() {
        if pressedAt != nil { usedInChord = true }
        lastTapAt = nil
    }

    func reset() {
        pressedAt = nil
        usedInChord = false
        lastTapAt = nil
    }
}

/// Recognizes a double tap of Command on its own.
@MainActor
final class CommandDoubleTapDetector {
    /// Left and right Command.
    static let keyCodes: Set<UInt16> = [55, 54]
    /// Longest a single press may be held and still count as a tap.
    static let maximumTapDuration: TimeInterval = ModifierDoubleTapDetector.maximumTapDuration
    /// Longest gap between the two taps' releases.
    static let doubleTapWindow: TimeInterval = ModifierDoubleTapDetector.doubleTapWindow

    private let detector = ModifierDoubleTapDetector(keyCodes: keyCodes, modifierFlag: .command)

    /// Returns true when this event completes a double tap.
    func flagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, at time: TimeInterval) -> Bool {
        detector.flagsChanged(keyCode: keyCode, flags: flags, at: time)
    }

    /// Any key press or click while Command is held, or between taps, breaks the sequence.
    func interrupt() {
        detector.interrupt()
    }

    func reset() {
        detector.reset()
    }
}

/// Recognizes a double tap of Control on its own.
@MainActor
final class ControlDoubleTapDetector {
    /// Left and right Control.
    static let keyCodes: Set<UInt16> = [59, 62]
    /// Longest a single press may be held and still count as a tap.
    static let maximumTapDuration: TimeInterval = ModifierDoubleTapDetector.maximumTapDuration
    /// Longest gap between the two taps' releases.
    static let doubleTapWindow: TimeInterval = ModifierDoubleTapDetector.doubleTapWindow

    private let detector = ModifierDoubleTapDetector(keyCodes: keyCodes, modifierFlag: .control)

    /// Returns true when this event completes a double tap.
    func flagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, at time: TimeInterval) -> Bool {
        detector.flagsChanged(keyCode: keyCode, flags: flags, at: time)
    }

    /// Any key press or click while Control is held, or between taps, breaks the sequence.
    func interrupt() {
        detector.interrupt()
    }

    func reset() {
        detector.reset()
    }
}
