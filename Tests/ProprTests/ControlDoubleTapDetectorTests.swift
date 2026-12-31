import AppKit
import Testing

@testable import Propr

@MainActor
struct ControlDoubleTapDetectorTests {
    private static let leftControl: UInt16 = 59
    private static let rightControl: UInt16 = 62
    private static let leftCommand: UInt16 = 55
    private static let shift: UInt16 = 56

    private func tap(
        _ detector: ControlDoubleTapDetector,
        keyCode: UInt16 = leftControl,
        at time: TimeInterval,
        duration: TimeInterval = 0.05
    ) -> Bool {
        _ = detector.flagsChanged(keyCode: keyCode, flags: [.control], at: time)
        return detector.flagsChanged(keyCode: keyCode, flags: [], at: time + duration)
    }

    @Test("Two quick left Control taps trigger")
    func leftControlDoubleTap() {
        let detector = ControlDoubleTapDetector()
        #expect(tap(detector, keyCode: Self.leftControl, at: 0) == false)
        #expect(tap(detector, keyCode: Self.leftControl, at: 0.2))
    }

    @Test("Two quick right Control taps trigger")
    func rightControlDoubleTap() {
        let detector = ControlDoubleTapDetector()
        #expect(tap(detector, keyCode: Self.rightControl, at: 0) == false)
        #expect(tap(detector, keyCode: Self.rightControl, at: 0.2))
    }

    @Test("Mixed left and right Control taps trigger")
    func mixedControlDoubleTap() {
        let detector = ControlDoubleTapDetector()
        #expect(tap(detector, keyCode: Self.leftControl, at: 0) == false)
        #expect(tap(detector, keyCode: Self.rightControl, at: 0.2))
    }

    @Test("Control+C via interrupt does not trigger")
    func controlCInterrupted() {
        let detector = ControlDoubleTapDetector()
        for start in [0.0, 0.2] {
            _ = detector.flagsChanged(keyCode: Self.leftControl, flags: [.control], at: start)
            detector.interrupt()
            #expect(detector.flagsChanged(keyCode: Self.leftControl, flags: [], at: start + 0.1) == false)
        }
    }

    @Test("Control+Shift chord does not trigger")
    func controlShiftChord() {
        let detector = ControlDoubleTapDetector()
        #expect(detector.flagsChanged(keyCode: Self.leftControl, flags: [.control], at: 0) == false)
        #expect(detector.flagsChanged(keyCode: Self.shift, flags: [.control, .shift], at: 0.05) == false)
        #expect(detector.flagsChanged(keyCode: Self.shift, flags: [.control], at: 0.15) == false)
        #expect(detector.flagsChanged(keyCode: Self.leftControl, flags: [], at: 0.2) == false)
        #expect(tap(detector, at: 0.3) == false)
    }

    @Test("A press held longer than 0.35s is not a tap")
    func heldTooLong() {
        let detector = ControlDoubleTapDetector()
        _ = tap(detector, at: 0)
        #expect(tap(detector, at: 0.1, duration: 0.4) == false)
    }

    @Test("Taps more than 0.45s apart do not trigger")
    func tooFarApart() {
        let detector = ControlDoubleTapDetector()
        _ = tap(detector, at: 0)
        #expect(tap(detector, at: 0.6) == false)
    }

    @Test("Command key presses do not trigger Control detector")
    func commandDoesNotTrigger() {
        let detector = ControlDoubleTapDetector()
        _ = detector.flagsChanged(keyCode: Self.leftCommand, flags: [.command], at: 0)
        #expect(detector.flagsChanged(keyCode: Self.leftCommand, flags: [], at: 0.05) == false)
        _ = detector.flagsChanged(keyCode: Self.leftCommand, flags: [.command], at: 0.2)
        #expect(detector.flagsChanged(keyCode: Self.leftCommand, flags: [], at: 0.25) == false)
    }
}
