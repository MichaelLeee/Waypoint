//
//  TunSettingsTests.swift
//  WaypointTests
//

import Testing
import WaypointCore
@testable import Waypoint

@Suite("Enhanced Mode config")
struct TunSettingsTests {
    private let userBlock = """
    mode: rule
    tun:
      # enable: true
      enable: false
      stack: gvisor
    rules:
      - MATCH,DIRECT
    """

    @Test("The toggle overrides enable and keeps other settings")
    func togglesEnable() {
        let result = TunConfig.settingTun(enabled: true, in: userBlock)
        #expect(result.contains("  enable: true"))
        #expect(!result.contains("  enable: false"))
        #expect(result.contains("  stack: gvisor"))
        #expect(result.contains("  - MATCH,DIRECT"))
    }

    @Test("A missing tun block is added")
    func addsBlock() {
        let result = TunConfig.settingTun(enabled: false, in: "mode: rule")
        #expect(result.contains("tun:"))
        #expect(result.contains("enable: false"))
    }

    @Test("A sniffer is added only when the config has none")
    func sniffer() {
        #expect(TunConfig.addingSniffer(to: "mode: rule").contains("\nsniffer:\n"))
        let own = "sniffer:\n  enable: false"
        #expect(TunConfig.addingSniffer(to: own) == own)
    }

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
