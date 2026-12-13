import Foundation
import SIMCore
import Testing
@testable import SIM

extension Sandboxed {
    /// The shipped icon catalog, search, and per-buddy picks.
    @Suite @MainActor struct BuddyIconTests {
        @Test func catalogShipsWithImages() {
            #expect(!IconCatalog.ids.isEmpty)
            #expect(IconCatalog.ids.allSatisfy { IconCatalog.image($0) != nil })
        }

        @Test func searchMatchesNamesAndIds() {
            #expect(IconCatalog.filter(group: "", query: "lollipop").map(\.id) == ["lollipop"])
            #expect(IconCatalog.filter(group: "", query: "pickup").map(\.id).contains("pickup_truck"))
            #expect(IconCatalog.filter(group: "Food & Drink", query: "").contains { $0.id == "pizza" })
        }

        @Test func backgroundDefaultsToTheBuddysIcon() {
            let sid = "style-test-\(UUID().uuidString)"
            #expect(BuddyIcons.wall(for: sid) == IconCatalog.robot)
            BuddyIcons.set("cat", for: sid)
            #expect(BuddyIcons.wall(for: sid) == "cat")
            BuddyIcons.setWall("", for: sid)
            #expect(BuddyIcons.wall(for: sid) == "")
        }
    }

    /// Picking a buddy icon from a chat's title and screen name.
    @Suite struct IconTopicsTests {
        @Test(arguments: [
            ("Ford F150 work, Gmail drafts TruckHaggler99", ["pickup_truck"]),
            ("TruckHaggler99", ["pickup_truck", "delivery_truck"]),
            ("Mach 1 Cranks But Won't Start", ["automobile", "race_car", "wrench", "mechanic"]),
            ("Plan the spring garden", ["seedling", "potted_plant", "sunflower", "tulip", "house_with_garden"]),
            ("Fix the flaky upload test", ["bug", "test_tube", "wrench", "hammer_and_wrench"]),
            ("Quarterly tax forms TaxMan4Life", ["ledger", "receipt", "money_bag"]),
            ("debugging", ["bug"]),
            ("photography", ["camera"]),
        ])
        func picksAFittingIcon(_ text: String, _ fits: [String]) throws {
            let id = try #require(IconTopics.pick(for: text))
            #expect(fits.contains(id), "\(text) picked \(id)")
        }

        @Test(arguments: ["qwzx blorft", "", "the and of it", "Buddy #3", "12345"])
        func nothingFits(_ text: String) {
            #expect(IconTopics.pick(for: text) == nil)
        }

        @Test(arguments: [
            ("TruckHaggler99", ["truck", "haggler"]),
            ("SIMSitter2000", ["sim", "sitter"]),
            ("xXBashBillXx", ["bash", "bill"]),
            ("ChatWizard_Ghost", ["wizard", "ghost"]),
            ("Mach 1 Cranks But Won't Start", ["mach", "cranks", "start"]),
        ])
        func screenNamesSplitIntoWords(_ text: String, _ words: [String]) {
            #expect(IconTopics.tokens(text) == words)
        }

        @Test(arguments: [("debugging", "debug"), ("puppies", "puppy"), ("trucks", "truck")])
        func wordFormsFindTheirStem(_ word: String, _ stem: String) {
            #expect(IconTopics.stems(word).map(\.stem).contains(stem))
        }

        @Test func avoidsIconsInUseOnlyWhenItsClose() throws {
            let first = try #require(IconTopics.pick(for: "truck"))
            let second = try #require(IconTopics.pick(for: "truck", avoiding: [first]))
            #expect(second != first)
            #expect(second.contains("truck") || second.contains("lorry"))
            // Nothing else comes close to a pie, so it stays a pie.
            #expect(IconTopics.pick(for: "a recipe for pie", avoiding: ["pie"]) == "pie")
        }

        @Test func keywordTableIsClean() throws {
            let f = try #require(IconCatalog.folder)
            let text = try String(contentsOf: f.appendingPathComponent("keywords.tsv"), encoding: .utf8)
            let ids = Set(IconCatalog.ids)
            let lines = text.split(whereSeparator: \.isNewline)
            #expect(lines.count > 1000)
            for line in lines {
                let p = line.split(separator: "\t")
                #expect(p.count == 2 && ids.contains(String(p[0])), "\(line)")
                let words = p.last?.split(separator: " ") ?? []
                #expect(Set(words).count == words.count, "\(line)")
                #expect(words.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isLowercase } }, "\(line)")
            }
        }
    }

