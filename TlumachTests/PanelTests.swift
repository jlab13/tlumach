import AppKit
import Carbon.HIToolbox
import Testing
@testable import Tlumach

@Suite("Global hotkey")
struct GlobalHotkeyTests {
    @Test func convertsModifiersToCarbonMask() {
        #expect(GlobalHotkey.carbonModifiers(from: []) == 0)
        #expect(GlobalHotkey.carbonModifiers(from: [.option, .command]) == UInt32(optionKey | cmdKey))
        #expect(
            GlobalHotkey.carbonModifiers(from: [.control, .shift, .function])
                == UInt32(controlKey | shiftKey)
        )
    }
}

@MainActor
@Suite("Translate panel")
struct TranslatePanelTests {
    @Test func floatsOverEverySpaceWithoutActivatingTheApp() {
        let panel = TranslatePanel()
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.hidesOnDeactivate)
    }

    @Test func resetClearsBothPanes() {
        let controller = TranslateViewController()
        _ = controller.view
        controller.sourceTextView.string = "hello"
        controller.targetTextView.string = "привіт"
        controller.reset()
        #expect(controller.sourceTextView.string.isEmpty)
        #expect(controller.targetTextView.string.isEmpty)
    }
}

@MainActor
@Suite("Panel controller")
struct PanelControllerTests {
    @Test func panesTradePlacesOnlyForACurrentRealTranslation() {
        let last = (source: "hello", result: "привіт")
        #expect(PanelController.canExchangePanes(source: "hello", result: "привіт", last: last))
        // Nothing translated yet, or the source changed since (pause not over).
        #expect(!PanelController.canExchangePanes(source: "hello", result: "привіт", last: nil))
        #expect(!PanelController.canExchangePanes(source: "hello!", result: "привіт", last: last))
        // The engine handed the text back unchanged: it was in the target language.
        let echo = (source: "привіт ", result: "привіт")
        #expect(!PanelController.canExchangePanes(source: "привіт ", result: "привіт", last: echo))
        let empty = (source: "hello", result: " ")
        #expect(!PanelController.canExchangePanes(source: "hello", result: " ", last: empty))
    }

    private func keyEvent(_ characters: String, keyCode: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        )!
    }

    @Test func latinKeyReadsTypedLetterOrUSPosition() {
        #expect(PanelController.latinKey(for: keyEvent("v", keyCode: 9)) == "v")
        #expect(PanelController.latinKey(for: keyEvent("V", keyCode: 9)) == "v")
        // A layout that types Cyrillic even with ⌘ held falls back to the key position.
        #expect(PanelController.latinKey(for: keyEvent("м", keyCode: 9)) == "v")
        #expect(PanelController.latinKey(for: keyEvent("с", keyCode: 8)) == "c")
        #expect(PanelController.latinKey(for: keyEvent("1", keyCode: 18)) == nil)
    }
}
