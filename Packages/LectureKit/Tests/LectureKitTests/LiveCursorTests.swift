import Testing

@testable import LectureKit

/// What the live pass sends. The transcript handed in is cumulative, as
/// `Transcriber.confirmedText` yields it.
@Suite struct LiveCursorTests {

    @Test("each pass gets only what was confirmed since the last one")
    func takesOnlyNewText() {
        var cursor = LiveCursor()
        let first = cursor.take(from: "one two three", minWords: 3)
        #expect(first?.text == "one two three")

        let second = cursor.take(from: "one two three four five six", minWords: 3)
        #expect(second?.text == " four five six")
    }

    @Test("below the word floor nothing is taken, and the words wait for the next pass")
    func defersShortStretches() {
        var cursor = LiveCursor()
        let short = cursor.take(from: "one two", minWords: 3)
        #expect(short == nil)

        let chunk = cursor.take(from: "one two three", minWords: 3)
        #expect(chunk?.text == "one two three")
    }

    @Test("a failed pass gives its text back, so the next one carries it")
    func givesBackOnFailure() throws {
        var cursor = LiveCursor()
        _ = cursor.take(from: "one two three", minWords: 3)
        let taken = cursor.take(from: "one two three four five six", minWords: 3)
        cursor.giveBack(try #require(taken))

        let retry = cursor.take(from: "one two three four five six seven", minWords: 3)
        #expect(retry?.text == " four five six seven")
    }
}
