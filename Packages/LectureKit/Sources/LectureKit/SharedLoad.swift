import Foundation
import os

/// One load, however many ask for it.
///
/// The model download was started separately by the launch warm-up, the first-run
/// sheet and the final transcription pass, all writing into one cache. Callers
/// now join the run in flight and hear its progress; a success is kept, and a
/// failure is forgotten so that asking again tries again.
public actor SharedLoad<Value: Sendable, Progress: Sendable> {
    public typealias Report = @Sendable (Progress) -> Void

    private let load: @Sendable (@escaping Report) async throws -> Value
    private var task: Task<Value, any Error>?
    private let listeners = OSAllocatedUnfairLock(initialState: [UUID: Report]())

    public init(_ load: @escaping @Sendable (@escaping Report) async throws -> Value) {
        self.load = load
    }

    public func value(onProgress: Report? = nil) async throws -> Value {
        let id = UUID()
        if let onProgress { listeners.withLock { $0[id] = onProgress } }
        defer { listeners.withLock { $0[id] = nil } }

        let current = task ?? start()
        do {
            return try await current.value
        } catch {
            if task == current { task = nil }
            throw error
        }
    }

    /// Stops the run in flight, for everyone waiting on it.
    public func cancel() {
        task?.cancel()
        task = nil
    }

    private func start() -> Task<Value, any Error> {
        let load = load
        let listeners = listeners
        let started = Task {
            try await load { progress in
                for report in listeners.withLock({ Array($0.values) }) { report(progress) }
            }
        }
        task = started
        return started
    }
}
