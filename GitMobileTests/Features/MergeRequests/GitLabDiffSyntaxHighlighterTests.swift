import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab diff syntax highlighting")
struct GitLabDiffSyntaxHighlighterTests {
    @Test("Maps old and new hunk projections back to diff rows")
    func mapsBothSides() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            """
            @@ -1,3 +1,3 @@
             let shared = true
            -let oldValue = 1
            +const newValue = 1
             print(shared)
            """
        )
        let syntaxHighlighter = RecordingSyntaxHighlighter()
        let result = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: syntaxHighlighter
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: try language(
                    "Sources/File.swift"
                ),
                newLanguage: try language(
                    "Sources/File.js"
                ),
                theme: .dark
            )
        )

        #expect(result.count == 4)
        #expect(language(in: result[0]) == "javascript")
        #expect(language(in: result[1]) == "swift")
        #expect(language(in: result[2]) == "javascript")
        #expect(language(in: result[3]) == "javascript")
        #expect(
            result[1]?.attributedString.string
                == "let oldValue = 1"
        )
        #expect(
            result[2]?.attributedString.string
                == "const newValue = 1"
        )

        let requests = await syntaxHighlighter.requests
        #expect(
            requests
                == [
                    RecordedSyntaxRequest(
                        source:
                            "let shared = true\n"
                            + "let oldValue = 1\n"
                            + "print(shared)",
                        language: "swift",
                        theme: .dark
                    ),
                    RecordedSyntaxRequest(
                        source:
                            "let shared = true\n"
                            + "const newValue = 1\n"
                            + "print(shared)",
                        language: "javascript",
                        theme: .dark
                    ),
                ]
        )
    }

    @Test("Highlights each hunk independently")
    func isolatesHunks() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            """
            @@ -1 +1 @@
            -let oldFirst = 1
            +let newFirst = 1
            @@ -20 +20 @@
            -let oldLast = 20
            +let newLast = 20
            """
        )
        let syntaxHighlighter = RecordingSyntaxHighlighter()
        let language = try language(
            "Sources/File.swift"
        )

        _ = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: syntaxHighlighter
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: language,
                newLanguage: language,
                theme: .light
            )
        )

        let sources = await syntaxHighlighter.requests
            .map(\.source)
        #expect(
            sources
                == [
                    "let oldFirst = 1",
                    "let newFirst = 1",
                    "let oldLast = 20",
                    "let newLast = 20",
                ]
        )
    }

    @Test("Keeps the supported side when a rename changes language")
    func supportsOneSideOfRename() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            """
            @@ -1 +1 @@
            -plain text
            +let value = 1
            """
        )
        let language = try language(
            "Sources/File.swift"
        )

        let result = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: RecordingSyntaxHighlighter()
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: nil,
                newLanguage: language,
                theme: .light
            )
        )

        #expect(!result.keys.contains(0))
        #expect(result[1]?.attributedString.string == "let value = 1")
    }

    @Test("Colors word-level changes inside every hunk, not just the first")
    func colorsWordChangesInLaterHunks() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            """
            @@ -1,3 +1,3 @@
             let shared = true
            -let oldValue = 1
            +let newValue = 1
             print(shared)
            @@ -20,3 +20,3 @@
             let last = true
            -let otherOld = 20
            +let otherNew = 20
             print(last)
            """
        )
        let language = try language(
            "Sources/File.swift"
        )
        let syntaxHighlighter = RecordingSyntaxHighlighter()

        let result = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: syntaxHighlighter
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: language,
                newLanguage: language,
                theme: .dark
            )
        )

        let oldItem = try #require(
            document.items.first {
                $0.line?.text == "let otherOld = 20"
            }
        )
        let newItem = try #require(
            document.items.first {
                $0.line?.text == "let otherNew = 20"
            }
        )
        let oldOrdinal = try #require(oldItem.line?.ordinal)
        let newOrdinal = try #require(newItem.line?.ordinal)
        // The first hunk already worked before the fix; asserting both
        // hunks keeps the whole-document-vs-per-hunk mismatch pinned.
        let firstOldItem = document.items.first {
            $0.line?.text == "let oldValue = 1"
        }
        let firstNewItem = document.items.first {
            $0.line?.text == "let newValue = 1"
        }
        let oldFirstOrdinal = try #require(firstOldItem?.line?.ordinal)
        let newFirstOrdinal = try #require(firstNewItem?.line?.ordinal)
        let oldFirst = try #require(result[oldFirstOrdinal])
        let newFirst = try #require(result[newFirstOrdinal])
        let oldLine = try #require(result[oldOrdinal])
        let newLine = try #require(result[newOrdinal])

        #expect(oldLine.attributedString.string == "let otherOld = 20")
        #expect(newLine.attributedString.string == "let otherNew = 20")

        // The regression here is `addAttribute` crashing inside
        // `attributedString` on word locations computed against the
        // whole document instead of the line's own per-hunk projection.
        for (attributedString, changedToken) in [
            (oldFirst.attributedString, "oldValue"),
            (newFirst.attributedString, "newValue"),
            (oldLine.attributedString, "otherOld"),
            (newLine.attributedString, "otherNew"),
        ] {
            let text = attributedString.string
            let swiftRange = (try #require(
                text.range(of: changedToken)
            ))!
            let lower = swiftRange.lowerBound.samePosition(
                in: text.utf8
            )!
            let tokenLocation = text.utf8.distance(
                from: text.utf8.startIndex,
                to: lower
            )
            #expect(
                attributedString.attribute(
                    .backgroundColor,
                    at: tokenLocation,
                    effectiveRange: nil
                ) != nil
            )
        }
    }

    @Test("Rejects a highlighter result that does not match the projection")
    func rejectsMismatchedOutput() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            "@@ -0,0 +1 @@\n+let value = 1"
        )
        let language = try language(
            "Sources/File.swift"
        )

        let result = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter:
                MismatchedSyntaxHighlighter()
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: language,
                newLanguage: language,
                theme: .light
            )
        )

        #expect(result.isEmpty)
    }

    @Test("Observes cancellation")
    func cancellation() async throws {
        let document = try await GitLabUnifiedDiffParser.parse(
            "@@ -0,0 +1 @@\n+let value = 1"
        )
        let language = try language(
            "Sources/File.swift"
        )
        let highlighter = GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: RecordingSyntaxHighlighter()
        )
        let request = GitLabDiffSyntaxHighlightRequest(
            document: document,
            oldLanguage: language,
            newLanguage: language,
            theme: .light
        )
        let task = Task {
            try await highlighter.highlight(request)
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test("Skips oversized projected source before highlighting")
    func skipsOversizedProjection() async throws {
        let oversizedLine = String(
            repeating: "x",
            count:
                GitLabDiffSyntaxHighlighter
                    .maximumProjectedSourceByteCount + 1
        )
        let line = GitLabDiffLine(
            ordinal: 0,
            kind: .addition,
            oldLineNumber: nil,
            newLineNumber: 1,
            text: oversizedLine
        )
        let document = GitLabParsedDiffDocument(
            items: [
                .hunkHeader(
                    ordinal: 0,
                    text: "@@ -0,0 +1 @@"
                ),
                .addition(line),
            ],
            hunks: [
                GitLabDiffHunk(
                    ordinal: 0,
                    header: "@@ -0,0 +1 @@",
                    oldStart: 0,
                    oldCount: 0,
                    newStart: 1,
                    newCount: 1,
                    renderItemIndex: 0
                ),
            ],
            lineCount: 2,
            estimatedCacheCost: oversizedLine.utf8.count,
            maximumRenderedColumnCount: oversizedLine.count
        )
        let syntaxHighlighter = RecordingSyntaxHighlighter()

        let result = try await GitLabDiffSyntaxHighlighter(
            syntaxHighlighter: syntaxHighlighter
        )
        .highlight(
            GitLabDiffSyntaxHighlightRequest(
                document: document,
                oldLanguage: nil,
                newLanguage: try language("File.swift"),
                theme: .dark
            )
        )

        #expect(result.isEmpty)
        #expect(await syntaxHighlighter.requests.isEmpty)
    }

    private func language(
        in text: GitLabDiffHighlightedLine?
    ) -> String? {
        guard
            let text,
            text.attributedString.length > 0
        else {
            return nil
        }
        return text.attributedString.attribute(
            Self.languageAttribute,
            at: 0,
            effectiveRange: nil
        ) as? String
    }

    private func language(
        _ fileName: String
    ) throws -> SyntaxLanguage {
        try #require(
            SyntaxLanguage(
                fileName: fileName
            )
        )
    }

    nonisolated fileprivate static let languageAttribute =
        NSAttributedString.Key(
            "GitLabDiffSyntaxHighlighterTests.language"
        )
}

private struct RecordedSyntaxRequest:
    Equatable,
    Sendable
{
    let source: String
    let language: String
    let theme: SyntaxTheme
}

private actor RecordingSyntaxHighlighter:
    SyntaxHighlighting
{
    private(set) var requests:
        [RecordedSyntaxRequest] = []

    func highlight(
        _ request: SyntaxHighlightRequest
    ) async -> HighlightedText? {
        let source = request.renderedSource
        requests.append(
            RecordedSyntaxRequest(
                source: source,
                language:
                    request.language.identifier,
                theme: request.theme
            )
        )
        return HighlightedText(
            NSAttributedString(
                string: source,
                attributes: [
                    GitLabDiffSyntaxHighlighterTests
                        .languageAttribute:
                        request.language.identifier,
                ]
            )
        )
    }
}

private struct MismatchedSyntaxHighlighter:
    SyntaxHighlighting
{
    func highlight(
        _ request: SyntaxHighlightRequest
    ) async -> HighlightedText? {
        HighlightedText(
            NSAttributedString(
                string: "different source"
            )
        )
    }
}
