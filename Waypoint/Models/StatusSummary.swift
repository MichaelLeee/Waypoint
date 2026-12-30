//
//  StatusSummary.swift
//  Waypoint
//

/// Turns the raw state into the rows of the status panel.
enum StatusSummary {
    enum Level: Equatable {
        case good
        case problem
        case inactive
    }

    struct Row: Identifiable, Equatable {
        var title: String
        var value: String
        var level: Level
        var id: String { title }
    }

    static func rows(for state: DiagnosticsReport.State) -> [Row] {
        [core(state), enhancedMode(state), dns(state), systemProxy(state), controller(state), lastError(state)]
    }

    private static func core(_ state: DiagnosticsReport.State) -> Row {
        guard state.coreRunning else {
            return Row(title: "Core", value: "Not running", level: .problem)
        }
        return Row(title: "Core", value: state.coreRunsAsRoot ? "Running as root" : "Running as you", level: .good)
    }

    private static func enhancedMode(_ state: DiagnosticsReport.State) -> Row {
        guard state.enhancedMode else {
            return Row(title: "Enhanced Mode", value: "Off", level: .inactive)
        }
        let working = state.coreRunning && state.coreRunsAsRoot
        return Row(title: "Enhanced Mode", value: working ? "On" : "On, but no root core",
                   level: working ? .good : .problem)
    }

    /// Fake-ip answers are expected only while Enhanced Mode is on.
    private static func dns(_ state: DiagnosticsReport.State) -> Row {
        if state.lookup.isEmpty {
            return Row(title: "DNS", value: "Lookup failed", level: .problem)
        }
        let throughCore = !DNSOverrideCheck.isOverridden(state.lookup)
        if state.enhancedMode {
            return throughCore
                ? Row(title: "DNS", value: "Answered by Waypoint", level: .good)
                : Row(title: "DNS", value: "Answered elsewhere", level: .problem)
        }
        // A fake address with Enhanced Mode off means DNS was not restored.
        return throughCore
            ? Row(title: "DNS", value: "Still pointing at Waypoint", level: .problem)
            : Row(title: "DNS", value: "System default", level: .inactive)
    }

    private static func systemProxy(_ state: DiagnosticsReport.State) -> Row {
        guard state.systemProxy else {
            return Row(title: "System proxy", value: "Off", level: .inactive)
        }
        if state.systemProxyCleared {
            return Row(title: "System proxy", value: "On, but macOS is not using it", level: .problem)
        }
        return state.proxyPortAnswers
            ? Row(title: "System proxy", value: "On, port \(state.proxyPort)", level: .good)
            : Row(title: "System proxy", value: "On, but the port is not answering", level: .problem)
    }

    private static func controller(_ state: DiagnosticsReport.State) -> Row {
        Row(title: "Controller port", value: state.controllerPort.isEmpty ? "None" : state.controllerPort,
            level: state.coreRunning ? .good : .inactive)
    }

    private static func lastError(_ state: DiagnosticsReport.State) -> Row {
        Row(title: "Last start error", value: state.lastStartError ?? "None",
            level: state.lastStartError == nil ? .inactive : .problem)
    }
}
