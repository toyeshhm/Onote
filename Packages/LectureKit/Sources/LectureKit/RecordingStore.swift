import Darwin
import Foundation

/// Recordings that are not yet safely in the vault.
///
/// A lecture cannot be recorded twice, so its audio lives in Application Support
/// (not the temporary directory, which macOS empties) from the first buffer until
/// the final note is on disk. Anything still here at launch was interrupted by a
/// crash, a power cut, a quit or a failed final pass.
public struct RecordingStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// Named for the bundle id, which stays put when the app is renamed.
    public static var standard: RecordingStore {
        RecordingStore(
            root: URL.applicationSupportDirectory
                .appending(path: "com.toyeshhm.LectureNotes/Recordings", directoryHint: .isDirectory))
    }

    /// A new, empty recording, already claimed by this process.
    public func create() throws -> (Recording, RecordingClaim) {
        let directory = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recording = Recording(directory: directory)
        guard let claim = claim(recording) else {
            throw LectureKitError.captureFailed("could not lock the recording folder")
        }
        return (recording, claim)
    }

    /// Take ownership of a recording, or nil if someone is already working on it:
    /// this process, or a second copy of the app. The kernel drops the lock when
    /// its holder dies, so a crash never leaves a recording locked.
    public func claim(_ recording: Recording) -> RecordingClaim? {
        RecordingClaim(directory: recording.directory)
    }

    /// Recordings with audio that nobody is working on, oldest first.
    public func pending() -> [Recording] {
        let found = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        return found
            .map { Recording(directory: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.audio.path) && claim($0) != nil }
            .sorted { $0.started < $1.started }
    }

    /// Keep the note beside its audio, so that recovery finishes the same note.
    /// Call it after writing the vault: see `note(for:)`.
    public func save(_ note: LectureNote, for recording: Recording) throws {
        try JSONEncoder().encode(note).write(to: recording.manifest, options: .atomic)
    }

    /// The note as last saved, or a blank one dated when the recording began.
    ///
    /// A vault file changed *after* that save is no longer this recording's to
    /// rewrite or delete (edited in Obsidian, or taken by another lecture with
    /// the same name), so it is forgotten here and left where it is.
    public func note(for recording: Recording) -> LectureNote {
        guard let data = try? Data(contentsOf: recording.manifest),
            var note = try? JSONDecoder().decode(LectureNote.self, from: data)
        else {
            return LectureNote(date: LectureNote.day(of: recording.started), course: unsortedFolder)
        }
        if let saved = modified(recording.manifest) {
            note.writtenPaths = note.writtenPaths.filter { (modified($0.value) ?? saved) <= saved }
        }
        return note
    }

    /// Remember that audio stopped reaching the disk part-way through. An
    /// extended attribute rather than a line in the manifest: the usual cause is
    /// a full disk, where the manifest cannot be rewritten.
    public func setAudioLoss(_ loss: AudioLoss, for recording: Recording) throws {
        let value = Data(loss.rawValue.utf8)
        let status = value.withUnsafeBytes {
            setxattr(recording.directory.path, Self.lossKey, $0.baseAddress, $0.count, 0, 0)
        }
        guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    public func audioLoss(of recording: Recording) -> AudioLoss? {
        var buffer = [UInt8](repeating: 0, count: 16)
        let count = getxattr(recording.directory.path, Self.lossKey, &buffer, buffer.count, 0, 0)
        guard count > 0 else { return nil }
        return AudioLoss(rawValue: String(decoding: buffer.prefix(count), as: UTF8.self))
    }

    private static let lossKey = "com.toyeshhm.LectureNotes.audio-loss"

    /// Remove a recording whose note and audio are safely elsewhere.
    public func discard(_ recording: Recording) throws {
        try FileManager.default.removeItem(at: recording.directory)
    }

    /// The user giving up on a recording. To the Trash, so it can be undone.
    public func trash(_ recording: Recording) throws {
        try FileManager.default.trashItem(at: recording.directory, resultingItemURL: nil)
    }

    private func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

/// A recording whose audio file is shorter than the lecture.
public enum AudioLoss: String, Sendable {
    /// Still to be written up.
    case partial
    /// Its note is in the vault, and there is nothing more to do with it.
    case filed
}

public struct Recording: Sendable, Equatable, Identifiable {
    public let directory: URL
    public var id: URL { directory }
    public var audio: URL { directory.appending(path: "capture.wav") }
    var manifest: URL { directory.appending(path: "note.json") }

    public var started: Date {
        (try? directory.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
    }
}

/// An exclusive lock on a recording's folder, held for as long as this lives.
public final class RecordingClaim: Sendable {
    private let descriptor: Int32

    init?(directory: URL) {
        let descriptor = open(directory.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }
}
