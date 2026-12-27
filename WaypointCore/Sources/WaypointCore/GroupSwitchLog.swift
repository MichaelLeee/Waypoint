//
//  GroupSwitchLog.swift
//  WaypointCore
//

import Foundation

/// Remembers when an automatic proxy group moved to another node.
public struct GroupSwitchLog: Sendable {
    public struct Switch: Equatable, Sendable {
        public let group: String
        public let from: String
        public let to: String
        public let at: Date
    }

    /// Newest first.
    public private(set) var switches: [Switch] = []
    private var current: [String: String] = [:]
    private let limit: Int

    public init(limit: Int = 10) {
        self.limit = limit
    }

    /// Takes the node each group uses now. A group seen for the first time is
    /// only remembered.
    public mutating func record(_ selected: [String: String], at date: Date) {
        for (group, node) in selected.sorted(by: { $0.key < $1.key }) {
            if let old = current[group], old != node {
                switches.insert(Switch(group: group, from: old, to: node, at: date), at: 0)
            }
            current[group] = node
        }
        switches = Array(switches.prefix(limit))
    }

    /// The latest tests, oldest first. A delay of 0 is a failed test.
    public static func latencySummary(_ delays: [Int], count: Int = 5) -> String {
        guard !delays.isEmpty else { return "not tested yet" }
        let recent = delays.suffix(count).map { $0 > 0 ? String($0) : "fail" }
        return recent.joined(separator: " · ") + " ms"
    }
}
