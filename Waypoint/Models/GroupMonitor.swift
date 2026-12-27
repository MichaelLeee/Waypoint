//
//  GroupMonitor.swift
//  Waypoint
//

import Foundation
import WaypointCore
import WaypointNetworking

/// Watches the automatic proxy groups while the app runs.
@MainActor
final class GroupMonitor {
    struct Group: Identifiable {
        let id: String
        let node: String
        let latency: String
    }

    static let shared = GroupMonitor()

    private(set) var groups: [Group] = []
    private(set) var log = GroupSwitchLog()
    private var task: Task<Void, Never>?

    func start() {
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                // Infrequent on purpose: it runs all the time.
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    func refresh() async {
        guard ConfigManager.shared.isRunning,
              let data = await ApiClient.shared.getMergedProxyData() else {
            groups = []
            return
        }
        groups = data.proxies.filter(\.type.isAutoGroup).compactMap { group in
            guard let node = group.now else { return nil }
            let delays = data.proxiesMap[node]?.history.map(\.delay) ?? []
            return Group(id: group.name, node: node, latency: GroupSwitchLog.latencySummary(delays))
        }
        log.record(Dictionary(groups.map { ($0.id, $0.node) }, uniquingKeysWith: { first, _ in first }),
                   at: Date())
    }
}
