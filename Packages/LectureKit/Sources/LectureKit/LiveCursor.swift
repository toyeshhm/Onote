/// How much of the growing transcript the live pass has already sent.
///
/// The confirmed transcript only ever grows by appending, so a prefix length is
/// enough to recover the part that is new. Each pass sends that part alone,
/// rather than the whole lecture under a prompt calling it "the new chunk".
public struct LiveCursor: Sendable {
    public struct Chunk: Sendable, Equatable {
        public let text: String
        fileprivate let start: Int
    }

    private var sentCharacters = 0

    public init() {}

    /// The unsent text, marked as sent. Nil below `minWords`, leaving it for later.
    public mutating func take(from transcript: String, minWords: Int) -> Chunk? {
        let chunk = Chunk(
            text: String(transcript.dropFirst(sentCharacters)), start: sentCharacters)
        guard chunk.text.split(whereSeparator: \.isWhitespace).count >= minWords else { return nil }
        sentCharacters = transcript.count
        return chunk
    }

    /// Un-send a chunk whose pass failed, so that stretch of the lecture is not lost.
    public mutating func giveBack(_ chunk: Chunk) {
        sentCharacters = chunk.start
    }
}
