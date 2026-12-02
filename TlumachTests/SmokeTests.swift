import Testing
import Foundation

@Suite("Smoke")
struct SmokeTests {
    @Test func bundleIsAgentApp() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(Bundle.main.bundleIdentifier == "com.jlab13.tlumach")
        #expect(info["LSUIElement"] as? Bool == true)
    }
}
