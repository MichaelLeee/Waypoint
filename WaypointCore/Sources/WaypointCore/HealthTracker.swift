//
//  HealthTracker.swift
//  WaypointCore
//

/// Decides which problems are worth reporting. A problem must be seen twice in
/// a row, so that a start or switch in progress is not mistaken for a fault.
public struct HealthTracker: Sendable {
    public struct Report: Equatable, Sendable {
        public var confirmed: [String]
        public var recovered: [String]
    }

    private var seen: [String: Int] = [:]
    private let needed: Int

    public init(needed: Int = 2) {
        self.needed = needed
    }

    /// Takes the problems visible now, keyed by what is wrong.
    public mutating func record(_ problems: [String: String]) -> Report {
        var report = Report(confirmed: [], recovered: [])
        for (key, count) in seen where problems[key] == nil {
            if count >= needed { report.recovered.append(key) }
            seen[key] = nil
        }
        for (key, detail) in problems {
            let count = (seen[key] ?? 0) + 1
            seen[key] = count
            if count == needed { report.confirmed.append("\(key): \(detail)") }
        }
        report.confirmed.sort()
        report.recovered.sort()
        return report
    }
}
