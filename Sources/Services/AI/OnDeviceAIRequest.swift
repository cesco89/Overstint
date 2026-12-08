import Foundation
import Synchronization

/// Lets one on-device AI request of a feature run at a time. A request abandoned after its timeout keeps the
/// gate until it really ends, or until it is older than `staleAfter`: then a new request takes the gate over,
/// so a generation that never ends blocks its feature for about 30 seconds at most (user decision).
/// A request whose caller is cancelled frees the gate at once.
final class OnDeviceAIGate: Sendable {
    /// Request timeout plus a short margin (user decision: about 30 seconds in total).
    static let defaultStaleAfter: Duration = .seconds(30)

    /// Document reading (registration, insurance, road tax) shares one gate.
    static let documents = OnDeviceAIGate()
    static let setupAdvisor = OnDeviceAIGate()
    static let invoice = OnDeviceAIGate()
    static let quickEntry = OnDeviceAIGate()
    static let paddockNote = OnDeviceAIGate()
    static let garageInsights = OnDeviceAIGate()
    static let circuitBriefing = OnDeviceAIGate()

    /// The document gate, under its earlier name.
    static var shared: OnDeviceAIGate { documents }

    private struct Lease: Sendable {
        let token: UInt64
        let enteredAt: ContinuousClock.Instant
    }

    private struct State: Sendable {
        var lease: Lease?
        var nextToken: UInt64 = 1
    }

    let staleAfter: Duration
    private let state = Mutex(State())

    init(staleAfter: Duration = OnDeviceAIGate.defaultStaleAfter) {
        self.staleAfter = staleAfter
    }

    /// A token when the gate is free or its holder is stale; nil while a request that is not stale still runs.
    func tryEnter() -> UInt64? {
        let now = ContinuousClock.now
        let limit = staleAfter
        return state.withLock { current in
            if let lease = current.lease, lease.enteredAt.duration(to: now) < limit {
                return nil
            }
            let token = current.nextToken
            current.nextToken &+= 1
            current.lease = Lease(token: token, enteredAt: now)
            return token
        }
    }

    /// Frees the gate only while `token` still holds it: a stale request that ends late never frees a newer one.
    func leave(_ token: UInt64) {
        state.withLock { current in
            if current.lease?.token == token {
                current.lease = nil
            }
        }
    }

    /// True while a request that is not stale holds the gate.
    var isBusy: Bool {
        let now = ContinuousClock.now
        let limit = staleAfter
        return state.withLock { current in
            guard let lease = current.lease else { return false }
            return lease.enteredAt.duration(to: now) < limit
        }
    }
}

/// Delivers the first result exactly once. A result that arrives before `wait()` stored its continuation
/// (for example a cancellation) is kept and returned at once.
private final class FirstResult<T: Sendable>: Sendable {
    private struct State: Sendable {
        var continuation: CheckedContinuation<T, any Error>?
        var result: Result<T, any Error>?
        var isDelivered = false
    }

    private let state = Mutex(State())

    func wait() async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            let ready: Result<T, any Error>? = state.withLock { current in
                if let stored = current.result {
                    current.isDelivered = true
                    return stored
                }
                current.continuation = continuation
                return nil
            }
            if let ready {
                continuation.resume(with: ready)
            }
        }
    }

    func deliver(_ result: Result<T, any Error>) {
        let waiting: CheckedContinuation<T, any Error>? = state.withLock { current in
            if current.isDelivered || current.result != nil {
                return nil
            }
            if let continuation = current.continuation {
                current.continuation = nil
                current.isDelivered = true
                return continuation
            }
            current.result = result
            return nil
        }
        waiting?.resume(with: result)
    }
}

/// One on-device AI request with a hard time bound. Every `LanguageModelSession` call of a feature goes
/// through `perform` (documents through `DocumentAIRequest.run`).
enum OnDeviceAIRequest: Sendable {
    /// Longest wait for the on-device model (user decision: 20 seconds everywhere).
    static let defaultTimeout: Duration = .seconds(20)

    /// The value of `operation`, or its error unchanged. Throws `AIServiceError.timedOut` when `timeout` passes
    /// first (even if `operation` ignores cancellation) and at once when `gate` is busy; throws
    /// `CancellationError` as soon as the calling task is cancelled and frees `gate` at once. On timeout the
    /// request runs on in its own task, which is never awaited: it is cancelled and keeps `gate` until it
    /// really ends or the gate becomes stale.
    static func perform<T: Sendable>(
        timeout: Duration = OnDeviceAIRequest.defaultTimeout,
        gate: OnDeviceAIGate,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        guard let token = gate.tryEnter() else {
            throw AIServiceError.timedOut
        }
        let outcome = FirstResult<T>()
        let requestTask = Task {
            do {
                let value = try await operation()
                gate.leave(token)
                outcome.deliver(.success(value))
            } catch {
                gate.leave(token)
                outcome.deliver(.failure(error))
            }
        }
        let timerTask = Task {
            do {
                try await Task.sleep(for: timeout)
            } catch {
                return
            }
            outcome.deliver(.failure(AIServiceError.timedOut))
        }
        defer {
            // No-op when the request already finished; stops a request that honours cancellation.
            requestTask.cancel()
            timerTask.cancel()
        }
        return try await withTaskCancellationHandler {
            try await outcome.wait()
        } onCancel: {
            // The caller gave up: free the feature at once (Phase 5.1). Token-checked, so the request task's
            // late leave never frees a newer holder.
            gate.leave(token)
            outcome.deliver(.failure(CancellationError()))
        }
    }
}
