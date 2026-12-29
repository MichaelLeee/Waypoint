//
//  HealthMonitor.swift
//  Waypoint
//

import AppKit
import WaypointCore

/// Compares what was asked for with what is happening, and logs the difference.
/// It repairs a stopped core and dead proxy ports, and only logs the rest.
/// Turn repairs off with `defaults write org.waypnt.waypoint autoRepair -bool false`.
@MainActor
final class HealthMonitor {
    static let shared = HealthMonitor()

    private var tracker = HealthTracker()
    private var planner = RepairPlanner()
    private var task: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    func start() {
        schedule(after: 60)
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            // Give the network time to come back before looking.
            Task { @MainActor in HealthMonitor.shared.schedule(after: 15) }
        }
    }

    private func schedule(after seconds: UInt64) {
        task?.cancel()
        task = Task { [weak self] in
            var delay = seconds
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.check()
                delay = 60
            }
        }
    }

    private func check() async {
        let rows = StatusSummary.rows(for: await AppDelegate.shared.diagnosticsState())
        // A past start error is history, not a current fault.
        let problems = rows.filter { $0.level == .problem && $0.title != "Last start error" }
        let report = tracker.record(Dictionary(problems.map { ($0.title, $0.value) },
                                               uniquingKeysWith: { first, _ in first }))
        for line in report.confirmed {
            Logger.log("[health] problem: \(line)", level: .warning)
        }
        for title in report.recovered {
            Logger.log("[health] recovered: \(title)", level: .warning)
        }
        guard UserDefaults.standard.object(forKey: "autoRepair") as? Bool ?? true else { return }
        let titles = report.confirmed.map { String($0.prefix { $0 != ":" }) }
        if let action = planner.plan(problems: titles, now: Date()) {
            await repair(action)
        }
    }

    /// Queued with starts and reloads, so it cannot interrupt one.
    private func repair(_ action: RepairPlanner.Action) async {
        let app = AppDelegate.shared
        await app.proxyOperations.add {
            switch action {
            case .restartCore:
                guard !ConfigManager.shared.isRunning else { return }
                // Restarting cannot fix a broken config: say so instead.
                let name = ConfigManager.selectConfigName
                if let invalid = await app.validateConfig(named: name) {
                    Logger.log("[health] not restarting, config is invalid: \(invalid)", level: .warning)
                    UpdateConfigAction.showError(text: invalid, configName: name)
                    return
                }
                Logger.log("[health] restarting the core", level: .warning)
                _ = await app.restartCore()
            case .reopenProxyPort:
                Logger.log("[health] reopening the proxy port", level: .warning)
                await app.ensureProxyPort()
            }
        }.value
    }
}
