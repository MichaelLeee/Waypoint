//
//  GroupSwitchLogTests.swift
//  WaypointCoreTests
//

import Foundation
import Testing
@testable import WaypointCore

@Suite("Group switch log")
struct GroupSwitchLogTests {
    @Test("Only a change of node is logged, newest first, up to the limit")
    func switches() {
        var log = GroupSwitchLog(limit: 2)
        for node in ["a", "a", "b", "c", "d"] {
            log.record(["Auto": node], at: Date(timeIntervalSince1970: 0))
        }
        #expect(log.switches.map(\.to) == ["d", "c"])
        #expect(log.switches.first?.from == "c")
    }

    @Test("Failed tests are named")
    func latency() {
        #expect(GroupSwitchLog.latencySummary([1, 2, 0, 4], count: 3) == "2 · fail · 4 ms")
        #expect(GroupSwitchLog.latencySummary([]) == "not tested yet")
    }
}
