//
//  ConfigOverrideTests.swift
//  WaypointCoreTests
//

import Testing
import Yams
@testable import WaypointCore

@Suite("Config override")
struct ConfigOverrideTests {
    private let config = """
    mode: rule
    dns:
      listen: 0.0.0.0:53
      ipv6: false
      nameserver:
      - 8.8.4.4
    proxy-groups:
    - name: 🚀 Direct
      type: select
      proxies: [DIRECT]
    rules:
    - DOMAIN-SUFFIX,example.com,DIRECT
    - MATCH,DIRECT
    """

    private func result(_ override: String) throws -> [String: Any] {
        let text = try ConfigOverride.apply(override, to: config)
        return try #require(try Yams.load(yaml: text) as? [String: Any])
    }

    @Test("Maps merge and lists are replaced")
    func merging() throws {
        let merged = try result("dns:\n  listen: 127.0.0.1:53\n  nameserver:\n  - 94.140.14.14\n")
        let dns = try #require(merged["dns"] as? [String: Any])
        #expect(dns["listen"] as? String == "127.0.0.1:53")
        #expect(dns["ipv6"] as? Bool == false)
        #expect(dns["nameserver"] as? [String] == ["94.140.14.14"])
    }

    @Test("Added rules go first, or just before MATCH")
    func rules() throws {
        let merged = try result("prepend-rules:\n- DOMAIN,a.test,REJECT\nappend-rules:\n- DOMAIN,b.test,REJECT\n")
        #expect(merged["rules"] as? [String] == [
            "DOMAIN,a.test,REJECT", "DOMAIN-SUFFIX,example.com,DIRECT",
            "DOMAIN,b.test,REJECT", "MATCH,DIRECT"
        ])
        #expect(merged["prepend-rules"] == nil)
    }

    @Test("The Enhanced Mode switch keeps control of tun.enable")
    func tunEnable() throws {
        let tun = try #require(try result("tun:\n  enable: true\n  stack: gvisor\n")["tun"] as? [String: Any])
        #expect(tun["enable"] == nil)
        #expect(tun["stack"] as? String == "gvisor")
    }

    // libyaml writes emoji as \U escapes, so compare what a parser reads back.
    @Test("Names with emoji survive, and an empty file changes nothing")
    func unicodeAndEmpty() throws {
        let groups = try #require(try result("mode: global")["proxy-groups"] as? [[String: Any]])
        #expect(groups.first?["name"] as? String == "🚀 Direct")
        #expect(try ConfigOverride.apply("# nothing yet\n", to: config) == config)
    }

    @Test("A repeated key is named in the message")
    func duplicateKey() {
        do {
            _ = try ConfigOverride.apply("dns:\n  enable: true\ndns:\n  ipv6: false\n", to: config)
            Issue.record("expected a failure")
        } catch {
            #expect(error.localizedDescription.contains("dns"))
        }
    }

    @Test("A file that is not a map is refused")
    func refused() {
        #expect(throws: ConfigOverride.Failure.overrideIsNotAMap) {
            try ConfigOverride.apply("- a\n- b\n", to: config)
        }
    }
}
