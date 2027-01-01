// A test helper, not part of the app: records a steady tone through the real
// writer until it is killed. See RecordingStoreTests.
import AVFoundation
import Foundation
import LectureKit

let store = RecordingStore(root: URL(fileURLWithPath: CommandLine.arguments[1]))
let (recording, claim) = try store.create()
let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
let writer = try AudioFileWriter(url: recording.audio, format: format)
let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
buffer.frameLength = 4096
for frame in 0..<4096 { buffer.floatChannelData![0][frame] = 0.25 }

// Bounded, so an orphaned probe cannot fill the disk.
for count in 0..<20_000 {
    writer.write(buffer)
    if count == 50 { FileHandle.standardOutput.write(Data("recording\n".utf8)) }
    if count > 50 { usleep(1000) }
}
withExtendedLifetime(claim) {}
