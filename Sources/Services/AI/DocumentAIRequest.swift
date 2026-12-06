import Foundation

/// Document reading (registration, insurance, road tax) uses the shared document gate.
typealias DocumentAIGate = OnDeviceAIGate

/// One on-device AI request for document reading, with a hard time bound.
enum DocumentAIRequest: Sendable {
    /// Longest wait for the on-device model (user decision: at most 20 seconds). Then the rule-based values are used.
    static let defaultTimeout: Duration = OnDeviceAIRequest.defaultTimeout

    /// The value of `operation`; nil when it throws, when `timeout` passes first, when `gate` is busy, or when
    /// the caller is cancelled. See `OnDeviceAIRequest.perform`.
    static func run<T: Sendable>(
        timeout: Duration = DocumentAIRequest.defaultTimeout,
        gate: DocumentAIGate = .shared,
        _ operation: @escaping @Sendable () async throws -> T
    ) async -> T? {
        try? await OnDeviceAIRequest.perform(timeout: timeout, gate: gate, operation)
    }
}
