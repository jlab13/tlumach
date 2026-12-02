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
