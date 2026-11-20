import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab duration formatting")
struct DurationFormatterTests {
    @Test(
        "Formats compact pipeline durations",
        arguments: [
            (0.0, "0s"),
            (34.5, "35s"),
            (60.0, "1m"),
            (90.0, "1m 30s"),
            (3_600.0, "1h"),
            (3_661.0, "1h 1m"),
        ]
    )
    func formats(
        seconds: TimeInterval,
        expected: String
    ) {
        #expect(
            DurationFormatter.string(
                seconds: seconds
            ) == expected
        )
    }

    @Test("Rejects unusable durations")
    func rejectsInvalidValues() {
        #expect(
            DurationFormatter.string(
                seconds: -1
            ) == nil
        )
        #expect(
            DurationFormatter.string(
                seconds: .infinity
            ) == nil
        )
        #expect(
            DurationFormatter.string(
                seconds: .nan
            ) == nil
        )
    }
}
