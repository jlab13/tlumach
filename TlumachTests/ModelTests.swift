import Foundation
import Testing
@testable import Tlumach

@Suite("Language table")
struct LanguageTests {
    @Test func codesAreUniqueAndAutoComesFirst() {
        #expect(Set(Language.all.map(\.code)).count == Language.all.count)
        #expect(Language.all.first?.code == Language.autoCode)
    }

    @Test func chipAndSubtitle() {
        #expect(Language.byCode("zh-CN")?.chip == "ZH-CN")
        #expect(Language.byCode("en")?.subtitle == "en")
        #expect(Language.byCode("uk")?.subtitle == "Українська")
    }

    @Test func searchPutsCodePrefixFirst() {
        let codes = Language.search("e").map(\.code)
        #expect(codes.prefix(5) == ["en", "es", "el", "et", "eo"])
        #expect(codes.contains("de")) // "German" has no "e" prefix but its name matches
    }

    @Test func searchMatchesNativeNamesAndIgnoresCase() {
        #expect(Language.search("УКР").map(\.code) == ["uk"])
        #expect(Language.search("  ").count == Language.all.count)
        #expect(Language.search("xyzzy").isEmpty)
    }

    @Test(arguments: [
        ("uk-UA", "uk"),
        ("en_US", "en"),
        ("en-US.UTF-8", "en"),
        ("sr-Latn-RS", "sr"),
        ("sr_RS@latin", "sr"),
        ("zh-Hans-CN", "zh-CN"),
        ("zh-Hant-TW", "zh-TW"),
        ("zh-HK", "zh-TW"),
        ("zh", "zh-CN"),
        ("nb-NO", "no"),
        ("iw", "he"),
        ("fil-PH", "tl"),
    ])
    func localeIdentifierMapsToTableCode(identifier: String, code: String) {
        #expect(Language.code(forLocaleIdentifier: identifier) == code)
    }

    @Test func localeWithoutLanguageHasNoCode() {
        #expect(Language.code(forLocaleIdentifier: "") == nil)
        #expect(Language.code(forLocaleIdentifier: "C") == nil)
        #expect(Language.code(forLocaleIdentifier: "POSIX") == nil)
    }

    @Test func displayNameFollowsTheUILanguage() {
        let german = Language.byCode("de")!
        #expect(Language.displayName(for: german, uiLanguage: "en") == "German")
        #expect(Language.displayName(for: german, uiLanguage: "uk") == "Німецька")
        let chinese = Language.byCode("zh-TW")!
        #expect(Language.displayName(for: chinese, uiLanguage: "uk").hasPrefix("Китайська"))
    }

    @Test func alternateNeverRepeatsTheLanguage() {
        #expect(Language.alternate(for: "uk", preferred: "uk") == "en")
        #expect(Language.alternate(for: "en", preferred: "de") == "de")
        #expect(Language.alternate(for: "en", preferred: "en") == "uk")
        #expect(!Language.exists("ru"))
    }

    @Test func preferredSkipsUnknownLanguages() {
        #expect(Language.preferred(from: ["haw-US", "uk-UA", "en-US"]) == "uk")
        #expect(Language.preferred(from: ["haw-US"]) == "en")
        #expect(Language.preferred(from: []) == "en")
    }
}

/// A throwaway UserDefaults suite per test.
private struct TempStore {
    let suite = "tlumach.tests.\(UUID().uuidString)"
    var store: SettingsStore { SettingsStore(suiteName: suite) }
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
}

@Suite("Settings store")
struct SettingsStoreTests {
    @Test func returnsFallbackWhenEmpty() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let fallback = Settings.defaults(target: "uk")
        #expect(temp.store.load(fallback: fallback) == fallback)
    }

    @Test func roundTrips() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let settings = Settings(source: "de", target: "uk", autoTranslate: false, engine: .deepl)
        temp.store.save(settings)
        #expect(temp.store.load(fallback: .defaults(target: "en")) == settings)
    }

    @Test func dropsOnlyTheInvalidFields() throws {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let json = #"{"version":1,"source":"klingon","target":"auto","auto":false,"engine":"mymemory"}"#
        temp.defaults.set(Data(json.utf8), forKey: SettingsStore.key)

        let loaded = temp.store.load(fallback: .defaults(target: "uk"))
        #expect(loaded.source == "auto")
        #expect(loaded.target == "uk")
        #expect(loaded.autoTranslate == false)
        #expect(loaded.engine == .mymemory)
    }

    @Test func ignoresGarbage() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        temp.defaults.set(Data("not json".utf8), forKey: SettingsStore.key)
        #expect(temp.store.load(fallback: .defaults(target: "uk")) == .defaults(target: "uk"))
    }
}

@MainActor
@Suite("Panel state")
struct PanelStateTests {
    private func makeState(source: String, target: String, temp: TempStore) -> PanelState {
        temp.store.save(Settings(source: source, target: target, autoTranslate: true, engine: .google))
        return PanelState(store: temp.store)
    }

    @Test func swapTradesAConcretePair() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "de", target: "uk", temp: temp)
        state.swapLanguages()
        #expect(state.settings.source == "uk")
        #expect(state.settings.target == "de")
    }

    @Test func swapFromAutoPinsTheDetectedLanguage() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "uk", temp: temp)
        state.detected = "fr"
        state.swapLanguages()
        #expect(state.settings.source == "uk")
        #expect(state.settings.target == "fr")
        #expect(state.detected == nil)
    }

    @Test func swapFromAutoWithoutDetectionFallsBackToEnglish() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "uk", temp: temp)
        state.swapLanguages()
        #expect(state.settings.source == "uk")
        #expect(state.settings.target == "en")
    }

    @Test func swapUsesTheRetargetedLanguage() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        // Ukrainian text with target UK was translated into English instead.
        let state = makeState(source: "auto", target: "uk", temp: temp)
        state.detected = "uk"
        state.retarget = "en"
        #expect(state.targetChip == "UK → EN")
        state.swapLanguages()
        #expect(state.settings.source == "en")
        #expect(state.settings.target == "uk")
        #expect(state.retarget == nil)
    }

    @Test func swapWhenDetectedEqualsTargetUsesTheAlternate() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "en", temp: temp)
        state.detected = "en"
        state.swapLanguages()
        #expect(state.settings.source == "en")
        #expect(state.settings.target == Language.alternate(for: "en"))
        #expect(state.settings.target != "en")
    }

    @Test func targetCannotBeAuto() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "uk", temp: temp)
        state.setTarget("auto")
        state.setTarget("klingon")
        #expect(state.settings.target == "uk")
    }

    @Test func changesArePersistedAndReported() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "uk", temp: temp)
        var changes = 0
        state.onChange = { changes += 1 }

        state.setTarget("de")
        state.toggleAutoTranslate()
        state.setEngine(.mymemory)
        state.setEngine(.mymemory) // no-op, no report

        #expect(changes == 3)
        let reloaded = temp.store.load(fallback: .defaults(target: "en"))
        #expect(reloaded == Settings(source: "auto", target: "de", autoTranslate: false, engine: .mymemory))
    }

    @Test func sourceChipShowsDetection() {
        let temp = TempStore()
        defer { temp.cleanUp() }
        let state = makeState(source: "auto", target: "uk", temp: temp)
        let auto = Language.byCode("auto")!.chip
        #expect(state.sourceChip == auto)
        state.detected = "en"
        #expect(state.sourceChip == "\(auto) · EN")
    }
}
