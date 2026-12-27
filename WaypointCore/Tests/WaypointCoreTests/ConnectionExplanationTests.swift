//
//  ConnectionExplanationTests.swift
//  WaypointCoreTests
//

import Testing
@testable import WaypointCore

@Suite("Connection explanation")
struct ConnectionExplanationTests {
    @Test("A named host shows its rule and path")
    func named() {
        let lines = ConnectionExplanation.lines(host: "a.test", destinationIP: "1.2.3.4",
                                                rule: "DomainSuffix", rulePayload: "test",
                                                chains: ["Node 1", "Proxy"])
        #expect(lines == ["Destination: a.test", "Matched rule: DomainSuffix (test)", "Path: Proxy → Node 1"])
    }

    @Test("A bare address explains why domain rules missed")
    func addressOnly() {
        let lines = ConnectionExplanation.lines(host: "", destinationIP: "1.2.3.4",
                                                rule: "Match", rulePayload: "", chains: [])
        #expect(lines.count == 4)
        #expect(lines.last?.contains("domain rules could not match") == true)
    }
}
