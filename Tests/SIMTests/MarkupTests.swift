import AppKit
import Testing
@testable import SIM

extension Sandboxed {
    @Suite @MainActor struct MessageHTMLTests {
        @Test func plainTextIsNotEncoded() {
            let s = NSAttributedString(string: "hi", attributes: [.font: FormatController.baseFont])
            #expect(MessageHTML.encode(s) == nil)
        }

        /// System colors resolve per appearance, so they're never sent.
        @Test func systemColorsAreNeverEncoded() {
            let font = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 15), toHaveTrait: .boldFontMask)
            let s = NSAttributedString(string: "hi", attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            let html = MessageHTML.encode(s)
            #expect(html?.contains("<B>") == true)
            #expect(html?.contains("COLOR") == false)
        }

        @Test func chosenColorRoundTrips() throws {
            let s = NSAttributedString(string: "red & <bold>", attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)])
            let html = try #require(MessageHTML.encode(s))
            #expect(html.contains("COLOR=\"#FF0000\""))
            #expect(MessageHTML.plain(html) == "red & <bold>")
        }

        @Test func unformattedTextDecodesToNil() {
            #expect(MessageHTML.decode("just text") == nil)
            #expect(MessageHTML.plain("just text") == "just text")
        }
    }

    /// A trailing ```choices block becomes a card of options.
    @Suite struct ChoicesTests {
        @Test func splitsTrailingBlock() throws {
            let text = "Pick one.\n\n```choices\nWhich color?\n- Red (Recommended)\n- Blue\n```"
            let (body, c) = Choices.split(text)
            let choices = try #require(c)
            #expect(body == "Pick one.")
            #expect(choices.question == "Which color?")
            #expect(choices.options == ["Red (Recommended)", "Blue"])
            #expect(!choices.multiple)
            #expect(Choices.answer(choices.options[0]) == "Red")
        }

        @Test func multipleBlockTicksAndJoins() throws {
            let text = "Which apply?\n\n```choices multiple\nPick toppings\n- Cheese (Recommended)\n- Olives\n- Basil\n```"
            let c = try #require(Choices.split(text).choices)
            #expect(c.multiple)
            #expect(c.question == "Pick toppings")
            #expect(c.options == ["Cheese (Recommended)", "Olives", "Basil"])
            #expect(c.answer(picks: ["Basil", "Cheese (Recommended)"]) == "Cheese, Basil")
        }

        @Test func noBlockMeansNoChoices() {
            #expect(Choices.split("Plain reply").choices == nil)
            #expect(Choices.split("```choices\nNo options here\n```").choices == nil)
        }
    }

    /// Markdown pipe tables become cells.
    @Suite struct TableTests {
        private func cells(_ text: String) -> [TableCell: String] {
            let a = ChatLine.markdown(text)
            var out: [TableCell: String] = [:]
            for run in a.runs { if let c = run[TableCellAttribute.self] { out[c, default: ""] += String(a[run.range].characters) } }
            return out
        }

        @Test func pipeTableBecomesCells() {
            let c = cells("Intro\n\n| # | File |\n|---|:---:|\n| 1 | **a.swift** |\n| 2 | b \\| c |\n\nAfter")
            #expect(c.count == 6)
            #expect(c[TableCell(table: 0, row: 0, column: 1, columns: 2, header: true)] == "File\n")
            #expect(c[TableCell(table: 0, row: 1, column: 1, columns: 2, header: false)] == "a.swift\n")
            #expect(c[TableCell(table: 0, row: 2, column: 1, columns: 2, header: false)] == "b | c\n")
        }

        @Test func pipesWithoutSeparatorStayText() {
            #expect(cells("| not | a table |\njust text").isEmpty)
        }
    }
}
