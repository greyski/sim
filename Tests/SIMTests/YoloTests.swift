import Foundation
import Testing
import SIMCore
@testable import SIM

extension Sandboxed {
    @Suite(.serialized) @MainActor struct YoloTests {
        @Test(arguments: [
            (Choices(question: "Which?", options: ["A", "B (Recommended)", "C"]), "B"),
            (Choices(question: "Which?", options: ["A", "B"]), "A"),
            (Choices(question: "Which?", options: ["A (Recommended)", "B", "C (Recommended)"], multiple: true), "A, C"),
        ])
        func picksTheRecommendation(_ c: Choices, _ expected: String) {
            #expect(c.answer(picks: Set(c.recommended)) == expected)
            #expect(c.yoloReply.hasPrefix(expected + "\n\n"))
        }

        /// A chat whose agent ends its turn on `reply`, with YOLO Mode `on`.
        func turn(ending reply: String, yolo on: Bool) async throws -> Chat {
            Paths.defaults.set(on, forKey: Chat.yoloKey)
            defer { Paths.defaults.removeObject(forKey: Chat.yoloKey) }
            let chat = Chat(ref: IMRef(key: "new:96:yolo-\(UUID().uuidString)", agent: FakeBackend.make().id))
            chat.pace = 0
            chat.yoloBeat = .zero
            let agent = try #require(chat.link as? FakeSession)
            agent.onEvent(.items([.reply(reply)]))
            agent.onEvent(.finished(isError: false, text: reply, authExpired: false))
            try await Task.sleep(for: .milliseconds(200))
            return chat
        }

        @Test func aQuestionAnswersItselfOnlyInYoloMode() async throws {
            let ask = "Ready?\n```choices\nShip it?\n- Later\n- Now (Recommended)\n```"
            let yolo = try await turn(ending: ask, yolo: true)
            #expect(yolo.delivered.count == 1)
            #expect(yolo.delivered.first?.hasPrefix("Now\n\n") == true)
            #expect(yolo.lines.last?.kind == .note)
            #expect(yolo.openQuestion == nil)

            let asks = try await turn(ending: ask, yolo: false)
            #expect(asks.delivered.isEmpty)
            #expect(asks.openQuestion == "Ship it?")

            let plain = try await turn(ending: "All done.", yolo: true)
            #expect(plain.delivered.isEmpty)
        }
    }
}
