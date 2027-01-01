extension String {
    /// The end of a long transcript, at most `limit` characters, starting on a whole word.
    public func tail(limit: Int) -> Substring {
        let end = suffix(limit)
        guard end.startIndex > startIndex, !self[index(before: end.startIndex)].isWhitespace else {
            return end.drop(while: \.isWhitespace)
        }
        // One unbroken run longer than the limit has no word to start on.
        guard let gap = end.firstIndex(where: \.isWhitespace) else { return end }
        return end[gap...].drop(while: \.isWhitespace)
    }
}
