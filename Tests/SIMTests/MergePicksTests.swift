import Testing
import SIMCore

extension Sandboxed {
    /// Merge Chats keeps the suggested chat until the person chooses one, and a chosen
    /// chat stays kept until it's unticked.
    @Suite struct MergePicksTests {
        private let first: (Set<String>) -> String? = { $0.sorted().first }

        @Test func followsTheSuggestionUntilChosen() {
            var p = MergePicks(preselected: ["b", "c"])
            p.suggest(first)
            #expect(p.keep == "b")
            p.toggle("a", suggest: first)
            #expect(p.keep == "a")
            p.choose("c")
            p.toggle("d", suggest: first)
            #expect(p.keep == "c")
            #expect(p.others == ["a", "b", "d"])
        }

        @Test func untickingTheKeptChatSuggestsAgain() {
            var p = MergePicks(preselected: ["a", "b"])
            p.choose("a")
            p.toggle("a", suggest: first)
            #expect(p.keep == "b")
            #expect(!p.ready)
        }

        @Test func searchAlwaysShowsTickedChats() {
            let p = MergePicks(preselected: ["a"])
            #expect(p.shows("a", title: "x", name: nil, query: "zzz"))
            #expect(p.shows("b", title: "Garden plan", name: nil, query: " garden "))
            #expect(p.shows("b", title: "x", name: "ScriptGoblin", query: "goblin"))
            #expect(!p.shows("b", title: "x", name: nil, query: "goblin"))
        }

        @Test func buttonTitleCountsTheMergedChats() {
            var p = MergePicks(preselected: ["a"])
            #expect(p.buttonTitle(keptName: "A") == "Merge")
            p.toggle("b", suggest: first)
            p.toggle("c", suggest: first)
            #expect(p.buttonTitle(keptName: nil) == "Merge 2 into …")
        }
    }
}
