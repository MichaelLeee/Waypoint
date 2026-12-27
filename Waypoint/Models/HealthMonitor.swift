//
//  HealthMonitor.swift
//  Waypoint
//

import AppKit
import WaypointCore

/// Compares what was asked for with what is happening, and logs the difference.
/// It changes nothing: the log has to show no false alarms before any repair.
@MainActor
final class HealthMonitor {
    static let shared = HealthMonitor()

    private var tracker = HealthTracker()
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
    }
}
