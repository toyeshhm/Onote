import AVFoundation
import Foundation
import Testing

@testable import LectureKit

/// A throwaway `claude` on disk: the CLI's JSON shape, or its failure.
private struct Bench {
    let root: URL
    let store: RecordingStore
    var settings: Settings

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "lecturekit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = RecordingStore(root: root.appending(path: "Recordings"))
        settings = Settings(vault: root.appending(path: "vault"), keepAudio: false)
    }

    func claude(_ body: String) throws -> ClaudeRunner {
        let url = root.appending(path: "claude-\(UUID().uuidString)")
        try "#!/bin/sh\ncat >/dev/null\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return ClaudeRunner(claudePath: url)
    }

    var working: ClaudeRunner {
        get throws { try claude(###"echo '{"result":"## Heaps\\n- sift down"}'"###) }
    }
    var signedOut: ClaudeRunner {
        get throws { try claude("echo 'Not logged in' >&2; exit 1") }
    }

    func record() throws -> (Recording, RecordingClaim) {
        let (recording, claim) = try store.create()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let writer = try AudioFileWriter(url: recording.audio, format: format)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        buffer.frameLength = 16_000
        writer.write(buffer)
        writer.close()
        return (recording, claim)
    }

    func finisher(
        _ claude: ClaudeRunner,
        transcribe: @escaping @Sendable (URL) async throws -> String = { _ in "a heap is a tree" }
    ) -> LectureFinisher {
        LectureFinisher(store: store, claude: claude, transcribe: transcribe)
    }

    func audioSurvives(_ recording: Recording) -> Bool {
        FileManager.default.fileExists(atPath: recording.audio.path)
    }
}

private func contents(_ url: URL?) throws -> String {
    try String(contentsOf: try #require(url), encoding: .utf8)
}

@Suite struct LectureFinisherTests {
    @Test func theRecordingGoesOnlyOnceTheFinalNoteIsOnDisk() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()

        let result = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        #expect(result.failure == nil)
        #expect(try contents(result.path).contains("sift down"))
        #expect(result.note.duration == 1)
        #expect(!bench.audioSurvives(recording))
    }

    @Test func aFailedNotesPassKeepsTheRecordingAndARetryFinishesIt() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()

        let first = await bench.finisher(try bench.signedOut)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)

        guard case .notes(let why) = first.failure else {
            Issue.record("expected a notes failure, got \(String(describing: first.failure))")
            return
        }
        #expect(why as? LectureKitError == .claudeNotLoggedIn)
        #expect(bench.audioSurvives(recording))
        #expect(try contents(first.path).contains("a heap is a tree"))

        let retry = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        #expect(retry.failure == nil)
        #expect(retry.path == first.path, "the same note is finished, not a second one")
        #expect(!bench.audioSurvives(recording))
    }

    @Test func anEmptyReplyIsNotAFinishedNote() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()

        let result = await bench.finisher(try bench.claude(#"echo '{"result":" \n"}'"#))
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        guard case .notes = result.failure else {
            Issue.record("expected a notes failure, got \(String(describing: result.failure))")
            return
        }
        #expect(bench.audioSurvives(recording))
    }

    @Test func aNoteInASecondVaultIsNotOverwrittenEither() throws {
        var bench = try Bench()
        bench.settings.mirrors = [MirrorTarget(vault: bench.root.appending(path: "second"))]
        var note = LectureNote(date: "2026-01-02", course: "CS")
        let theirs = bench.settings.mirrors[0].noteURL(
            course: note.course, date: note.date, topic: note.topic)
        try FileManager.default.createDirectory(
            at: theirs.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "theirs".write(to: theirs, atomically: true, encoding: .utf8)

        let topic = note.topic
        note.avoidOtherNotes(in: bench.settings)
        #expect(note.topic == "\(topic) 2")
    }

    @Test func aFailedTranscriptionKeepsTheRecording() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()

        let result = await bench.finisher(try bench.working) { _ in
            throw LectureKitError.modelsUnavailable("offline")
        }.finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        guard case .transcription = result.failure else {
            Issue.record("expected a transcription failure")
            return
        }
        #expect(bench.audioSurvives(recording))
    }

    @Test func silenceIsSaidSoAndKept() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()

        let result = await bench.finisher(try bench.working) { _ in "" }
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        guard case .noSpeech = result.failure else {
            Issue.record("expected no speech")
            return
        }
        #expect(bench.audioSurvives(recording))
    }

    @Test func audioCutShortNeverReplacesTheLiveTranscriptOrSaysSaved() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()
        var note = bench.store.note(for: recording)
        note.transcript = "FIRSTHALF SECONDHALF"
        try bench.store.setAudioLoss(.partial, for: recording)

        let result = await bench.finisher(try bench.working) { _ in "FIRSTHALF" }
            .finish(recording, note: note, settings: bench.settings)

        guard case .incompleteAudio = result.failure else {
            Issue.record("expected incomplete audio, got \(String(describing: result.failure))")
            return
        }
        let path = try #require(result.path)
        #expect(try contents(path).contains("SECONDHALF"))
        #expect(try contents(path).contains("sift down"))
        #expect(bench.audioSurvives(recording))

        // Offered again at every launch: the user's later edits stay the only copy.
        try await Task.sleep(for: .milliseconds(20))
        try "edited in Obsidian".write(to: path, atomically: true, encoding: .utf8)
        let again = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        guard case .incompleteAudio = again.failure else {
            Issue.record("expected incomplete audio again")
            return
        }
        let folder = path.deletingLastPathComponent().path
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).count == 1)
        #expect(try contents(path) == "edited in Obsidian")
        #expect(bench.audioSurvives(recording))
    }

    @Test(arguments: [false, true])
    func silenceLeavesNoEmptyNoteUnlessTheUserWroteInIt(edited: Bool) async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()
        // What pressing record does.
        var note = bench.store.note(for: recording)
        let path = try VaultWriter().save(&note, settings: bench.settings)
        try bench.store.save(note, for: recording)
        if edited {
            try await Task.sleep(for: .milliseconds(20))
            try "my own words".write(to: path, atomically: true, encoding: .utf8)
        }

        for _ in 0..<2 {
            let result = await bench.finisher(try bench.working) { _ in "" }
                .finish(recording, note: note, settings: bench.settings)
            note = result.note
        }
        _ = claim

        #expect(FileManager.default.fileExists(atPath: path.path) == edited)
        if edited { #expect(try contents(path) == "my own words") }
    }

    @Test func aFullVaultKeepsTheRecording() async throws {
        var bench = try Bench()
        let disk = try TinyDisk(megabytes: 3)
        bench.settings = Settings(vault: disk.mount.appending(path: "vault"))
        try FileManager.default.createDirectory(
            at: bench.settings.lectureDirectory(course: unsortedFolder),
            withIntermediateDirectories: true)
        try disk.fill()
        let (recording, claim) = try bench.record()

        let result = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        guard case .vault = result.failure else {
            Issue.record("expected a vault failure, got \(String(describing: result.failure))")
            return
        }
        #expect(bench.audioSurvives(recording))
        #expect(bench.store.note(for: recording).finalNotes != nil, "the paid-for notes are kept")
    }

    @Test func keptAudioLandsBesideTheNoteWithoutReplacingAnother() async throws {
        var bench = try Bench()
        bench.settings.keepAudio = true
        let directory = bench.settings.lectureDirectory(course: unsortedFolder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let earlier = directory.appending(path: "2026-09-01 — Lecture.wav")
        try Data("earlier lecture".utf8).write(to: earlier)
        let (recording, claim) = try bench.record()
        var note = bench.store.note(for: recording)
        note.date = "2026-09-01"

        let result = await bench.finisher(try bench.working)
            .finish(recording, note: note, settings: bench.settings)
        _ = claim

        #expect(result.failure == nil)
        #expect(try Data(contentsOf: earlier) == Data("earlier lecture".utf8))
        #expect(
            FileManager.default.fileExists(
                atPath: directory.appending(path: "2026-09-01 — Lecture 2.wav").path))
        #expect(!bench.audioSurvives(recording))
    }

    @Test func aFailedAudioMoveKeepsTheRecordingAndARetryNeedsNoSecondModelCall() async throws {
        var bench = try Bench()
        let disk = try TinyDisk(megabytes: 3)
        bench.settings = Settings(vault: disk.mount.appending(path: "vault"), keepAudio: true)
        let (recording, claim) = try bench.record()
        // Room for the note, none for eight megabytes of audio.
        let handle = try FileHandle(forWritingTo: recording.audio)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(count: 8 << 20))
        try handle.close()

        let first = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)

        guard case .audioMove = first.failure else {
            Issue.record("expected a move failure, got \(String(describing: first.failure))")
            return
        }
        #expect(bench.audioSurvives(recording))
        let path = try #require(first.path)
        #expect(
            !FileManager.default.fileExists(
                atPath: path.deletingPathExtension().appendingPathExtension("wav").path),
            "no half-copied audio is left behind")

        bench.settings.keepAudio = false
        let retry = await bench.finisher(try bench.signedOut)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        #expect(retry.failure == nil)
        #expect(retry.path == path)
    }

    @Test func aRetryNeverTakesAnotherLecturesNote() async throws {
        let bench = try Bench()
        let (recording, claim) = try bench.record()
        let first = await bench.finisher(try bench.signedOut)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        let path = try #require(first.path)
        // A second lecture, or the user, has since written that file.
        try await Task.sleep(for: .milliseconds(20))
        try "someone else's words".write(to: path, atomically: true, encoding: .utf8)

        let retry = await bench.finisher(try bench.working)
            .finish(recording, note: bench.store.note(for: recording), settings: bench.settings)
        _ = claim

        #expect(retry.failure == nil)
        #expect(retry.path != path)
        #expect(try contents(path) == "someone else's words")
    }

    @Test func quittingIsQuestionedOnlyWhileThereIsSomethingToLose() {
        #expect(QuitWarning.message(recording: false, writing: false, inbox: false) == nil)
        #expect(QuitWarning.message(recording: true, writing: false, inbox: true)?.contains("recording") == true)
        #expect(QuitWarning.message(recording: false, writing: true, inbox: true)?.contains("written") == true)
        #expect(QuitWarning.message(recording: false, writing: false, inbox: true)?.contains("inbox") == true)
    }
}
