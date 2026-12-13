import Foundation
import SIMCore
import Testing
@testable import SIM

/// Picking a buddy icon from a chat's title and screen name.
@Suite struct IconTopicsTests {
    init() { Sandbox.prepare() }

    @Test(arguments: [
        ("Ford F150 work, Gmail drafts TruckHaggler99", ["pickup_truck"]),
        ("TruckHaggler99", ["pickup_truck", "delivery_truck"]),
        ("Mach 1 Cranks But Won't Start", ["automobile", "race_car", "wrench", "mechanic"]),
        ("Plan the spring garden", ["seedling", "potted_plant", "sunflower", "tulip", "house_with_garden"]),
        ("Fix the flaky upload test", ["bug", "test_tube", "wrench", "hammer_and_wrench"]),
        ("Quarterly tax forms TaxMan4Life", ["ledger", "receipt", "money_bag"]),
        ("a recipe for pie", ["pie"]),
    ])
    func picksAFittingIcon(_ text: String, _ fits: [String]) throws {
        let id = try #require(IconTopics.pick(for: text))
        #expect(fits.contains(id), "\(text) picked \(id)")
    }

    @Test(arguments: ["qwzx blorft", "", "the and of it", "Buddy #3", "12345"])
    func nothingFits(_ text: String) {
        #expect(IconTopics.pick(for: text) == nil)
    }

    @Test func screenNamesSplitIntoWords() {
        #expect(IconTopics.tokens("TruckHaggler99") == ["truck", "haggler"])
        #expect(IconTopics.tokens("SIMSitter2000") == ["sim", "sitter"])
        #expect(IconTopics.tokens("xXBashBillXx") == ["bash", "bill"])
        #expect(IconTopics.tokens("ChatWizard_Ghost") == ["wizard", "ghost"])
        #expect(IconTopics.tokens("Mach 1 Cranks But Won't Start") == ["mach", "cranks", "start"])
    }

    @Test func wordFormsFindTheirKeyword() {
        #expect(IconTopics.pick(for: "debugging") == "bug")
        #expect(IconTopics.pick(for: "trucks") == IconTopics.pick(for: "truck"))
        #expect(IconTopics.pick(for: "photography") == "camera")
        #expect(IconTopics.stems("debugging").map(\.stem).contains("debug"))
        #expect(IconTopics.stems("puppies").map(\.stem).contains("puppy"))
    }

    @Test func avoidsIconsInUseOnlyWhenItsClose() throws {
        let first = try #require(IconTopics.pick(for: "truck"))
        let second = try #require(IconTopics.pick(for: "truck", avoiding: [first]))
        #expect(second != first)
        #expect(second.contains("truck") || second.contains("lorry"))
        // Nothing else comes close to a pie, so it stays a pie.
        #expect(IconTopics.pick(for: "a recipe for pie", avoiding: ["pie"]) == "pie")
    }

    @Test func picksAreFast() {
        _ = IconTopics.pick(for: "warm up")
        let t0 = Date()
        for _ in 0..<1000 { _ = IconTopics.pick(for: "SIMSitter2000 SIM Mid-Reply Message Triage") }
        #expect(Date().timeIntervalSince(t0) < 1)   // well under a millisecond each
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
    init() { Sandbox.prepare() }

    @Test func everyIconMapsBackFromItsEmoji() {
        let byCode = Dictionary(IconCatalog.entries.map { ($0.codepoints, $0.id) }, uniquingKeysWith: { a, _ in a })
        #expect(IconCatalog.entries.allSatisfy { !$0.codepoints.isEmpty })
        for (code, id) in byCode {
            let emoji = String(String.UnicodeScalarView(code.split(separator: "_").compactMap { UInt32($0, radix: 16).flatMap(Unicode.Scalar.init) }))
            #expect(IconCatalog.id(forEmoji: emoji) == id, "\(code)")
        }
    }

    @Test func variationSelectorsAndSkinTonesDontMatter() {
        #expect(IconCatalog.id(forEmoji: "🛻") == "pickup_truck")
        #expect(IconCatalog.id(forEmoji: "❤️") == "heart")
        #expect(IconCatalog.id(forEmoji: "❤") == "heart")
        #expect(IconCatalog.id(forEmoji: " 👍🏽\n") == "thumbs_up")
    }

    @Test func peopleFallBackToNeutralOrTheirThing() {
        #expect(IconCatalog.id(forEmoji: "👩‍🚀") == "astronaut")
        #expect(IconCatalog.id(forEmoji: "👨🏻‍💻") == "technologist")
        #expect(IconCatalog.id(forEmoji: "🏃‍♀️") == IconCatalog.id(forEmoji: "🏃"))
    }

    @Test func junkIsNotAnIcon() {
        #expect(IconCatalog.id(forEmoji: "") == nil)
        #expect(IconCatalog.id(forEmoji: "x") == nil)
        #expect(IconCatalog.id(forEmoji: "🛻🛻") == nil)
    }

    @Test func replyGivesNameAndEmoji() {
        #expect(ScreenNames.parse("HaggleHog\n🛻") == .init(name: "HaggleHog", emoji: "🛻"))
        #expect(ScreenNames.parse("HaggleHog\n\n❤️\n") == .init(name: "HaggleHog", emoji: "❤️"))
        #expect(ScreenNames.parse("HaggleHog 🛻") == .init(name: "HaggleHog", emoji: "🛻"))
        #expect(ScreenNames.parse("HaggleHog") == .init(name: "HaggleHog", emoji: nil))
        #expect(ScreenNames.parse("HaggleHog\nsure, here you go 42") == .init(name: "HaggleHog", emoji: nil))
        #expect(ScreenNames.parse("not a name\n🛻") == nil)
        #expect(ScreenNames.parse("") == nil)
    }
}

/// Fitted icons go model emoji first, then keywords, then the robot; the person's pick wins.
@Suite @MainActor struct AutoIconTests {
    init() { Sandbox.prepare() }

    private func sid() -> String { "auto-icon-\(UUID().uuidString)" }

    @Test func modelEmojiComesFirst() {
        let id = sid()
        BuddyIcons.autoPick(for: id, emoji: "🦩", title: "Ford F150 work", name: "TruckHaggler99")
        #expect(BuddyIcons.icon(for: id) == "flamingo")
    }

    @Test func keywordsWhenTheEmojiIsMissingOrUnknown() {
        let a = sid(), b = sid()
        BuddyIcons.autoPick(for: a, emoji: nil, title: "a recipe for pie", name: "CrustAndFound")
        BuddyIcons.autoPick(for: b, emoji: "zz", title: "a recipe for pie", name: "CrustAndFound")
        #expect(BuddyIcons.icon(for: a) == "pie")
        #expect(BuddyIcons.icon(for: b) == "pie")
    }

    @Test func robotWhenNothingFits() {
        let id = sid()
        BuddyIcons.autoPick(for: id, emoji: nil, title: "qwzx", name: "Blorft")
        #expect(BuddyIcons.icon(for: id) == IconCatalog.robot)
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

    @Test func fixturesKeepTheRobot() {
        BuddyIcons.backfill(Sandbox.buddies.map { ($0.id, $0.title) })
        #expect(Sandbox.buddies.allSatisfy { BuddyIcons.icon(for: $0.id) == IconCatalog.robot })
    }
}
