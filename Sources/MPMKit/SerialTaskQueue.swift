import Foundation

/// Strictly serial, FIFO execution of async operations.
///
/// Package managers are not safe to run concurrently, so every mutating mpm
/// command goes through one of these. A plain actor is not enough: actors are
/// reentrant at suspension points, so an actor method that `await`s its work
/// can interleave two operations (BrewUI ships that exact bug). Chaining
/// unstructured tasks gives a real FIFO: between reading and replacing
/// `chain` there is no suspension point, so enqueue order is the execution
/// order, and each operation starts only after the previous one finished,
/// whether it succeeded, threw, or was cancelled.
public actor SerialTaskQueue {
    private var chain: Task<Void, Never>?

    public init() {}

    public func enqueue<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = chain
        let task = Task<T, Error> {
            await previous?.value
            return try await operation()
        }
        chain = Task {
            _ = try? await task.value
        }
        return try await task.value
    }
}
