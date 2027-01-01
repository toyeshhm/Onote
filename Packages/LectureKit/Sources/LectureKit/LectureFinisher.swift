import AVFoundation
import Foundation

/// Takes a stopped (or interrupted) recording to a finished note.
///
/// The one rule: the recording is removed only after the final notes are in the
/// vault and, if the audio is being kept, after it has moved there. Every other
/// way out leaves it where it was, so the same call is also the retry.
public struct LectureFinisher: Sendable {
    public enum Failure: Sendable {
        case transcription(any Error)
        case noSpeech
        case notes(any Error)
        case vault(any Error)
        case audioMove(any Error)
        /// The note is filed, but the recording stops short of the lecture.
        case incompleteAudio
    }

    public struct Result: Sendable {
        public let note: LectureNote
        /// The note in the vault, if one was written.
        public let path: URL?
        public let failure: Failure?
    }

    private let store: RecordingStore
    private let claude: ClaudeRunner
    private let transcribe: @Sendable (URL) async throws -> String
    private let writer = VaultWriter()

    public init(
        store: RecordingStore,
        claude: ClaudeRunner,
        transcribe: @escaping @Sendable (URL) async throws -> String = {
            try await Transcriber.transcribeFile($0)
        }
    ) {
        self.store = store
        self.claude = claude
        self.transcribe = transcribe
    }

    /// The caller holds the recording's claim.
    public func finish(_ recording: Recording, note: LectureNote, settings: Settings) async -> Result {
        var note = note
        let loss = store.audioLoss(of: recording)
        // Writing it again would only fork a note the user may since have edited.
        if loss == .filed { return Result(note: note, path: nil, failure: .incompleteAudio) }
        // A no-op for a file that was closed properly. If it fails, transcription
        // says what is wrong with the file.
        _ = try? WAVRepair.repair(recording.audio)
        if let file = try? AVAudioFile(forReading: recording.audio) {
            note.duration = Double(file.length) / file.fileFormat.sampleRate
        }

        // Already there when an earlier attempt got as far as the vault.
        if note.finalNotes == nil {
            do {
                let complete = try await transcribe(recording.audio)
                // A file cut short must not replace what the live pass heard of the rest.
                if !complete.isEmpty, loss == nil || complete.count > note.transcript.count {
                    note.transcript = complete
                }
            } catch {
                return stopped(.transcription(error), note, recording, settings)
            }
            guard !note.transcript.split(whereSeparator: \.isWhitespace).isEmpty else {
                return stopped(.noSpeech, note, recording, settings)
            }
            await detectCourse(&note, settings: settings)
            do {
                let notes = repairNote(
                    try await claude.run(
                        prompt: NoteWriterPrompts.finalNotes(
                            transcript: note.transcript, course: note.course),
                        system: Prompts.final, model: settings.finalModel, timeout: 600))
                // Taken as finished notes, nothing would cost the recording.
                guard !notes.isBlank else { throw LectureKitError.claudeFailed("The reply was empty.") }
                note.finalNotes = notes
            } catch {
                return stopped(.notes(error), note, recording, settings)
            }
        }

        note.avoidOtherNotes(in: settings)
        // Before the vault, so a full or missing vault does not cost a second
        // model call. Not fatal: the audio is what cannot be replaced.
        try? store.save(note, for: recording)
        let path: URL
        do {
            path = try writer.save(&note, settings: settings)
        } catch {
            return Result(note: note, path: nil, failure: .vault(error))
        }
        writer.saveAll(&note, settings: settings)
        try? store.save(note, for: recording)
        if loss != nil {
            // If this fails the note is only written again.
            try? store.setAudioLoss(.filed, for: recording)
            return Result(note: note, path: path, failure: .incompleteAudio)
        }

        if settings.keepAudio {
            do {
                try move(recording.audio, beside: path)
            } catch {
                return Result(note: note, path: path, failure: .audioMove(error))
            }
        }
        // If this fails the recording is offered again, which loses nothing.
        try? store.discard(recording)
        return Result(note: note, path: path, failure: nil)
    }

    /// A failed pass still files what there is: the live notes and transcript.
    private func stopped(
        _ failure: Failure, _ note: LectureNote, _ recording: Recording, _ settings: Settings
    ) -> Result {
        var note = note
        var path: URL?
        if !note.transcript.isEmpty || !note.sections.isEmpty {
            note.avoidOtherNotes(in: settings)
            path = writer.saveAll(&note, settings: settings).first
        } else if case .noSpeech = failure {
            // Pressing record started a note in the vault and nothing went into
            // it. Only a file untouched since is still ours: see `note(for:)`.
            for url in store.note(for: recording).writtenPaths.values {
                // If this fails the empty note is merely left where it is.
                try? FileManager.default.removeItem(at: url)
            }
            note.writtenPaths = [:]
        }
        try? store.save(note, for: recording)
        return Result(note: note, path: path, failure: failure)
    }

    /// Optional: without an answer the note stays where it was.
    private func detectCourse(_ note: inout LectureNote, settings: Settings) async {
        let candidates = CourseDetector.candidates(in: settings.coursesDirectory)
        guard
            let guess = await CourseDetector(claude: claude).detect(
                text: note.transcript, candidates: candidates, model: settings.detectModel,
                material: .lecture)
        else { return }
        note.course = settings.pinnedCourse
            ?? CourseDetector.resolveFolder(guess, candidates: candidates)
        note.topic = guess.topic
        if settings.pinnedCourse == nil {
            note.detectedCourse = guess.course
            note.detectionConfidence = guess.confidence
        }
    }

    /// Never over another lecture's audio, and never a partial file left behind.
    private func move(_ audio: URL, beside note: URL) throws {
        let files = FileManager.default
        let stem = note.deletingPathExtension()
        var destination = stem.appendingPathExtension("wav")
        var suffix = 2
        while files.fileExists(atPath: destination.path) {
            destination = URL(fileURLWithPath: "\(stem.path) \(suffix).wav")
            suffix += 1
        }
        do {
            try files.moveItem(at: audio, to: destination)
        } catch {
            // Across volumes a move is a copy; drop the half only while the
            // original is still whole.
            if files.fileExists(atPath: audio.path) { try? files.removeItem(at: destination) }
            throw error
        }
    }
}

extension String {
    public var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

extension LectureNote {
    /// Number the topic if a file this note did not write already has its name:
    /// two lectures on one day with no detected topic would otherwise overwrite
    /// each other.
    public mutating func avoidOtherNotes(in settings: Settings) {
        let base = topic
        let mine = Set(writtenPaths.values.map(\.standardizedFileURL.path))
        var suffix = 2
        while true {
            let places = [settings.noteURL(course: course, date: date, topic: topic)]
                + settings.mirrors.map { $0.noteURL(course: course, date: date, topic: topic) }
            guard places.map(\.standardizedFileURL.path).contains(where: {
                !mine.contains($0) && FileManager.default.fileExists(atPath: $0)
            }) else { return }
            topic = "\(base) \(suffix)"
            suffix += 1
        }
    }
}

/// What to ask before quitting, or nil when there is nothing to lose.
public enum QuitWarning {
    public static func message(recording: Bool, writing: Bool, inbox: Bool) -> String? {
        if recording {
            return "A lecture is recording. Quitting stops the recording. What has been captured is written up the next time you open the app."
        }
        if writing {
            return "Notes are still being written. The recording is kept, and they are finished the next time you open the app."
        }
        if inbox {
            return "A file from your inbox is still being written up, and quitting stops it. A recording stays in the inbox folder. A PDF has to be added again."
        }
        return nil
    }
}
