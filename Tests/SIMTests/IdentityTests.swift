import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct ScreenNameTests {
        @Test(arguments: [("PackLeader77", true), ("abc", true), ("Swift_Kid", true), ("\"Quoted1\"", true),
                          ("Name.\nextra line", true), ("ab", false), ("7Dogs", false), ("has space", false),
                          ("WayTooLongScreenName", false), ("émoji", false), ("", false)])
        func screenNameValidity(_ raw: String, _ valid: Bool) { #expect((ScreenNames.valid(raw) != nil) == valid) }

        @Test @MainActor func renameRejectsInvalidAndKeepsOldName() {
            let id = Sandbox.buddies[4].id
            #expect(ScreenNames.rename(id, to: "no good") == false)
            #expect(ScreenNames.name(for: id) == Sandbox.buddies[4].name)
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
