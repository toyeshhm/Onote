import AVFoundation
import Foundation
import Testing

@testable import LectureKit

/// Finds the products directory the test bundle was built into, where SwiftPM
/// puts the probe executable beside it.
private final class Anchor {}

private func scratchDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "lecturekit-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func frames(_ url: URL) throws -> AVAudioFramePosition {
    try AVAudioFile(forReading: url).length
}

/// A real, tiny HFS+ volume, so "the disk is full" is the kernel saying so.
final class TinyDisk {
    let mount: URL
    private let scratch: URL

    init(megabytes: Int) throws {
        scratch = FileManager.default.temporaryDirectory
            .appending(path: "lecturekit-disk-\(UUID().uuidString)", directoryHint: .isDirectory)
        mount = scratch.appending(path: "mnt", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let image = scratch.appending(path: "disk.dmg").path
        try Self.hdiutil(
            "create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", "onotetest", image)
        try Self.hdiutil("attach", image, "-nobrowse", "-mountpoint", mount.path)
    }

    deinit {
        try? Self.hdiutil("detach", mount.path, "-force")
        try? FileManager.default.removeItem(at: scratch)
    }

    /// Take every remaining byte.
    func fill() throws {
        let url = mount.appending(path: "filler")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        var size = 1 << 20
        while size > 0 {
            do { try handle.write(contentsOf: Data(count: size)) } catch { size /= 2 }
        }
    }

    private static func hdiutil(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LectureKitError.captureFailed("hdiutil \(arguments.first ?? "") failed")
        }
    }
}

@Suite struct RecordingStoreTests {
    /// The crash case, for real: a separate process records through the app's own
    /// writer and is killed with SIGKILL part-way.
    @Test(.timeLimit(.minutes(1)))
    func aRecordingWhoseWriterWasKilledIsRecovered() throws {
        let root = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecordingStore(root: root)

        let probe = Process()
        probe.executableURL = Bundle(for: Anchor.self).bundleURL
            .deletingLastPathComponent().appending(path: "RecordingProbe")
        probe.arguments = [root.path]
        let output = Pipe()
        probe.standardOutput = output
        try probe.run()
        defer { if probe.isRunning { probe.terminate() } }

        // The probe speaks once a good stretch of audio is on disk, and carries on.
        #expect(!output.fileHandleForReading.availableData.isEmpty)
        #expect(store.pending().isEmpty, "a recording another process holds is not an orphan")

        kill(probe.processIdentifier, SIGKILL)
        probe.waitUntilExit()

        let orphan = try #require(store.pending().first)
        // The bug: the header of an unclosed WAV says it holds nothing.
        #expect(try frames(orphan.audio) == 0)

        #expect(try WAVRepair.repair(orphan.audio))
        #expect(try frames(orphan.audio) >= 50 * 4096)

        let file = try AVAudioFile(forReading: orphan.audio)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096))
        try file.read(into: buffer, frameCount: 4096)
        #expect(abs(try #require(buffer.floatChannelData?.pointee)[100] - 0.25) < 0.001)

        #expect(try !WAVRepair.repair(orphan.audio), "a sound file is left alone")
    }

    @Test func repairIgnoresAFileThatIsNotAWav() throws {
        let root = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "x.wav")
        try Data("not audio at all".utf8).write(to: url)
        #expect(try !WAVRepair.repair(url))
        #expect(try Data(contentsOf: url) == Data("not audio at all".utf8))
    }

    @Test func aFullDiskIsReportedRatherThanSwallowed() throws {
        let disk = try TinyDisk(megabytes: 3)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let writer = try AudioFileWriter(url: disk.mount.appending(path: "a.wav"), format: format)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        buffer.frameLength = 16_000
        writer.write(buffer)
        #expect(writer.failure == nil)

        for _ in 0..<200 { writer.write(buffer) }

        #expect(writer.failure != nil)
        writer.close()
        _ = try WAVRepair.repair(writer.url)
        #expect(try frames(writer.url) >= 16_000, "what was written before the disk filled survives")
    }

    /// The manifest cannot be rewritten on a full disk, which is when this matters.
    @Test func lostAudioCanBeRecordedOnAFullDisk() throws {
        let disk = try TinyDisk(megabytes: 3)
        let store = RecordingStore(root: disk.mount.appending(path: "Recordings"))
        let (recording, claim) = try store.create()
        _ = claim
        try disk.fill()

        #expect(store.audioLoss(of: recording) == nil)
        try store.setAudioLoss(.partial, for: recording)
        #expect(store.audioLoss(of: recording) == .partial)
        try store.setAudioLoss(.filed, for: recording)
        #expect(store.audioLoss(of: recording) == .filed)
    }

    @Test func theNoteTravelsWithItsRecording() throws {
        let root = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RecordingStore(root: root)
        let (recording, claim) = try store.create()
        _ = claim

        var note = LectureNote(date: "2026-09-01", course: "CS 101", topic: "Heaps")
        note.transcript = "sift down"
        try store.save(note, for: recording)

        #expect(store.note(for: recording) == note)
    }
}
