//
//  SystemProxyCheckTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@Suite("System proxy check")
struct SystemProxyCheckTests {
    @Test("Off means neither web proxy is enabled")
    func off() {
        #expect(SystemProxyCheck.isOff(["HTTPEnable": 0]))
        #expect(!SystemProxyCheck.isOff(["HTTPEnable": 1]))
        #expect(!SystemProxyCheck.isOff(["HTTPSEnable": 1]))
        #expect(!SystemProxyCheck.isOff(nil))
    }
}
