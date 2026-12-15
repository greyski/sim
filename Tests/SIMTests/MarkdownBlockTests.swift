import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct MarkdownBlockTests {
        private func plain(_ s: AttributedString) -> String { String(s.characters) }

        @Test func blocksComeOutInOrder() {
            let source = """
            ## Plan
            Line one
            line **two**

            - first
              - nested
            1. step

            > a quote

            ```swift
            let x = 1
            ```

            | A | B |
            |---|---|
            | 1 | 2 |

            ---
            """
            let blocks = MarkdownBlock.parse(source)
            guard blocks.count == 9 else { Issue.record("got \(blocks)"); return }
            #expect(blocks[0] == .heading(level: 2, AttributedString("Plan")))
            if case .paragraph(let p) = blocks[1] {
                #expect(plain(p) == "Line one\nline two")
                #expect(p.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
            } else { Issue.record("expected a paragraph") }
            if case .item(let m, let d, let t) = blocks[2] { #expect(m == "•" && d == 0 && plain(t) == "first") }
            if case .item(let m, let d, _) = blocks[3] { #expect(m == "•" && d == 1) }
            if case .item(let m, _, _) = blocks[4] { #expect(m == "1.") }
            if case .quote(let q) = blocks[5] { #expect(plain(q) == "a quote") }
            #expect(blocks[6] == .code("let x = 1"))
            if case .table(let rows) = blocks[7] {
                #expect(rows.map { $0.map(plain) } == [["A", "B"], ["1", "2"]])
            } else { Issue.record("expected a table") }
            #expect(blocks[8] == .rule)
        }

        @Test func emptyTableCellsKeepTheirColumn() {
            let blocks = MarkdownBlock.parse("""
            | | B | C |
            |---|---|---|
            | 1 | | 3 |
            | 4 | 5 | |
            """)
            if case .table(let rows) = blocks.first {
                #expect(rows.map { $0.map(plain) } == [["", "B", "C"], ["1", "", "3"], ["4", "5"]])
            } else { Issue.record("expected a table") }
        }

        @Test func linksSurvive() {
            let blocks = MarkdownBlock.parse("See [docs](https://example.com) or https://example.org")
            guard case .paragraph(let p) = blocks.first else { Issue.record("expected a paragraph"); return }
            #expect(p.runs.compactMap(\.link).map(\.host) == ["example.com", "example.org"])
        }

        @Test func fencesKeepTheirLineBreaks() {
            #expect(MarkdownBlock.parse("```\na\nb\n```") == [.code("a\nb")])
        }
    }
}
