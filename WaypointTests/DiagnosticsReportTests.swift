//
//  DiagnosticsReportTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@Suite("Diagnostics report")
struct DiagnosticsReportTests {
    @Test("Secrets, hosts and addresses are removed")
    func redaction() {
        let line = #"secret: abc123 dial node.example.com 203.0.113.9:443 https://sub.example.org/x?t=1 /Users/alice/a"#
        let result = DiagnosticsReport.redact(line)
        for leak in ["abc123", "example.com", "203.0.113.9", "example.org", "alice"] {
            #expect(!result.contains(leak))
        }
    }

    @Test("Local addresses and file names stay readable")
    func keepsUsefulDetail() {
        let line = "127.0.0.1:7890 198.18.0.1 DynamicV.yaml Logger.swift"
        #expect(DiagnosticsReport.redact(line) == line)
    }

    @Test("Only a port 53 listener is blanked")
    func clearingListener() {
        #expect(DNSOverrideCheck.clearingListener(in: "dns:\n  listen: 127.0.0.1:53\n  ipv6: false")
            == "dns:\n  listen: \"\"\n  ipv6: false")
        #expect(DNSOverrideCheck.clearingListener(in: "dns:\n  listen: 127.0.0.1:5353") == nil)
    }

    @Test("Browsing lines are left out")
    func onlyProblems() {
        let log = "level=info msg=visited\nlevel=error msg=broken"
        #expect(DiagnosticsReport.problems(in: log) == "level=error msg=broken")
        #expect(DiagnosticsReport.problems(in: "level=info msg=ok") == "none")
    }
}
