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

    /// Markdown blocks render with fonts, indents and boxes in the message text view.
    @Suite @MainActor struct MessageBlockTests {
        private let base = NSFont.systemFont(ofSize: 13)

        private func render(_ text: String, head: String? = nil) -> NSAttributedString {
            var s = ChatLine.markdown(text)
            if let head { s = ChatLine.lead(ChatLine.head(head, color: .blue), s) }
            return RichText.ns(s, base: base)
        }

        private func style(_ s: NSAttributedString, at text: String) -> NSParagraphStyle? {
            let r = (s.string as NSString).range(of: text)
            return s.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle
        }

        private func font(_ s: NSAttributedString, at text: String) -> NSFont? {
            let r = (s.string as NSString).range(of: text)
            return s.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont
        }

        @Test func plainTextIsUnchanged() {
            let s = render("hello there\nsecond line")
            #expect(s.string == "hello there\nsecond line")
            #expect((style(s, at: "second")?.paragraphSpacingBefore ?? 0) == 0)
        }

        @Test func headingsDropTheirHashesAndGrow() throws {
            let s = render("# Big\n## Medium\nBody")
            #expect(s.string == "Big\nMedium\nBody")
            let big = try #require(font(s, at: "Big")), medium = try #require(font(s, at: "Medium"))
            #expect(big.pointSize > medium.pointSize && medium.pointSize > base.pointSize)
            #expect(NSFontManager.shared.traits(of: big).contains(.boldFontMask))
            #expect(font(s, at: "Body")?.pointSize == base.pointSize)
        }

        @Test func listItemsHangUnderTheirMarkers() throws {
            let s = render("Intro\n\n- first\n  - nested\n1. step")
            #expect(s.string == "Intro\n•\tfirst\n•\tnested\n1.\tstep")
            let first = try #require(style(s, at: "first")), nested = try #require(style(s, at: "nested"))
            #expect(first.headIndent > first.firstLineHeadIndent)
            #expect(nested.firstLineHeadIndent > first.firstLineHeadIndent)
            #expect(first.paragraphSpacingBefore > 0)
            #expect(nested.paragraphSpacingBefore < first.paragraphSpacingBefore)
        }

        @Test func codeBlocksKeepWhitespaceInABox() throws {
            let s = render("Run:\n\n```\nif x {\n    y()\n}\n```")
            #expect(s.string.contains("if x {\n    y()\n}"))
            #expect(font(s, at: "y()")?.isFixedPitch == true)
            let box = try #require(style(s, at: "if x")?.textBlocks.first)
            #expect(style(s, at: "    y()")?.textBlocks.first === box)
            #expect(box.backgroundColor != nil)
        }

        @Test func quotesGetABar() throws {
            let s = render("> careful")
            let box = try #require(style(s, at: "careful")?.textBlocks.first)
            #expect(box.width(for: .border, edge: .minX) > 0)
            #expect(s.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .secondaryLabelColor)
        }

        @Test func headLeadsTextInlineAndSitsAboveLists() {
            #expect(render("**hi** there", head: "Me").string == "Me: hi there")
            #expect(render("## Plan", head: "Me").string == "Me: Plan")
            #expect(render("- a\n- b", head: "Me").string == "Me: \n•\ta\n•\tb")
        }

        @Test func linksSurviveInBlocks() {
            let s = render("- see [docs](https://example.com)")
            let r = (s.string as NSString).range(of: "docs")
            #expect((s.attribute(.link, at: r.location, effectiveRange: nil) as? URL)?.host == "example.com")
        }
    }
}
