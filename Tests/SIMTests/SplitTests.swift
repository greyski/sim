import AppKit
import Foundation
import Testing
@testable import SIM

/// A reply that ends with a split offer, after the message that set it off.
@MainActor
private func offerLines() -> [ChatLine] {
    [ChatLine(kind: .me, text: "Unrelated, but can you plan a weekend in Lisbon?"),
     ChatLine(kind: .agent, text: "That's a separate goal.\n\n```split\ntopic: Lisbon weekend\nbrief: Plan a two-day trip to Lisbon.\n- Budget is open\n```")]
}

extension Sandboxed {
    /// A ```split block becomes an offer to move a goal into a new chat.
    @Suite struct SplitOfferTests {
        @Test func splitsBlockWithMultilineBrief() throws {
            let text = "Sounds like its own thing.\n\n```split\ntopic: Kitchen remodel\nbrief: Pick cabinets by Friday.\n- Budget $8k\n```"
            let (body, o) = SplitOffer.split(text)
            let offer = try #require(o)
            #expect(body == "Sounds like its own thing.")
            #expect(offer.topic == "Kitchen remodel")
            #expect(offer.brief.contains("Pick cabinets") && offer.brief.contains("Budget $8k"))
            #expect(offer.question.options == [SplitOffer.startOption, SplitOffer.keepOption])
            #expect(offer.question.question.contains(offer.topic))
        }

        @Test(arguments: [
            "Plain reply",
            "```split\ntopic: No brief\n```",
            "```split\nbrief: No topic\n```",
            "```split\ntopic: Unclosed\nbrief: Still streaming",
            "```splitter\ntopic: Other fence\nbrief: x\n```",
        ])
        func malformedBlocksAreLeftAlone(_ text: String) {
            let (body, offer) = SplitOffer.split(text)
            #expect(offer == nil)
            #expect(body == text)
        }
    }

    /// Offers in the transcript, their answered state, and the short lines SIM's messages leave.
    @Suite @MainActor struct SplitTranscriptTests {
        @Test func offerBecomesItsOwnCard() {
            let line = offerLines()[1]
            #expect(line.split?.topic == "Lisbon weekend")
            #expect(line.choices == nil)
            #expect(line.rendered.map { String($0.characters) }?.contains("```") == false)
        }

        /// A question or split card is answered by the person's reply or a note after it,
        /// not by a system line.
        @Test(arguments: [
            (Card.choices, nil, false),
            (.choices, .reply, true),
            (.split, nil, false),
            (.split, .reply, true),
            (.split, .note, true),
            (.split, .system, false),
        ] as [(Card, After?, Bool)])
        func cardIsAnswered(_ card: Card, _ after: After?, _ answered: Bool) {
            var lines = [ChatLine(kind: .me, text: "Go"), card.line]
            if let after { lines.append(after.line) }
            let chat = Chat.fixture(IMRef(key: "new:97:answered-\(UUID().uuidString)"), lines: lines, screenName: "Asker")
            #expect(chat.answered == (answered ? [lines[1].id] : []))
        }

        enum Card: Sendable {
            case choices, split
            @MainActor var line: ChatLine {
                switch self {
                case .choices: ChatLine(kind: .agent, text: "```choices\nPick?\n- A\n- B\n```")
                case .split: offerLines()[1]
                }
            }
        }

        enum After: Sendable {
            case reply, note, system
            @MainActor var line: ChatLine {
                switch self {
                case .reply: ChatLine(kind: .me, text: SplitOffer.keepAnswer)
                case .note: ChatLine(kind: .note, text: "Moved")
                case .system: ChatLine(kind: .system, text: "Reconnected.")
                }
            }
        }

        @Test func savedMessagesReloadAsShortLinesAndAnswerTheOffer() throws {
            let offer = try #require(offerLines()[1].split)
            let brief = TopicSplit.brief(offer, from: "SwiftKid2000", trigger: "Plan Lisbon")
            let moved = TopicSplit.moved(offer.topic, to: "TravelBug99")
            #expect(brief.hasPrefix(TopicSplit.marker) && moved.hasPrefix(TopicSplit.marker))
            #expect(brief.contains(offer.brief) && brief.contains("Plan Lisbon"))

            func user(_ t: String) throws -> String {
                let d = try JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": t]])
                return String(decoding: d, as: UTF8.self)
            }
            let reply = try JSONSerialization.data(withJSONObject: ["type": "assistant", "message": ["content": [
                ["type": "text", "text": "Separate goal.\n\n```split\ntopic: \(offer.topic)\nbrief: \(offer.brief)\n```"]]]])
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("split-\(UUID().uuidString).jsonl")
            try [try user("Plan Lisbon"), String(decoding: reply, as: UTF8.self), try user(moved), try user(brief)]
                .joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)

            let lines = Transcript.load(file)
            #expect(lines.map(\.kind) == [.me, .agent, .agent, .note, .note])
            #expect(lines[3].text == Handoff.shown(moved))
            #expect(lines[3].text.contains("TravelBug99") && !lines[3].text.contains("\n"))
            #expect(lines[4].text.contains(offer.topic) && !lines[4].text.contains(offer.brief))
            let chat = Chat.fixture(IMRef(key: "new:97:split-reload"), lines: lines, screenName: "Splitter")
            #expect(chat.answered == [lines[2].id])
        }
    }
}

extension Sandboxed.Windows {
    /// Starting a new chat from an offer, or keeping the topic here.
    @Suite(.serialized) @MainActor struct SplitAcceptTests {
        init() { _ = NSApplication.shared }

        @Test func acceptStartsANewChatWithTheBrief() async throws {
            let source = Sandbox.buddies[0]
            let chat = Chat.fixture(IMRef(key: source.id), lines: offerLines(), screenName: source.name)
            let card = chat.lines[1], offer = try #require(card.split)

            let next = try #require(TopicSplit.accept(offer, line: card, in: chat))
            defer { next.window?.close() }
            #expect(TopicSplit.accept(offer, line: card, in: chat) == nil)
            #expect(next !== chat && next.sessionId == nil)
            #expect(next.group == source.group)
            #expect(next.title.contains(offer.topic))
            let first = try #require(next.delivered.first)
            #expect(first.hasPrefix(TopicSplit.marker))
            #expect(first.contains(offer.brief) && first.contains(MessageHTML.plain(chat.lines[0].text)))
            #expect(next.lines.map(\.kind) == [.note])

            #expect(await Handoff.wait(seconds: 5) { chat.answered.contains(card.id) })
            #expect(chat.lines.last?.kind == .note)
            #expect(chat.delivered.last?.hasPrefix(TopicSplit.marker) == true)
        }

        @Test func keepSendsAnAnswerHere() throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[1].id), lines: offerLines(), screenName: Sandbox.buddies[1].name)
            let card = chat.lines[1], offer = try #require(card.split)
            TopicSplit.answer(SplitOffer.keepOption, offer: offer, line: card, in: chat)
            #expect(chat.answered.contains(card.id))
            #expect(chat.lines.last?.kind == .me)
            #expect(chat.delivered == [SplitOffer.keepAnswer])
        }
    }
}
