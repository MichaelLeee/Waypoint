//
//  ProxyController.swift
//  Waypoint
//

/// The one record of what was asked for and what is actually happening.
/// First step: it only observes. Starting and stopping move here later.
@MainActor
final class ProxyController {
    static let shared = ProxyController {
        await AppDelegate.shared.diagnosticsState()
    }

    /// Nil until the first look.
    private(set) var state: DiagnosticsReport.State?
    private let gather: @MainActor () async -> DiagnosticsReport.State
    private var inFlight: Task<DiagnosticsReport.State, Never>?

    init(gather: @escaping @MainActor () async -> DiagnosticsReport.State) {
        self.gather = gather
    }

    /// Looks again. Callers that arrive during a look share its answer.
    @discardableResult
    func refresh() async -> DiagnosticsReport.State {
        if let inFlight { return await inFlight.value }
        let task = Task { @MainActor in
            let latest = await gather()
            state = latest
            inFlight = nil
            return latest
        }
        inFlight = task
        return await task.value
    }
}
