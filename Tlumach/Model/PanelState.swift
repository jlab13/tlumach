import Foundation

/// The overlay's language pair, engine and switches. Every change is saved
/// right away and reported through `onChange` so the view can redraw.
@MainActor
final class PanelState {
    private(set) var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings)
            onChange?()
        }
    }

    /// What Auto detected in the last translation (set by the translator).
    var detected: String? {
        didSet { if detected != oldValue { onChange?() } }
    }

    /// The language the result pane really holds when the text already was
    /// in the target language and got translated into the alternate one.
    var retarget: String? {
        didSet { if retarget != oldValue { onChange?() } }
    }

    var onChange: (() -> Void)?

    private let store: SettingsStore

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        settings = store.load()
    }

    var source: Language { Language.byCode(settings.source) ?? Language.all[0] }
    var target: Language { Language.byCode(settings.target) ?? Language.byCode("en")! }

    /// The target chip text: "UK", or "UK → EN" after a retarget.
    var targetChip: String {
        guard let retarget, let language = Language.byCode(retarget) else { return target.chip }
        return "\(target.chip) → \(language.chip)"
    }

    /// The source chip text: "AUTO", or "AUTO · EN" once detection ran.
    var sourceChip: String {
        guard settings.source == Language.autoCode,
              let detected, let language = Language.byCode(detected)
        else { return source.chip }
        return "\(source.chip) · \(language.chip)"
    }

    func setSource(_ code: String) {
        guard Language.exists(code) else { return }
        clearResultInfo()
        settings.source = code
    }

    func setTarget(_ code: String) {
        guard Language.exists(code), code != Language.autoCode else { return }
        clearResultInfo()
        settings.target = code
    }

    func setEngine(_ engine: EngineID) {
        settings.engine = engine
    }

    func toggleAutoTranslate() {
        settings.autoTranslate.toggle()
    }

    func setDoubleCopy(_ enabled: Bool) {
        settings.doubleCopy = enabled
    }

    func setHotkey(_ hotkey: Hotkey) {
        settings.hotkey = hotkey
    }

    /// Trades the pair the panes really hold. With Auto as the source the
    /// detected language gets pinned, since Auto can't be a target.
    func swapLanguages() {
        let from = settings.source
        let to = retarget ?? settings.target
        retarget = nil

        if from == Language.autoCode {
            let detected = detected.flatMap { Language.exists($0) ? $0 : nil } ?? "en"
            settings.source = to
            settings.target = detected == to ? Language.alternate(for: to) : detected
        } else {
            settings.source = to
            settings.target = from == to ? "en" : from
        }
        detected = nil
    }

    /// Forgets what the last translation found out; the panes were cleared
    /// or the pair changed, so it no longer describes them.
    func clearResultInfo() {
        detected = nil
        retarget = nil
    }
}