    /// The emoji that comes back with a screen name, and turning it into an icon.
    @Suite struct EmojiIconTests {
        @Test func everyIconMapsBackFromItsEmoji() {
            let byCode = Dictionary(IconCatalog.entries.map { ($0.codepoints, $0.id) }, uniquingKeysWith: { a, _ in a })
            #expect(IconCatalog.entries.allSatisfy { !$0.codepoints.isEmpty })
            for (code, id) in byCode {
                let emoji = String(String.UnicodeScalarView(code.split(separator: "_").compactMap { UInt32($0, radix: 16).flatMap(Unicode.Scalar.init) }))
                #expect(IconCatalog.id(forEmoji: emoji) == id, "\(code)")
            }
        }

        /// Variation selectors and skin tones don't matter, people fall back to neutral
        /// or their thing, and anything that isn't one emoji is no icon.
        @Test(arguments: [
            ("🛻", "pickup_truck"), ("❤️", "heart"), ("❤", "heart"), (" 👍🏽\n", "thumbs_up"),
            ("👩‍🚀", "astronaut"), ("👨🏻‍💻", "technologist"), ("🏃‍♀️", "person_running"),
            ("", nil), ("x", nil), ("🛻🛻", nil),
        ] as [(String, String?)])
        func emojiFindsItsIcon(_ emoji: String, _ id: String?) {
            #expect(IconCatalog.id(forEmoji: emoji) == id)
        }

        @Test(arguments: [
            ("HaggleHog\n🛻", "HaggleHog", "🛻"),
            ("HaggleHog\n\n❤️\n", "HaggleHog", "❤️"),
            ("HaggleHog 🛻", "HaggleHog", "🛻"),
            ("HaggleHog", "HaggleHog", nil),
            ("HaggleHog\nsure, here you go 42", "HaggleHog", nil),
            ("not a name\n🛻", nil, nil),
            ("", nil, nil),
        ] as [(String, String?, String?)])
        func replyGivesNameAndEmoji(_ reply: String, _ name: String?, _ emoji: String?) {
            #expect(ScreenNames.parse(reply) == name.map { .init(name: $0, emoji: emoji) })
        }
    }

    /// Fitted icons go model emoji first, then keywords, then the robot; the person's pick wins.
    @Suite @MainActor struct AutoIconTests {
        private func sid() -> String { "auto-icon-\(UUID().uuidString)" }

        @Test(arguments: [
            ("🦩", "Ford F150 work", "TruckHaggler99", "flamingo"),
            (nil, "a recipe for pie", "CrustAndFound", "pie"),
            ("zz", "a recipe for pie", "CrustAndFound", "pie"),
            (nil, "qwzx", "Blorft", IconCatalog.robot),
        ] as [(String?, String, String, String)])
        func picksEmojiThenKeywordsThenRobot(_ emoji: String?, _ title: String, _ name: String, _ icon: String) {
            let id = sid()
            BuddyIcons.autoPick(for: id, emoji: emoji, title: title, name: name)
            #expect(BuddyIcons.icon(for: id) == icon)
        }

        @Test func thePersonsPickWins() {
            let before = sid(), after = sid()
            BuddyIcons.set("cat", for: before)
            BuddyIcons.autoPick(for: before, emoji: "🥧", title: "pie", name: "CrustAndFound")
            #expect(BuddyIcons.icon(for: before) == "cat")
            BuddyIcons.autoPick(for: after, emoji: "🥧", title: "pie", name: "CrustAndFound")
            BuddyIcons.set("cat", for: after)
            #expect(BuddyIcons.icon(for: after) == "cat")
        }

        @Test func pickedOnceThenKept() {
            let id = sid()
            BuddyIcons.autoPick(for: id, emoji: "🥧", title: "pie", name: "CrustAndFound")
            BuddyIcons.autoPick(for: id, emoji: "🛻", title: "truck", name: "TruckHaggler99")
            #expect(BuddyIcons.icon(for: id) == "pie")
        }

        @Test func backfillDoesNotOverwriteExistingPicks() {
            BuddyIcons.backfill(Sandbox.buddies.map { ($0.id, $0.title) })
            #expect(Sandbox.buddies.allSatisfy { BuddyIcons.icon(for: $0.id) == IconCatalog.robot })
        }
    }
}
