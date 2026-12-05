import Foundation
import Testing
@testable import Overstint

@Suite("DocumentAIRequest")
struct DocumentAIRequestTests {
    @Test("The document AI wait is 20 seconds")
    func defaultTimeoutIsTwentySeconds() {
        #expect(DocumentAIRequest.defaultTimeout == .seconds(20))
    }

    @Test("A request that never returns and ignores cancellation is abandoned at the timeout")
    func neverReturningRequestTimesOut() async {
        let gate = DocumentAIGate()
        let clock = ContinuousClock()
        let start = clock.now
        let value: Int? = await DocumentAIRequest.run(timeout: .milliseconds(200), gate: gate) {
            await withUnsafeContinuation { (_: UnsafeContinuation<Int, Never>) in }
        }
        #expect(value == nil)
        #expect(start.duration(to: clock.now) < .seconds(5))
        // The stuck request still holds the gate: a later request is skipped at once.
        #expect(gate.isBusy)
        let skipped: Int? = await DocumentAIRequest.run(timeout: .seconds(30), gate: gate) { 7 }
        #expect(skipped == nil)
        #expect(start.duration(to: clock.now) < .seconds(5))
    }

    @Test("A fast request returns its value and frees the gate")
    func fastRequestReturnsValue() async {
        let gate = DocumentAIGate()
        let value: Int? = await DocumentAIRequest.run(timeout: .seconds(5), gate: gate) { 42 }
        #expect(value == 42)
        #expect(!gate.isBusy)
    }

    @Test("A failing request returns nil and frees the gate")
    func failingRequestReturnsNil() async {
        let gate = DocumentAIGate()
        let value: Int? = await DocumentAIRequest.run(timeout: .seconds(5), gate: gate) {
            throw AIServiceError.decodingFailed
        }
        #expect(value == nil)
        #expect(!gate.isBusy)
    }

    @Test("A request that honours cancellation is cancelled after the timeout and frees the gate")
    func cooperativeRequestIsCancelled() async throws {
        let gate = DocumentAIGate()
        let value: Int? = await DocumentAIRequest.run(timeout: .milliseconds(100), gate: gate) {
            try await Task.sleep(for: .seconds(30))
            return 1
        }
        #expect(value == nil)
        var attempts = 0
        while gate.isBusy, attempts < 150 {
            try await Task.sleep(for: .milliseconds(20))
            attempts += 1
        }
        #expect(!gate.isBusy)
    }
}
