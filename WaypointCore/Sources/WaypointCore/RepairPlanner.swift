//
//  RepairPlanner.swift
//  WaypointCore
//

import Foundation

/// Chooses the repair for confirmed problems. Only the safe ones are here:
/// neither changes what the user asked for.
public struct RepairPlanner: Sendable {
    public enum Action: Equatable, Sendable {
        case restartCore
        case reopenProxyPort
    }

    private var recent: [Date] = []
    private let limit: Int
    private let window: TimeInterval

    public init(limit: Int = 3, window: TimeInterval = 3600) {
        self.limit = limit
        self.window = window
    }

    /// `problems` are the status titles that have just been confirmed. Repairs
    /// stop after `limit` in `window`, so a lasting fault cannot cause a loop.
    public mutating func plan(problems: [String], now: Date) -> Action? {
        let action: Action
        if problems.contains("Core") {
            action = .restartCore
        } else if problems.contains("System proxy") {
            action = .reopenProxyPort
        } else {
            return nil
        }
        recent.removeAll { now.timeIntervalSince($0) >= window }
        guard recent.count < limit else { return nil }
        recent.append(now)
        return action
    }
}
