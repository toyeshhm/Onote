import Foundation

/// Fixes the header of a WAV whose writer never closed it.
///
/// `AVAudioFile` fills in the two length fields on close. Until then the samples
/// are on disk but the header says there are none, and every decoder believes it.
public enum WAVRepair {
    /// Returns whether anything was changed. Only for files our own writer made,
    /// where `data` is the last chunk.
    @discardableResult
    public static func repair(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()

        func bytes(at offset: UInt64, count: Int) throws -> [UInt8] {
            try handle.seek(toOffset: offset)
            return Array(try handle.read(upToCount: count) ?? Data())
        }
        func number(_ bytes: ArraySlice<UInt8>) -> UInt64 {
            bytes.reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }
        func write(_ value: UInt64, at offset: UInt64) throws {
            var little = UInt32(clamping: value).littleEndian
            try handle.seek(toOffset: offset)
            try handle.write(contentsOf: withUnsafeBytes(of: &little) { Data($0) })
        }

        let head = try bytes(at: 0, count: 12)
        guard head.count == 12, head.starts(with: Array("RIFF".utf8)),
            head.suffix(4).elementsEqual("WAVE".utf8)
        else { return false }

        var offset: UInt64 = 12
        var blockAlign: UInt64 = 1
        while offset + 8 <= length {
            let chunk = try bytes(at: offset, count: 8)
            let size = number(chunk[4..<8])
            if chunk.starts(with: Array("fmt ".utf8)) {
                let format = try bytes(at: offset + 8, count: 16)
                if format.count == 16 { blockAlign = max(1, number(format[12..<14])) }
            }
            if chunk.starts(with: Array("data".utf8)) {
                let start = offset + 8
                // Whole frames only: a killed write can end part-way through one.
                let held = (length - start) / blockAlign * blockAlign
                guard size != held else { return false }
                try write(held, at: offset + 4)
                try write(start + held - 8, at: 4)
                return true
            }
            offset += 8 + size + size % 2
        }
        return false
    }
}
