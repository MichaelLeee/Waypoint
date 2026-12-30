//
//  ConfigCompletenessTests.swift
//  WaypointCoreTests
//

import Testing
@testable import WaypointCore

@Suite("Config completeness")
struct ConfigCompletenessTests {
    @Test("A cut off or misspelled file names what is missing")
    func incomplete() {
        #expect(ConfigCompleteness.missing(in: "port: 7890\nmode: rule\n").count == 2)
        #expect(ConfigCompleteness.missing(in: "proxies:\n- {name: a}\nrulez:\n- MATCH,DIRECT\n") == ["rules"])
    }

    @Test("Providers count as servers")
    func complete() {
        let text = "proxy-providers:\n  p: {type: http}\nrules:\n- MATCH,DIRECT\n"
        #expect(ConfigCompleteness.missing(in: text).isEmpty)
    }
}
