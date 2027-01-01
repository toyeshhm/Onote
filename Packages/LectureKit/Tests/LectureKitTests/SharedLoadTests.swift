import Foundation
import Testing
import os

@testable import LectureKit

/// Stands for the model download: counts how often it is really started.
private final class Source: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (started: 0, heard: [Int]()))
    var started: Int { state.withLock { $0.started } }
    var heard: [Int] { state.withLock { $0.heard } }
    func begin() -> Int { state.withLock { $0.started += 1; return $0.started } }
    func hear(_ value: Int) { state.withLock { $0.heard.append(value) } }
}

@Suite struct SharedLoadTests {
    @Test func callersShareOneLoadAndAllHearItsProgress() async throws {
        let source = Source()
        let shared = SharedLoad<String, Int> { report in
            let run = source.begin()
            try await Task.sleep(for: .milliseconds(100))
            report(run * 7)
            return "models"
        }

        async let first = shared.value { source.hear($0) }
        async let second = shared.value { source.hear($0) }
        let values = try await [first, second]

        #expect(values == ["models", "models"])
        #expect(source.started == 1)
        #expect(source.heard == [7, 7])
        #expect(try await shared.value() == "models")
        #expect(source.started == 1)
    }

    @Test func aFailedLoadIsRetriedByTheNextCaller() async throws {
        let source = Source()
        let shared = SharedLoad<String, Int> { _ in
            if source.begin() == 1 { throw LectureKitError.modelsUnavailable("offline") }
            return "models"
        }

        await #expect(throws: LectureKitError.self) { try await shared.value() }
        #expect(try await shared.value() == "models")
        #expect(source.started == 2)
    }

    @Test func cancellingStopsTheLoadAndLeavesItRetryable() async throws {
        let source = Source()
        let shared = SharedLoad<String, Int> { _ in
            if source.begin() == 1 { try await Task.sleep(for: .seconds(60)) }
            return "models"
        }
        let waiting = Task { try await shared.value() }
        while source.started == 0 { await Task.yield() }

        await shared.cancel()

        await #expect(throws: CancellationError.self) { try await waiting.value }
        #expect(try await shared.value() == "models")
    }
}
