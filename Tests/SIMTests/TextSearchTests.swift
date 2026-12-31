import Testing
import SIMCore

extension Sandboxed {
    /// Find in Chat's matching.
    @Suite struct TextSearchTests {
        @Test func searchIgnoresCaseAndAccents() {
            let text = "Café menu: CAFE prices"
            #expect(TextSearch.ranges(of: "cafe", in: text).map { String(text[$0]) } == ["Café", "CAFE"])
            #expect(TextSearch.contains("MENU", in: text))
            #expect(!TextSearch.contains("", in: text))
        }
    }
}
