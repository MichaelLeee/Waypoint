//
//  StatusSummaryTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@Suite("Status panel")
struct StatusSummaryTests {
    private func state(enhanced: Bool, lookup: [String], proxyAnswers: Bool = true) -> DiagnosticsReport.State {
        DiagnosticsReport.State(appVersion: "1", coreRunning: true, coreRunsAsRoot: true,
                                enhancedMode: enhanced, systemProxy: true, controllerPort: "9090",
                                proxyPort: 7890, proxyPortAnswers: proxyAnswers, dnsPortAnswers: true,
                                lookup: lookup, lastStartError: nil)
    }

    private func level(_ title: String, _ state: DiagnosticsReport.State) -> StatusSummary.Level? {
        StatusSummary.rows(for: state).first { $0.title == title }?.level
    }

    @Test("DNS must match Enhanced Mode")
    func dns() {
        #expect(level("DNS", state(enhanced: true, lookup: ["198.18.0.4"])) == .good)
        #expect(level("DNS", state(enhanced: true, lookup: ["151.101.1.55"])) == .problem)
        #expect(level("DNS", state(enhanced: false, lookup: ["198.18.0.4"])) == .problem)
        #expect(level("DNS", state(enhanced: false, lookup: ["151.101.1.55"])) == .inactive)
    }

    @Test("A dead proxy port is a problem")
    func deadPort() {
        let dead = state(enhanced: false, lookup: ["151.101.1.55"], proxyAnswers: false)
        #expect(level("System proxy", dead) == .problem)
    }
}
