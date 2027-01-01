import AVFoundation
import Foundation
import Testing
import os

@testable import LectureKit

/// Audio tests avoid the microphone and the 2 GB model download by default: the
/// file writer and the level meter are the parts with logic in them, and both can
/// be driven with synthesised buffers. The two tests that need real hardware or
/// real models are gated on their availability rather than skipped by hand, so
/// they run on a developer machine and stay quiet in CI.

// MARK: - Helpers

/// A function rather than a global: AVAudioFormat is not Sendable, so a global
/// holding one does not compile under strict concurrency.
private func mono16k() throws -> AVAudioFormat {
    try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
}

private func constantBuffer(
    _ value: Float, frames: AVAudioFrameCount, format: AVAudioFormat
) throws -> AVAudioPCMBuffer {
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    let channel = try #require(buffer.floatChannelData?.pointee)
    for frame in 0..<Int(frames) { channel[frame] = value }
    return buffer
}

private func scratchURL(_ ext: String = "wav") -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "lecturekit-\(UUID().uuidString).\(ext)")
}

// MARK: - Level meter

@Test func silenceMetersAtZero() throws {
    let format = try mono16k()
    #expect(AudioCapture.level(of: try constantBuffer(0, frames: 512, format: format)) == 0)
}

@Test func fullScaleMetersAtOne() throws {
    let format = try mono16k()
    let level = AudioCapture.level(of: try constantBuffer(1, frames: 512, format: format))
    #expect(abs(level - 1) < 0.001)
}

/// Clamped, not wrapped: a buffer that overshoots full scale must still read as
/// "loud" and not push the meter past its own range.
@Test func aboveFullScaleClampsToOne() throws {
    let format = try mono16k()
    #expect(AudioCapture.level(of: try constantBuffer(4, frames: 512, format: format)) == 1)
}

@Test func halfScaleMetersAtHalf() throws {
    let format = try mono16k()
    let level = AudioCapture.level(of: try constantBuffer(-0.5, frames: 512, format: format))
    #expect(abs(level - 0.5) < 0.001)
}

@Test func emptyBufferMetersAtZero() throws {
    let format = try mono16k()
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
    buffer.frameLength = 0  // vDSP over zero elements is undefined; the guard covers it.
    #expect(AudioCapture.level(of: buffer) == 0)
}

// MARK: - File writing

@Test func writesAReadableWavOfTheRightDuration() throws {
    let format = try mono16k()
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let writer = try AudioFileWriter(url: url, format: format)
    for _ in 0..<3 {
        writer.write(try constantBuffer(0.25, frames: 16_000, format: format))
    }
    #expect(abs(writer.duration - 3) < 0.001)
    #expect(writer.close() == url)

    // Reading it back is the real assertion: a file with an unflushed header is
    // present on disk and non-empty but unopenable.
    let readBack = try AVAudioFile(forReading: url)
    #expect(readBack.length == 48_000)
    #expect(readBack.fileFormat.sampleRate == 16_000)
}

/// The tap can outlive `stop()` by a buffer. Writing after close must be a no-op
/// rather than a crash, and must not inflate the reported duration.
@Test func writeAfterCloseIsIgnored() throws {
    let format = try mono16k()
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let writer = try AudioFileWriter(url: url, format: format)
    writer.write(try constantBuffer(0.5, frames: 1_600, format: format))
    writer.close()
    writer.write(try constantBuffer(0.5, frames: 1_600, format: format))
    #expect(abs(writer.duration - 0.1) < 0.001)
}

/// A format mismatch makes `AVAudioFile.write` raise an ObjC exception that Swift
/// cannot catch, so the writer has to reject the buffer itself.
@Test func mismatchedFormatIsDroppedNotFatal() throws {
    let format = try mono16k()
    let other = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let writer = try AudioFileWriter(url: url, format: format)
    writer.write(try constantBuffer(0.5, frames: 1_024, format: other))
    #expect(writer.duration == 0)
    // Losing audio without saying so is how a cut-off lecture gets called saved.
    #expect(writer.failure == "the microphone changed")
    writer.close()
}

@Test func writerFailsOnAnUnwritablePath() throws {
    let format = try mono16k()
    #expect(throws: LectureKitError.self) {
        _ = try AudioFileWriter(
            url: URL(fileURLWithPath: "/nonexistent-directory/out.wav"), format: format
        )
    }
}

// MARK: - Capture

@Test func stoppingWithoutStartingReturnsNil() async {
    let capture = AudioCapture()
    #expect(await capture.stop() == nil)
    #expect(await capture.capturedDuration == 0)
}

/// The only test that touches real hardware. Gated on permission already being
/// granted, because an ungranted run would block on a system dialog forever.
@Test(
    .enabled(if: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized),
    .timeLimit(.minutes(1))
)
func capturesFromTheMicrophone() async throws {
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let buffers = OSAllocatedUnfairLock(initialState: 0)
    let capture = AudioCapture()
    try await capture.start(writingTo: url) { _ in
        buffers.withLock { $0 += 1 }
    }
    try await Task.sleep(for: .milliseconds(600))
    let finished = await capture.stop()

    #expect(finished == url)
    #expect(buffers.withLock { $0 } > 0, "the tee must reach the callback")
    #expect(await capture.capturedDuration > 0.1, "and the file, for roughly the same audio")
    let readBack = try AVAudioFile(forReading: url)
    #expect(readBack.length > 0)
}

