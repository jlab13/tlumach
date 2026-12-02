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
        #expect(panel.standardWindowButton(.closeButton)?.isHidden == false)
        #expect(panel.standardWindowButton(.miniaturizeButton)?.isHidden == true)
        #expect(panel.standardWindowButton(.zoomButton)?.isHidden == true)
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

}

@MainActor
@Suite("Panel key map")
struct PanelCommandTests {
    private func key(
        _ characters: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> PanelCommand? {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        )!
        return PanelCommand(event: event)
    }

    @Test func panelShortcuts() {
        #expect(key("\u{1b}", 53, []) == .escape)
        #expect(key("\r", 36) == .translateNow)
        #expect(key("s", 1) == .swap)
        #expect(key("l", 37) == .pickSource)
        #expect(key("L", 37, [.command, .shift]) == .pickTarget)
        #expect(key("1", 18) == .focusSource)
        #expect(key("2", 19) == .focusTarget)
        #expect(key("C", 8, [.command, .shift]) == .copyTranslation)
        #expect(key("V", 9, [.command, .shift]) == .translateClipboard)
        #expect(key("X", 7, [.command, .shift]) == .clear)
        #expect(key("p", 35) == .toggleAutoTranslate)
        #expect(key("e", 14) == .switchEngine)
        #expect(key("\t", 48, []) == .nextPane)
        #expect(key("\t", 48, .shift) == .nextPane)
        #expect(key("", 122, []) == .help)
        #expect(key("/", 44) == .help)
    }

    @Test func editShortcuts() {
        #expect(key("v", 9) == .edit(#selector(NSText.paste(_:))))
        #expect(key("c", 8) == .edit(#selector(NSText.copy(_:))))
        #expect(key("a", 0) == .edit(#selector(NSText.selectAll(_:))))
        #expect(key("z", 6) == .edit(Selector(("undo:"))))
        #expect(key("Z", 6, [.command, .shift]) == .edit(Selector(("redo:"))))
    }

    @Test func typingIsNotACommand() {
        #expect(key("a", 0, []) == nil)
        #expect(key("\u{1b}", 53, .shift) == nil)
        #expect(key("q", 12) == nil)
        #expect(key("s", 1, [.command, .option]) == nil)
    }

    @Test func cyrillicLayoutFallsBackToKeyPosition() {
        #expect(key("м", 9) == .edit(#selector(NSText.paste(_:))))
        #expect(key("і", 1) == .swap)
        #expect(key("Д", 37, [.command, .shift]) == .pickTarget)
        #expect(PanelCommand.latinKey(for: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, characters: "1",
            charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18
        )!) == nil)
    }
}

@MainActor
@Suite("Language picker")
struct LanguagePickerTests {
    @Test func targetSideHasNoAutoAndPreselectsCurrent() {
        let picker = LanguagePickerView()
        picker.present(side: .target, source: "auto", target: "uk")
        #expect(!picker.results.contains { $0.code == "auto" })
        #expect(picker.selectedLanguage?.code == "uk")

        picker.toggleSide()
        #expect(picker.side == .source)
        #expect(picker.results.first?.code == "auto")
        #expect(picker.selectedLanguage?.code == "auto")
    }

    @Test func filterSelectsBestMatchAndAppliesIt() {
        let picker = LanguagePickerView()
        var picked: (PickerSide, String)?
        picker.onPick = { picked = ($0, $1) }
        picker.present(side: .target, source: "auto", target: "uk")

        picker.filterField.stringValue = "de"
        picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(picker.selectedLanguage?.code == "de")

        picker.moveSelection(by: 1)
        picker.moveSelection(by: -5) // clamps at the top
        #expect(picker.selectedLanguage?.code == "de")

        picker.apply()
        #expect(picked?.0 == .target)
        #expect(picked?.1 == "de")
    }
}

@MainActor
@Suite("Engine menu")
struct EngineMenuTests {
    private func titles(_ controller: TranslateViewController) -> [String] {
        controller.enginePopup.itemArray.filter { !$0.isSeparatorItem }.map(\.title)
    }

    @Test func deepLAsksForAKeyUntilThereIsOne() {
        let controller = TranslateViewController()
        _ = controller.view
        controller.updateEngineMenu(selected: .google, hasDeepLKey: false, usage: nil)
        #expect(titles(controller).prefix(4) == ["Google", "DeepL…", "Apple", "MyMemory"])
        #expect(controller.chosenEngine == .google)
        #expect(controller.enginePopup.lastItem?.tag == TranslateViewController.deepLKeyItemTag)
    }

    @Test func chosenDeepLShowsTheMonthsUsage() {
        let controller = TranslateViewController()
        _ = controller.view
        controller.updateEngineMenu(selected: .deepl, hasDeepLKey: true, usage: DeepLUsage(used: 12_000, limit: 500_000))
        #expect(controller.chosenEngine == .deepl)
        #expect(controller.enginePopup.titleOfSelectedItem == "DeepL · 12k / 500k")

        controller.updateEngineMenu(selected: .google, hasDeepLKey: true, usage: DeepLUsage(used: 12_000, limit: 500_000))
        #expect(titles(controller).prefix(2) == ["Google", "DeepL"])
    }
}
