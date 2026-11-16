import Foundation
import Testing
@testable import GitMobile

@Suite("Syntax highlighting")
struct SyntaxHighlighterTests {
    @Test("Maps Markdown fence aliases without auto-detecting plain text")
    func markdownLanguageAliases() {
        #expect(
            SyntaxLanguage(
                markdownFence: " Swift "
            )?.identifier == "swift"
        )
        #expect(
            SyntaxLanguage(
                markdownFence: "{.js} line-numbers"
            )?.identifier == "javascript"
        )
        #expect(
            SyntaxLanguage(
                markdownFence: "objective-c"
            )?.identifier == "objectivec"
        )
        #expect(
            SyntaxLanguage(
                markdownFence: "plaintext"
            ) == nil
        )
        #expect(
            SyntaxLanguage(
                markdownFence: nil
            ) == nil
        )
    }

    @Test("Maps exact filenames and common language extensions")
    func filenameLanguages() {
        #expect(
            SyntaxLanguage(
                fileName: "Dockerfile"
            )?.identifier == "dockerfile"
        )
        #expect(
            SyntaxLanguage(
                fileName: "Sources/main.mm"
            )?.identifier == "objectivec"
        )
        #expect(
            SyntaxLanguage(
                fileName: "schema.graphql"
            )?.identifier == "graphql"
        )
        #expect(
            SyntaxLanguage(
                fileName: "notes.txt"
            ) == nil
        )
        #expect(
            SyntaxLanguage(
                fileName: "Component.vue"
            )?.identifier == "xml"
        )
        #expect(
            SyntaxLanguage(
                fileName: "theme.sass"
            )?.identifier == "scss"
        )
    }

    @Test("Uses bundled grammars for Vue and Sass source")
    func bundledGrammarAliases() async throws {
        let highlighter = SyntaxHighlighter()
        let samples = [
            ("Component.vue", "<template><p>Hello</p></template>"),
            ("theme.sass", "$accent: #f00\n.button\n  color: $accent"),
        ]

        for (fileName, source) in samples {
            let language = try #require(
                SyntaxLanguage(
                    fileName: fileName
                )
            )
            let result = await highlighter.highlight(
                SyntaxHighlightRequest(
                    source: source,
                    language: language,
                    theme: .light
                )
            )
            #expect(result?.attributedString.string == source)
        }
    }

    @Test("Preserves source exactly and removes layout attributes")
    func preservesSource() async throws {
        let source =
            "  let value = \"<tag> & text\"  \n\n"
        let highlighter = SyntaxHighlighter()
        let language = try #require(
            SyntaxLanguage(
                markdownFence: "swift"
            )
        )

        let result = try #require(
            await highlighter.highlight(
                SyntaxHighlightRequest(
                    source: source,
                    language: language,
                    theme: .light
                )
            )
        )

        #expect(result.attributedString.string == source)
        let fullRange = NSRange(
            location: 0,
            length: result.attributedString.length
        )
        #expect(
            result.attributedString.attribute(
                .font,
                at: 0,
                effectiveRange: nil
            ) == nil
        )
        #expect(
            result.attributedString.attribute(
                .paragraphStyle,
                at: 0,
                effectiveRange: nil
            ) == nil
        )
        var coloredRangeCount = 0
        result.attributedString.enumerateAttribute(
            .foregroundColor,
            in: fullRange
        ) { value, _, _ in
            if value != nil {
                coloredRangeCount += 1
            }
        }
        #expect(coloredRangeCount > 1)
    }

    @Test("Joins rendered source lines without losing empty lines")
    func renderedLines() async throws {
        let highlighter = SyntaxHighlighter()
        let language = try #require(
            SyntaxLanguage(
                fileName: "main.swift"
            )
        )

        let result = try #require(
            await highlighter.highlight(
                SyntaxHighlightRequest(
                    lines: [
                        "let value = 1",
                        "",
                        "print(value)",
                    ],
                    language: language,
                    theme: .dark
                )
            )
        )

        #expect(
            result.attributedString.string
                == "let value = 1\n\nprint(value)"
        )
    }

    @Test("Bounds input and least-recently-used cache size")
    func boundedCache() async throws {
        let highlighter = SyntaxHighlighter(
            maximumDocumentCount: 1,
            maximumSourceCost: 128
        )
        let language = try #require(
            SyntaxLanguage(
                markdownFence: "swift"
            )
        )
        for source in ["let first = 1", "let second = 2"] {
            _ = try #require(
                await highlighter.highlight(
                    SyntaxHighlightRequest(
                        source: source,
                        language: language,
                        theme: .light
                    )
                )
            )
        }

        #expect(await highlighter.cacheEntryCount == 1)
        #expect(
            await highlighter.cacheSourceCost
                == "let second = 2".utf8.count
        )

        let oversized = String(
            repeating: "x",
            count:
                SyntaxHighlighter
                .maximumInputByteCount + 1
        )
        #expect(
            await highlighter.highlight(
                SyntaxHighlightRequest(
                    source: oversized,
                    language: language,
                    theme: .light
                )
            ) == nil
        )
        #expect(await highlighter.cacheEntryCount == 1)
    }
}
