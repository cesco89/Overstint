import Foundation
import Synchronization

/// Lets one on-device AI document request run at a time. A request abandoned after its timeout keeps the
/// gate until it really ends, so later reads skip the AI instead of waiting behind a stuck generation.
final class DocumentAIGate: Sendable {
    static let shared = DocumentAIGate()

    private let isRunning = Mutex(false)

    init() {}

    /// Takes the gate when it is free. False while an earlier request still runs.
    func tryEnter() -> Bool {
        isRunning.withLock { running in
            if running {
                return false
            }
            running = true
            return true
        }
    }

    func leave() {
        isRunning.withLock { running in
            running = false
        }
    }

    /// True while a request (also one abandoned after its timeout) still runs.
    var isBusy: Bool {
        isRunning.withLock { $0 }
    }
}

/// Resumes a continuation exactly once; later calls do nothing.
private final class ResumeOnce<T: Sendable>: Sendable {
    private let pending: Mutex<CheckedContinuation<T?, Never>?>

    init(_ continuation: CheckedContinuation<T?, Never>) {
        pending = Mutex(continuation)
    }

    func resume(returning value: T?) {
        let continuation: CheckedContinuation<T?, Never>? = pending.withLock { stored in
            let taken = stored
            stored = nil
            return taken
        }
        continuation?.resume(returning: value)
    }
}

/// One on-device AI request for document reading, with a hard time bound.
enum DocumentAIRequest: Sendable {
    /// Longest wait for the on-device model (user decision: at most 20 seconds). Then the rule-based values are used.
    static let defaultTimeout: Duration = .seconds(20)

    /// The value of `operation`; nil when it throws, when `timeout` passes first, or when `gate` is busy.
    /// Returns at the timeout even if `operation` ignores cancellation: the request runs in its own task,
    /// which is never awaited (a task group would wait for it). That task is cancelled and keeps `gate`
    /// until it really ends.
    static func run<T: Sendable>(
        timeout: Duration = DocumentAIRequest.defaultTimeout,
        gate: DocumentAIGate = .shared,
        _ operation: @escaping @Sendable () async throws -> T
    ) async -> T? {
        guard gate.tryEnter() else { return nil }
        var requestTask: Task<Void, Never>?
        var timerTask: Task<Void, Never>?
        let value: T? = await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let once = ResumeOnce(continuation)
            requestTask = Task {
                let result = try? await operation()
                gate.leave()
                once.resume(returning: result)
            }
            timerTask = Task {
                try? await Task.sleep(for: timeout)
                once.resume(returning: nil)
            }
        }
        // No-op when the request already finished; stops a request that honours cancellation.
        requestTask?.cancel()
        timerTask?.cancel()
        return value
    }
}
