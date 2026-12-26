//
//  NetworkRestoreTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@MainActor
private final class FakeNetwork: NetworkRestoreEnvironment {
    var calls: [String] = []

    func turnOffEnhancedModeSetting() { calls.append("enhanced off") }
    func turnOffSystemProxy() { calls.append("proxy off") }
    func restoreDNS() async { calls.append("restore dns") }
    func restartCoreInTurn() async { calls.append("restart") }
}

@Suite("Restore network")
@MainActor
struct NetworkRestoreTests {
    @Test("Proxy and DNS are undone before the core is touched")
    func order() async {
        let fake = FakeNetwork()
        await NetworkRestore.run(in: fake)
        #expect(fake.calls == ["enhanced off", "proxy off", "restore dns", "restart"])
    }
}
