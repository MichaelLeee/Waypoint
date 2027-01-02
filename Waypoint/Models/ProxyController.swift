//
//  ProxyController.swift
//  Waypoint
//

/// What the controller drives. The app does the work; the controller decides
/// when, so that two lifecycle changes never overlap.
@MainActor
protocol ProxyEngine: AnyObject {
    /// Starts the core if needed and reports whether it is running.
    func performStart() async -> Bool
    func stopCore()
    /// Returns what went wrong, or nil.
    func performReload(configName: String?, showNotification: Bool) async -> String?
}

/// The one record of what was asked for and what is actually happening, and
/// the only place that starts, restarts and reloads the core.
@MainActor
final class ProxyController {
    static let shared = ProxyController(engine: { AppDelegate.shared }) {
        await AppDelegate.shared.diagnosticsState()
    }

    /// Lifecycle changes run through here, one at a time.
    let operations = SerialOperations()
    private let engine: @MainActor () -> (any ProxyEngine)?

    /// Nil until the first look.
    private(set) var state: DiagnosticsReport.State?
    private let gather: @MainActor () async -> DiagnosticsReport.State
    private var inFlight: Task<DiagnosticsReport.State, Never>?

    init(engine: @escaping @MainActor () -> (any ProxyEngine)? = { nil },
         gather: @escaping @MainActor () async -> DiagnosticsReport.State) {
        self.engine = engine
        self.gather = gather
    }

    func start() {
        operations.add { [self] in
            _ = await engine()?.performStart()
        }
    }

    /// Queued behind whatever is running, and returns when done.
    func restart() async {
        await operations.add { [self] in
            _ = await restartInTurn()
        }.value
    }

    /// Only call from inside an `operations` operation.
    func restartInTurn() async -> Bool {
        guard let engine = engine() else { return false }
        engine.stopCore()
        return await engine.performStart()
    }

    func reload(configName: String?, showNotification: Bool, completion: ((String?) -> Void)?) {
        operations.add { [self] in
            guard let engine = engine() else { return }
            completion?(await engine.performReload(configName: configName, showNotification: showNotification))
        }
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
