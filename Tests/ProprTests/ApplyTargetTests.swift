import AppKit
import Testing

@testable import Propr

struct ApplyTargetTests {
    @MainActor
    @Test("An app without a focused AX element keeps its captured source PID")
    func missingElementKeepsCapturedPID() {
        let controller = FloatingBarController()
        controller.applyTargetElement = nil
        controller.applyTargetPID = 42_424
        controller.applyStrategy = .direct

        let target = controller.capturedTargetForApply()

        #expect(target.writer == nil)
        #expect(target.pid == 42_424)
        #expect(target.strategy == .clipboardPaste)
    }

    @MainActor
    @Test("A text view inside Propr is written directly, whatever the AX strategy")
    func localTargetWritesDirectly() {
        let controller = FloatingBarController()
        controller.applyStrategy = .clipboardPaste
        controller.localApplyTarget = LocalTextWriter(textView: NSTextView())

        let target = controller.capturedTargetForApply()

        #expect(target.writer is LocalTextWriter)
        #expect(target.strategy == .direct)
    }
}
