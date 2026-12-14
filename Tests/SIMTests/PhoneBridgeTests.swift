import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    /// How the Mac's transcript lines go out to the phone.
    /// The pairing window closes itself only when a phone connects while it's showing.
    @Suite @MainActor struct PairWindowTests {
        @Test(arguments: [(0, 1, true), (0, 2, true), (1, 2, false), (1, 1, false), (1, 0, false), (0, 0, false)])
        func closesOnlyOnTheFirstPhoneConnecting(_ old: Int, _ new: Int, _ closes: Bool) {
            #expect(PairPhoneView.justPaired(from: old, to: new) == closes)
        }
    }

    @Suite @MainActor struct PhoneLineTests {
        @Test func agentCardsComeApart() {
            let text = """
            Two ways to go.

            ```choices
            Which one?
            - **Fast** (Recommended)
            - Thorough
            ```
            """
            let w = PhoneBridge.wire(ChatLine(kind: .agent, text: text), answered: false)
            #expect(w.kind == .agent)
            #expect(w.text == "Two ways to go.")
            #expect(w.choices?.options == ["**Fast** (Recommended)", "Thorough"])
            #expect(w.split == nil)
            #expect(w.answered == false)
        }

        @Test func splitOfferKeepsMarkdownBody() {
            let text = "That's a *separate* goal.\n\n```split\ntopic: Garden plan\nbrief: Plan the beds.\n```"
            let w = PhoneBridge.wire(ChatLine(kind: .agent, text: text), answered: true)
            #expect(w.text == "That's a *separate* goal.")
            #expect(w.split == SplitOffer(topic: "Garden plan", brief: "Plan the beds."))
            #expect(w.answered == true)
        }

        @Test func plainLinesCarryNoCardState() {
            let agent = PhoneBridge.wire(ChatLine(kind: .agent, text: "Just **text**."), answered: true)
            #expect(agent.text == "Just **text**." && agent.answered == nil && agent.choices == nil)
            let me = PhoneBridge.wire(ChatLine(kind: .me, text: "<HTML><BODY><B>hi</B></BODY></HTML>"), answered: false)
            #expect(me.kind == .me && me.text == "hi")
            #expect(PhoneBridge.wire(ChatLine(kind: .note, text: "Moved."), answered: false).kind == .system)
        }

        @Test func answeredFollowsTheChat() {
            let card = ChatLine(kind: .agent, text: "```choices\nPick?\n- A\n- B\n```")
            let open = Chat.fixture(IMRef(key: "new:1:phone-lines"), lines: [card], screenName: "Tester")
            #expect(PhoneBridge.wire(card, answered: open.answered.contains(card.id)).answered == false)
            let replied = Chat.fixture(IMRef(key: "new:2:phone-lines"),
                                       lines: [card, ChatLine(kind: .me, text: "A")], screenName: "Tester")
            #expect(PhoneBridge.wire(card, answered: replied.answered.contains(card.id)).answered == true)
        }
    }
}
