import Foundation
import Testing
@testable import Overstint

@Suite("OnDeviceAIRequest")
struct OnDeviceAIRequestTests {
    private static func neverAnswers() async -> Int {
        await withUnsafeContinuation { (_: UnsafeContinuation<Int, Never>) in }
    }

    @Test("Timeout is 20 s everywhere and a stuck gate is taken over after 30 s in total")
    func defaults() {
        #expect(OnDeviceAIRequest.defaultTimeout == .seconds(20))
        #expect(DocumentAIRequest.defaultTimeout == OnDeviceAIRequest.defaultTimeout)
        #expect(OnDeviceAIGate.defaultStaleAfter == .seconds(30))
        #expect(OnDeviceAIGate.defaultStaleAfter > OnDeviceAIRequest.defaultTimeout)
    }

    @Test("Each feature has its own gate; documents keep the shared one")
    func featureGatesAreDistinct() {
        let gates: [OnDeviceAIGate] = [
            .documents, .setupAdvisor, .invoice, .quickEntry, .paddockNote, .garageInsights, .circuitBriefing
        ]
        #expect(Set(gates.map { ObjectIdentifier($0) }).count == 7)
        #expect(OnDeviceAIGate.shared === OnDeviceAIGate.documents)
    }

    @Test("A stuck request throws timedOut at the timeout; the busy gate throws timedOut at once")
    func stuckRequestTimesOut() async {
        let gate = OnDeviceAIGate()
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: AIServiceError.timedOut) {
            try await OnDeviceAIRequest.perform(timeout: .milliseconds(200), gate: gate) {
                await Self.neverAnswers()
            }
        }
        #expect(start.duration(to: clock.now) < .seconds(5))
        #expect(gate.isBusy)
        let second = clock.now
        await #expect(throws: AIServiceError.timedOut) {
            try await OnDeviceAIRequest.perform(timeout: .seconds(30), gate: gate) { 7 }
        }
        #expect(second.duration(to: clock.now) < .seconds(1))
    }

    @Test("A fast request returns its value and frees the gate; an error is rethrown unchanged")
    func fastAndFailingRequests() async throws {
        let gate = OnDeviceAIGate()
        let value = try await OnDeviceAIRequest.perform(timeout: .seconds(5), gate: gate) { 42 }
        #expect(value == 42)
        #expect(!gate.isBusy)
        await #expect(throws: AIServiceError.decodingFailed) {
            try await OnDeviceAIRequest.perform(timeout: .seconds(5), gate: gate) { () async throws -> Int in
                throw AIServiceError.decodingFailed
            }
        }
        #expect(!gate.isBusy)
    }

    @Test("Cancelling the caller ends the wait at once with CancellationError")
    func callerCancellation() async throws {
        let gate = OnDeviceAIGate()
        let clock = ContinuousClock()
        let task = Task {
            try await OnDeviceAIRequest.perform(timeout: .seconds(30), gate: gate) {
                await Self.neverAnswers()
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        let start = clock.now
        task.cancel()
        let result = await task.result
        #expect(start.duration(to: clock.now) < .seconds(5))
        switch result {
        case .success:
            Issue.record("A cancelled request must not return a value")
        case .failure(let error):
            #expect(error is CancellationError)
        }
        #expect(!gate.isBusy)
    }

    @Test("A caller already cancelled never enters the gate")
    func alreadyCancelledCaller() async {
        let gate = OnDeviceAIGate()
        let task = Task { () async throws -> Int in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await OnDeviceAIRequest.perform(timeout: .seconds(30), gate: gate) { 1 }
        }
        let result = await task.result
        #expect((try? result.get()) == nil)
        #expect(!gate.isBusy)
    }

    @Test("A gate held past staleAfter is taken over; a late leave with the old token keeps the new holder")
    func staleLeaseTakeover() async throws {
        let gate = OnDeviceAIGate(staleAfter: .milliseconds(500))
        let first = try #require(gate.tryEnter())
        #expect(gate.tryEnter() == nil)
        try await Task.sleep(for: .milliseconds(700))
        #expect(!gate.isBusy)
        let second = try #require(gate.tryEnter())
        #expect(second != first)
        gate.leave(first)
        #expect(gate.isBusy)
        gate.leave(second)
        #expect(!gate.isBusy)
    }

    @Test("After a stuck request the feature works again once its gate is stale")
    func stuckRequestReleasedWhenStale() async throws {
        let gate = OnDeviceAIGate(staleAfter: .seconds(1))
        await #expect(throws: AIServiceError.timedOut) {
            try await OnDeviceAIRequest.perform(timeout: .milliseconds(100), gate: gate) {
                await Self.neverAnswers()
            }
        }
        await #expect(throws: AIServiceError.timedOut) {
            try await OnDeviceAIRequest.perform(timeout: .seconds(5), gate: gate) { 1 }
        }
        try await Task.sleep(for: .milliseconds(1_200))
        let value = try await OnDeviceAIRequest.perform(timeout: .seconds(5), gate: gate) { 9 }
        #expect(value == 9)
    }

    @Test("A cancelled request frees its gate at once; a retry right after returns its value")
    func cancelThenRetry() async throws {
        let gate = OnDeviceAIGate()
        let task = Task {
            try await OnDeviceAIRequest.perform(timeout: .seconds(30), gate: gate) {
                await Self.neverAnswers()
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(gate.isBusy)
        task.cancel()
        _ = await task.result
        #expect(!gate.isBusy)
        let value = try await OnDeviceAIRequest.perform(timeout: .seconds(5), gate: gate) { 5 }
        #expect(value == 5)
        #expect(!gate.isBusy)
    }
}
