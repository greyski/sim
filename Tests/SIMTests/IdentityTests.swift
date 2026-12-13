import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct ScreenNameTests {
        @Test(arguments: ["PackLeader77", "abc", "Swift_Kid", "\"Quoted1\"", "Name.\nextra line"])
        func validNames(_ raw: String) { #expect(ScreenNames.valid(raw) != nil) }

        @Test(arguments: ["ab", "7Dogs", "has space", "WayTooLongScreenName", "émoji", ""])
        func invalidNames(_ raw: String) { #expect(ScreenNames.valid(raw) == nil) }

        @Test @MainActor func renameRejectsInvalidAndKeepsOldName() {
            let id = Sandbox.buddies[4].id
            #expect(ScreenNames.rename(id, to: "no good") == false)
            #expect(ScreenNames.name(for: id) == Sandbox.buddies[4].name)
        }
    }

    /// A buddy's color.
    @Suite @MainActor struct TintsTests {
        @Test func buddyColorCanChange() throws {
            let sid = "style-test-\(UUID().uuidString)"
            _ = Tints.tint(for: sid)
            let other = try #require(Tint.all.first { $0.name != Tints.saved(sid)?.name })
            Tints.keep(other, for: sid)
            #expect(Tints.saved(sid)?.name == other.name)
        }
    }

    /// Sign-in status still parses when a shell profile prints around the JSON.
    @Suite struct AuthStatusTests {
        @Test func skipsShellNoise() {
            let out = "Welcome back!\n{\n  \"loggedIn\": true,\n  \"email\": \"me@example.com\"\n}\n"
            #expect(Auth.jsonObject(in: out)?["loggedIn"] as? Bool == true)
            #expect(Auth.jsonObject(in: "command not found") == nil)
        }
    }
}
