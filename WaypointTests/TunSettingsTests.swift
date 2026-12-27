//
//  TunSettingsTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@Suite("Enhanced Mode config")
struct TunSettingsTests {
    @Test("Only real addresses count as a DNS override")
    func override() {
        #expect(DNSOverrideCheck.isOverridden(["151.101.1.55"]))
        #expect(!DNSOverrideCheck.isOverridden(["198.18.0.21"]))
        #expect(!DNSOverrideCheck.isOverridden([]))
    }

    @Test("The check is skipped without default-range fake-ip")
    func fakeIPDetection() {
        #expect(DNSOverrideCheck.usesDefaultFakeIP("enhanced-mode: fake-ip"))
        #expect(!DNSOverrideCheck.usesDefaultFakeIP("enhanced-mode: redir-host"))
        #expect(!DNSOverrideCheck.usesDefaultFakeIP("enhanced-mode: fake-ip\n  fake-ip-range: 10.0.0.1/16"))
    }
}
