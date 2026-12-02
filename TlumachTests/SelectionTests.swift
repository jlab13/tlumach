import AppKit
import Testing
@testable import Tlumach

@Suite("Double copy detector")
struct DoubleCopyDetectorTests {
    /// Feeds presses at `times`; returns which of them completed a pair.
    private func pairs(_ times: [TimeInterval], resetAfterFirst: Bool = false) -> [Bool] {
        var detector = DoubleCopyDetector(interval: 0.4)
        return times.enumerated().map { index, time in
            let paired = detector.register(at: time)
            if resetAfterFirst && index == 0 { detector.reset() }
            return paired
        }
    }

    @Test func twoQuickPressesMakeAPair() {
        #expect(pairs([10.0, 10.3]) == [false, true])
    }

    @Test func slowPressesDoNot() {
        // The slow one starts a new pair.
        #expect(pairs([10.0, 10.5, 10.7]) == [false, false, true])
    }

    @Test func aThirdPressStartsOver() {
        #expect(pairs([1.0, 1.1, 1.2]) == [false, true, false])
    }

    @Test func otherKeysBreakThePair() {
        #expect(pairs([1.0, 1.1], resetAfterFirst: true) == [false, false])
    }

    private func event(_ characters: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags, repeat isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: keyCode
        )!
    }

    @Test func recognizesOnlyABareCommandC() {
        #expect(DoubleCopyDetector.isCopy(event("c", 8, .command)))
        #expect(DoubleCopyDetector.isCopy(event("с", 8, .command))) // Cyrillic layout
        #expect(!DoubleCopyDetector.isCopy(event("c", 8, [.command, .option])))
        #expect(!DoubleCopyDetector.isCopy(event("c", 8, [])))
        #expect(!DoubleCopyDetector.isCopy(event("v", 9, .command)))
        #expect(!DoubleCopyDetector.isCopy(event("c", 8, .command, repeat: true)))
    }
}

@MainActor
@Suite("Selection reader")
struct SelectionReaderTests {
    /// A private pasteboard, so the tests never touch the real clipboard.
    private func makePasteboard(holding text: String?) -> NSPasteboard {
        let board = NSPasteboard(name: .init("tlumach.tests.\(UUID().uuidString)"))
        board.clearContents()
        if let text { board.setString(text, forType: .string) }
        return board
    }

    @Test func usesTheAccessibilitySelection() async {
        var copies = 0
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .text("hello") },
            sendCopy: { copies += 1 }
        )
        #expect(await reader.selectedText() == "hello")
        #expect(copies == 0)
    }

    @Test func nothingWithoutPermission() async {
        let reader = SelectionReader(isTrusted: { false }, focusedSelection: { .text("x") })
        #expect(await reader.selectedText() == nil)
    }

    @Test func noSelectionDoesNotSendCopy() async {
        var copies = 0
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .none },
            sendCopy: { copies += 1 }
        )
        #expect(await reader.selectedText() == nil)
        #expect(copies == 0)
    }

    @Test func fallsBackToCopyAndRestoresTheClipboard() async {
        let board = makePasteboard(holding: "old clipboard")
        board.setData(Data([1, 2, 3]), forType: .init("com.example.custom"))
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .unavailable },
            sendCopy: {
                board.clearContents()
                board.setString("selected in Electron", forType: .string)
            },
            isCopyEnabled: { nil },
            pasteboard: board
        )
        #expect(await reader.selectedText() == "selected in Electron")
        #expect(board.string(forType: .string) == "old clipboard")
        #expect(board.data(forType: .init("com.example.custom")) == Data([1, 2, 3]))
    }

    @Test func disabledCopyItemSkipsTheKeystroke() async {
        var copies = 0
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .unavailable },
            sendCopy: { copies += 1 },
            isCopyEnabled: { false }
        )
        #expect(await reader.selectedText() == nil)
        #expect(copies == 0)
    }

    @Test func unreadableMenuStillFallsBack() async {
        let board = makePasteboard(holding: "old")
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .unavailable },
            sendCopy: { board.clearContents(); board.setString("picked", forType: .string) },
            isCopyEnabled: { nil },
            pasteboard: board
        )
        #expect(await reader.selectedText() == "picked")
    }

    @Test func copyThatNeverLandsGivesNothing() async {
        let board = makePasteboard(holding: "old clipboard")
        let reader = SelectionReader(
            isTrusted: { true },
            focusedSelection: { .unavailable },
            sendCopy: {},
            isCopyEnabled: { true },
            pasteboard: board,
            copyTimeout: .milliseconds(50)
        )
        #expect(await reader.selectedText() == nil)
        #expect(board.string(forType: .string) == "old clipboard")
    }
}

@Suite("Settings: double copy")
struct DoubleCopySettingTests {
    @Test func defaultsOnAndRoundTrips() {
        let suite = "tlumach.tests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suiteName: suite)
        #expect(store.load(fallback: .defaults(target: "uk")).doubleCopy)
        var settings = Settings.defaults(target: "uk")
        settings.doubleCopy = false
        store.save(settings)
        #expect(store.load(fallback: .defaults(target: "uk")).doubleCopy == false)
    }
}
