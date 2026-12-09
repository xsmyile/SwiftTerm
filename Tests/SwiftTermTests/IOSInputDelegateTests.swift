#if os(iOS)
import UIKit
import Testing

@testable import SwiftTerm

/// Which edits tell UIKit's input delegate. Text the keyboard inserts itself needs no
/// notification, and each one makes UIKit rebuild the keyboard state on the main thread;
/// edits the keyboard did not ask for, or did not ask for in that form, still need one.
@Suite(.serialized)
@MainActor
struct IOSInputDelegateTests {
    private final class Delegate: TerminalViewDelegate {
        var writes: [[UInt8]] = []
        func send(source: TerminalView, data: ArraySlice<UInt8>) { writes.append(Array(data)) }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    }

    private final class InputDelegate: NSObject, UITextInputDelegate {
        var calls: [String] = []
        func selectionWillChange(_ textInput: UITextInput?) { calls.append("selectionWillChange") }
        func selectionDidChange(_ textInput: UITextInput?) { calls.append("selectionDidChange") }
        func textWillChange(_ textInput: UITextInput?) { calls.append("textWillChange") }
        func textDidChange(_ textInput: UITextInput?) { calls.append("textDidChange") }
        @available(iOS 18.4, *)
        func conversationContext(_ context: UIConversationContext?, didChange textInput: UITextInput?) {}
    }

    private static let fullEdit = ["selectionWillChange", "textWillChange", "textDidChange", "selectionDidChange"]

    private func fixture(screen: String = "$ ") -> (TerminalView, Delegate, InputDelegate) {
        let view = TerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 160))
        let delegate = Delegate()
        let inputDelegate = InputDelegate()
        view.terminalDelegate = delegate
        view.inputDelegate = inputDelegate
        view.feed(text: screen)
        return (view, delegate, inputDelegate)
    }

    @Test func aTypedKeyDoesNotNotify() {
        let (view, delegate, inputDelegate) = fixture()

        view.insertText("l")
        view.insertText("s")

        #expect(inputDelegate.calls.isEmpty)
        #expect(delegate.writes == [Array("l".utf8), Array("s".utf8)])
        #expect(view.textInputStorage == "ls")
        #expect(view.offset(from: view.beginningOfDocument, to: view.selectedTextRange!.start) == 2)
    }

    @Test func aKeyTypedOverASelectionDoesNotNotify() {
        let (view, _, inputDelegate) = fixture()
        view.insertText("hello")
        let start = view.position(from: view.beginningOfDocument, offset: 1)!
        let end = view.position(from: view.beginningOfDocument, offset: 3)!
        view.selectedTextRange = view.textRange(from: start, to: end)
        inputDelegate.calls = []

        view.insertText("X")

        #expect(inputDelegate.calls.isEmpty)
        #expect(view.textInputStorage == "hXlo")
        #expect(view.offset(from: view.beginningOfDocument, to: view.selectedTextRange!.start) == 2)
        #expect(view.selectedTextRange!.isEmpty)
    }

    @Test func committingMarkedTextNotifies() {
        let (view, delegate, inputDelegate) = fixture()
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        inputDelegate.calls = []

        view.unmarkText()

        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(delegate.writes.last == Array("か".utf8))
        #expect(view.markedTextRange == nil)
    }

    @Test func insertingOverMarkedTextNotifies() {
        let (view, delegate, inputDelegate) = fixture()
        view.setMarkedText("かん", selectedRange: NSRange(location: 2, length: 0))
        inputDelegate.calls = []

        view.insertText("漢")

        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(delegate.writes.last == Array("漢".utf8))
        #expect(view.textInputStorage == "漢")
    }

    @Test func markedTextUpdatesStillNotify() {
        let (view, _, inputDelegate) = fixture()

        view.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0))

        #expect(inputDelegate.calls == Self.fullEdit)
    }

    @Test func aRewrittenAutoPeriodNotifies() {
        let (view, delegate, inputDelegate) = fixture()
        view.insertText("a")
        view.insertText(" ")
        inputDelegate.calls = []

        // The keyboard asks for ". " after a space; the buffer gets " " instead.
        view.insertText(". ")

        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(delegate.writes.last == Array(" ".utf8))
    }

    @Test func accessoryTextNotifies() {
        let (view, _, inputDelegate) = fixture()

        view.insertTextFromAccessory("~")

        #expect(inputDelegate.calls == Self.fullEdit)
    }

    @Test func returnResetsTheBufferAndNotifies() {
        let (view, delegate, inputDelegate) = fixture()
        view.insertText("ls")
        inputDelegate.calls = []

        view.insertText("\n")

        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(view.textInputStorage == "")
        #expect(delegate.writes.last == Array("\r".utf8))
    }

    @Test func aKittyKeyboardKeyDoesNotNotify() {
        let (view, delegate, inputDelegate) = fixture(screen: "$ \u{1b}[>1u")
        #expect(!view.withTerminal { $0.keyboardEnhancementFlags }.isEmpty)

        view.insertText("a")

        #expect(inputDelegate.calls.isEmpty)
        #expect(delegate.writes.last == Array("a".utf8))
    }

    @Test func aDictationResultNotifies() {
        final class Phrase: UIDictationPhrase {
            override var text: String { "hello" }
        }
        let (view, delegate, inputDelegate) = fixture()

        view.insertDictationResult([Phrase()])

        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(delegate.writes.last == Array("hello".utf8))
        #expect(!view.insertingDictationResult)
    }

    @Test func typingOverThePlaceholderNotifies() {
        let (view, delegate, inputDelegate) = fixture(screen: "$ ls")
        view.deleteBackward()
        inputDelegate.calls = []

        view.insertText("x")

        // The reset that drops the placeholder; the insertion of "x" is the keyboard's own.
        #expect(inputDelegate.calls == Self.fullEdit)
        #expect(view.textInputStorage == "x")
        #expect(delegate.writes.last == Array("x".utf8))
    }

    @Test func deleteThatSeedsThePlaceholderNotifies() {
        let (view, _, inputDelegate) = fixture(screen: "$ ls")

        view.deleteBackward()

        #expect(view.textInputStorageIsPlaceholder)
        #expect(inputDelegate.calls == Self.fullEdit)
    }
}
#endif
