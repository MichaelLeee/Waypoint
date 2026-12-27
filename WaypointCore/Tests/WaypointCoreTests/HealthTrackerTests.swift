//
//  HealthTrackerTests.swift
//  WaypointCoreTests
//

import Testing
@testable import WaypointCore

@Suite("Health tracker")
struct HealthTrackerTests {
    @Test("A problem is reported once, after two sightings, then its recovery")
    func confirmAndRecover() {
        var tracker = HealthTracker()
        #expect(tracker.record(["DNS": "elsewhere"]).confirmed.isEmpty)
        #expect(tracker.record(["DNS": "elsewhere"]).confirmed == ["DNS: elsewhere"])
        #expect(tracker.record(["DNS": "elsewhere"]).confirmed.isEmpty)
        #expect(tracker.record([:]).recovered == ["DNS"])
    }

    @Test("A passing blip is ignored")
    func blip() {
        var tracker = HealthTracker()
        _ = tracker.record(["Core": "Not running"])
        #expect(tracker.record([:]).recovered.isEmpty)
    }
}
