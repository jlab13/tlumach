import AppKit
import Carbon.HIToolbox
import Testing
@testable import Tlumach

@Suite("Hotkey")
struct HotkeyTests {
    @Test func displaysInAppleModifierOrder() {
        #expect(Hotkey.defaultOpen.displayString == "⌥⌘K")
        let all = Hotkey(keyCode: UInt16(kVK_ANSI_T), modifiers: [.command, .shift, .option, .control])
        #expect(all.displayString == "⌃⌥⇧⌘T")
        #expect(Hotkey(keyCode: UInt16(kVK_Space), modifiers: [.control]).displayString == "⌃Space")
        #expect(Hotkey(keyCode: UInt16(kVK_F5), modifiers: [.command]).displayString == "⌘F5")
    }

    @Test func needsCommandOptionOrControl() {
        #expect(Hotkey.defaultOpen.isValidGlobal)
        #expect(Hotkey(keyCode: 40, modifiers: [.control]).isValidGlobal)
        #expect(!Hotkey(keyCode: 40, modifiers: [.shift]).isValidGlobal)
        #expect(!Hotkey(keyCode: 40, modifiers: []).isValidGlobal)
    }

    @Test func dropsIrrelevantModifiers() {
        let hotkey = Hotkey(keyCode: 40, modifiers: [.command, .capsLock, .function, .numericPad])
        #expect(hotkey.modifiers == [.command])
    }

    @Test func menuKeyEquivalent() {
        #expect(Hotkey.defaultOpen.menuKeyEquivalent == "k")
        #expect(Hotkey(keyCode: UInt16(kVK_Space), modifiers: [.control]).menuKeyEquivalent == nil)
    }

    @Test func roundTripsThroughSettings() {
        let suite = "tlumach.tests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suiteName: suite)
        #expect(store.load(fallback: .defaults(target: "uk")).hotkey == .defaultOpen)

        var settings = Settings.defaults(target: "uk")
        settings.hotkey = Hotkey(keyCode: UInt16(kVK_ANSI_T), modifiers: [.control, .option])
        store.save(settings)
        #expect(store.load(fallback: .defaults(target: "uk")).hotkey == settings.hotkey)
    }

    @Test func rejectsAStoredShortcutWithoutModifiers() {
        let suite = "tlumach.tests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let json = #"{"hotkeyKey":40,"hotkeyModifiers":0}"#
        UserDefaults(suiteName: suite)!.set(Data(json.utf8), forKey: SettingsStore.key)
        #expect(SettingsStore(suiteName: suite).load(fallback: .defaults(target: "uk")).hotkey == .defaultOpen)
    }
}

@MainActor
@Suite("Shortcut list")
struct ShortcutListTests {
    @Test func showsTheCurrentOpenShortcut() {
        #expect(Shortcuts.all(openShortcut: "⌃⌥T").first?.keys == "⌃⌥T")
        #expect(Shortcuts.all().first?.keys == "⌥⌘K")
    }
}