// MARK: - Batch transcription

/// Runs only when the models are already cached — downloading them is gigabytes,
/// which no test should decide to do on its own. `say` supplies real speech,
/// since a synthesised tone would legitimately transcribe to nothing.
@Test(.enabled(if: Transcriber.modelsAreCached), .timeLimit(.minutes(2)))
func transcribesAShortSpokenFile() async throws {
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = [
        "--data-format=LEI16@22050", "--file-format=WAVE", "-o", url.path,
        "the derivative of a product is the chain rule",
    ]
    try say.run()
    say.waitUntilExit()
    try #require(say.terminationStatus == 0)

    let text = try await Transcriber.transcribeFile(url)
    #expect(!text.isEmpty)
}

// MARK: - Streaming confirmation

/// Speak `text` into a WAV with `say`, or fail the test.
private func speak(_ text: String, to url: URL) throws {
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = [
        "--data-format=LEI16@22050", "--file-format=WAVE", "-o", url.path, text,
    ]
    try say.run()
    say.waitUntilExit()
    try #require(say.terminationStatus == 0)
}

/// The confirmation bar must stay below every preset FluidAudio ships.
///
/// `SlidingWindowAsrManager()` defaults to 0.85 and the `.streaming` preset is
/// 0.80. A lecture recorded at either confirmed nothing for forty minutes: the
/// live view, course detection and every live pass hang off `confirmedText`, so
/// all three went quiet while the decoder ran normally and the app reported a
/// healthy recording throughout. Deleting the explicit config — it reads like
/// redundant boilerplate — silently restores 0.85, which is why this asserts the
/// bound rather than the exact value.
@Test func confirmationBarIsBelowBothPresets() {
    #expect(Transcriber.asrConfig.confirmationThreshold < 0.80)
}

/// The streaming path yields confirmed text for real speech, end to end.
///
/// Gated on cached models like the batch test: downloading them is gigabytes.
@Test(.enabled(if: Transcriber.modelsAreCached), .timeLimit(.minutes(3)))
func streamingConfirmsRealSpeech() async throws {
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    // Comfortably past `minContextForConfirmation`: nothing is promoted out of
    // volatile before ten seconds have been processed, however clear the speech.
    try speak(
        String(
            repeating: "A vector in R three is an ordered triple of real numbers. ",
            count: 6),
        to: url)

    let transcriber = Transcriber()
    try await transcriber.loadModels()
    try await transcriber.start()

    // Started before any audio is fed. The stream buffers, but taking the first
    // element from a task that is already suspended on it is the shape that does
    // not depend on that.
    let firstConfirmed: Task<String?, Never> = Task {
        for await text in transcriber.confirmedText { return text }
        return nil
    }

    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    while file.framePosition < file.length {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096))
        try file.read(into: buffer)
        guard buffer.frameLength > 0 else { break }
        transcriber.feed(buffer)
    }

    // Closes `confirmedText` whether or not anything was ever confirmed, so the
    // await below cannot hang when this regresses.
    _ = try await transcriber.finish()
    let confirmed = await firstConfirmed.value
    #expect(confirmed?.isEmpty == false)
}

/// `confirmedText` yields the whole transcript so far, not the latest window.
///
/// The contract every consumer relies on: `SessionModel` assigns the yielded
/// string over `transcript` rather than appending to it, and the live pass
/// subtracts a running total from its length to find what is new. Yielding
/// `update.text` — one eleven-second window — satisfied neither. The live view
/// held a single sentence, and the live pass's delta went negative on the second
/// window and stayed there, so no interim notes were ever written for a whole
/// term of lectures. A per-window yield passes
/// `streamingConfirmsRealSpeech` above, which is why this exists separately.
@Test(.enabled(if: Transcriber.modelsAreCached), .timeLimit(.minutes(3)))
func streamedTranscriptAccumulates() async throws {
    let url = scratchURL()
    defer { try? FileManager.default.removeItem(at: url) }

    // Long enough to clear `minContextForConfirmation` and then confirm again:
    // one confirmation cannot tell a growing transcript from a replaced one.
    try speak(
        String(
            repeating: "A vector in R three is an ordered triple of real numbers. ",
            count: 12),
        to: url)

    let transcriber = Transcriber()
    try await transcriber.loadModels()
    try await transcriber.start()

    let collected: Task<[String], Never> = Task {
        var seen: [String] = []
        for await text in transcriber.confirmedText { seen.append(text) }
        return seen
    }

    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    while file.framePosition < file.length {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096))
        try file.read(into: buffer)
        guard buffer.frameLength > 0 else { break }
        transcriber.feed(buffer)
    }

    _ = try await transcriber.finish()
    let yields = await collected.value

    try #require(yields.count >= 2, "needs two confirmations to tell growth from replacement")
    for (earlier, later) in zip(yields, yields.dropFirst()) {
        #expect(later.count >= earlier.count)
        #expect(later.hasPrefix(earlier))
    }
    #expect(yields.last!.count > yields.first!.count)
}
