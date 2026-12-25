//
//  SerialOperations.swift
//  Waypoint
//

/// Runs async operations one at a time, in the order they were added.
/// An operation must not await one it adds itself: that would never finish.
@MainActor
final class SerialOperations {
    private var tail: Task<Void, Never>?

    @discardableResult
    func add(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        tail = task
        return task
    }
}
