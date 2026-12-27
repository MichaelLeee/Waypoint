//
//  AppLayerTests.swift
//  WaypointCoreTests
//

import Testing
import Yams
@testable import WaypointCore

@Suite("App layer")
struct AppLayerTests {
    private let defaults = "tun:\n  enable: true\n  stack: mixed\n"

    private func result(_ config: String, enabled: Bool) throws -> [String: Any] {
        let text = try AppLayer.apply(tunEnabled: enabled, defaultTun: defaults, to: config)
        return try #require(try Yams.load(yaml: text) as? [String: Any])
    }

    @Test("The toggle wins and other TUN settings stay, in any style")
    func toggle() throws {
        for config in ["tun:\n    enable: false\n    stack: gvisor\n", "tun: {enable: false, stack: gvisor}\n"] {
            let tun = try #require(try result(config, enabled: true)["tun"] as? [String: Any])
            #expect(tun["enable"] as? Bool == true)
            #expect(tun["stack"] as? String == "gvisor")
        }
    }

    @Test("Missing blocks are added, and a user's sniffer is kept")
    func blocks() throws {
        let added = try result("mode: rule", enabled: false)
        #expect((added["tun"] as? [String: Any])?["enable"] as? Bool == false)
        #expect((added["sniffer"] as? [String: Any])?["enable"] as? Bool == true)
        let own = try result("sniffer:\n  enable: false\n", enabled: false)
        #expect((own["sniffer"] as? [String: Any])?["enable"] as? Bool == false)
    }
}
