import Testing

@testable import LectureKit

@Suite struct TranscriptTailTests {
    @Test("the tail starts on a whole word", arguments: [
        ("balanced binary tree", 100, "balanced binary tree"),
        ("balanced binary tree", 9, "tree"),
        ("balanced binary tree", 11, "binary tree"),
        ("balanced binary tree", 12, "binary tree"),
        ("unbroken", 3, "ken"),
        ("", 5, ""),
    ])
    func startsOnAWord(text: String, limit: Int, expected: String) {
        #expect(text.tail(limit: limit) == expected)
    }
}
