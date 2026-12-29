//
//  RepairPlannerTests.swift
//  WaypointCoreTests
//

import Foundation
import Testing
@testable import WaypointCore

@Suite("Repair planner")
struct RepairPlannerTests {
    @Test("A stopped core is restarted before anything else; DNS is left alone")
    func choice() {
        var planner = RepairPlanner()
        let now = Date(timeIntervalSince1970: 0)
        #expect(planner.plan(problems: ["System proxy", "Core"], now: now) == .restartCore)
        #expect(planner.plan(problems: ["System proxy"], now: now) == .reopenProxyPort)
        #expect(planner.plan(problems: ["DNS"], now: now) == nil)
    }

    @Test("Repairs stop at the limit and resume later")
    func limit() {
        var planner = RepairPlanner(limit: 1, window: 10)
        #expect(planner.plan(problems: ["Core"], now: Date(timeIntervalSince1970: 0)) != nil)
        #expect(planner.plan(problems: ["Core"], now: Date(timeIntervalSince1970: 5)) == nil)
        #expect(planner.plan(problems: ["Core"], now: Date(timeIntervalSince1970: 11)) != nil)
    }
}
