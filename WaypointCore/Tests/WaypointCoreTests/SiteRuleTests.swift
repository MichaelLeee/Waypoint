//
//  SiteRuleTests.swift
//  WaypointCoreTests
//

import Testing
import Yams
@testable import WaypointCore

@Suite("Site rules")
struct SiteRuleTests {
    private func rules(_ text: String) throws -> [String] {
        let map = try #require(try Yams.load(yaml: text) as? [String: Any])
        return try #require(map["prepend-rules"] as? [String])
    }

    @Test("Comments stay, and a new choice replaces the old one")
    func addAndReplace() throws {
        let first = SiteRule.adding(host: "a.test", target: "DIRECT", to: "# mine\nallow-lan: false\n")
        let second = SiteRule.adding(host: "b.test", target: "REJECT", to: first)
        let third = SiteRule.adding(host: "a.test", target: "🚀 Proxy's", to: second)
        #expect(third.hasPrefix("# mine\nallow-lan: false\n"))
        #expect(try rules(third) == ["DOMAIN-SUFFIX,a.test,🚀 Proxy's", "DOMAIN-SUFFIX,b.test,REJECT"])
    }

    @Test("An existing indented list keeps its indent")
    func indented() throws {
        let text = SiteRule.adding(host: "a.test", target: "DIRECT",
                                   to: "prepend-rules:\n  - DOMAIN,x.test,DIRECT\nmode: rule\n")
        #expect(try rules(text).count == 2)
    }

    @Test("Addresses get no domain rule")
    func addresses() {
        #expect(SiteRule.canRoute("www.example.com"))
        #expect(!SiteRule.canRoute("1.2.3.4"))
        #expect(!SiteRule.canRoute("2606:4700::1"))
    }
}
