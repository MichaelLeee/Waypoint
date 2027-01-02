//
//  ProxyControllerTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@MainActor
private final class Counter {
    var looks = 0
}

@Suite("Proxy controller")
@MainActor
struct ProxyControllerTests {
    @Test("Callers at the same time share one look, and later ones look again")
    func sharing() async {
        let counter = Counter()
        let controller = ProxyController {
            counter.looks += 1
            try? await Task.sleep(nanoseconds: 50_000_000)
            return DiagnosticsReport.State(appVersion: "1", coreRunning: true, coreRunsAsRoot: false,
                                           enhancedMode: false, systemProxy: false, controllerPort: "9090",
                                           proxyPort: 7890, proxyPortAnswers: true, dnsPortAnswers: false,
                                           lookup: [], lastStartError: nil)
        }
        async let first = controller.refresh()
        async let second = controller.refresh()
        _ = await (first, second)
        #expect(counter.looks == 1)
        #expect(controller.state?.coreRunning == true)
        await controller.refresh()
        #expect(counter.looks == 2)
    }
}
