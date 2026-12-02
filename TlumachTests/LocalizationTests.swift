import Foundation
import Testing
@testable import Tlumach

@Suite("Localization")
struct LocalizationTests {
    /// Tlumach/Resources, found from this file's location in the repo.
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Tlumach/Resources")

    @Test(arguments: ["Localizable.xcstrings", "InfoPlist.xcstrings"])
    func everyStringHasAUkrainianTranslation(catalog: String) throws {
        let data = try Data(contentsOf: Self.resources.appendingPathComponent(catalog))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["sourceLanguage"] as? String == "en")
        let strings = try #require(json["strings"] as? [String: [String: Any]])
        #expect(!strings.isEmpty)
        for (key, entry) in strings {
            let uk = (entry["localizations"] as? [String: Any])?["uk"] as? [String: Any]
            let unit = uk?["stringUnit"] as? [String: Any]
            #expect(unit?["state"] as? String == "translated", "\(key) is not translated")
            #expect((unit?["value"] as? String)?.isEmpty == false, "\(key) has an empty translation")
        }
    }

    @Test func appDeclaresEnglishAndUkrainian() {
        let declared = Bundle.main.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String]
        #expect(declared == ["en", "uk"])
        #expect(Bundle.main.developmentLocalization == "en")
    }
}
