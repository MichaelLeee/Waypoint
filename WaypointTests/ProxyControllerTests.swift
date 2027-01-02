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

@MainActor
private final class FakeEngine: ProxyEngine {
    var calls: [String] = []

    func performStart() async -> Bool {
        calls.append("start begin")
        try? await Task.sleep(nanoseconds: 20_000_000)
        calls.append("start end")
        return true
    }

    func stopCore() { calls.append("stop") }

    func performReload(configName: String?, showNotification: Bool) async -> String? {
        calls.append("reload \(configName ?? "current")")
        return "bad file"
    }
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

    @Test("Start, reload and restart run one after another")
    func lifecycle() async {
        let fake = FakeEngine()
        let controller = ProxyController(engine: { fake }) {
            DiagnosticsReport.State(appVersion: "1", coreRunning: true, coreRunsAsRoot: false,
                                    enhancedMode: false, systemProxy: false, controllerPort: "9090",
                                    proxyPort: 7890, proxyPortAnswers: true, dnsPortAnswers: false,
                                    lookup: [], lastStartError: nil)
        }
        var errors: [String?] = []
        controller.start()
        controller.reload(configName: "a", showNotification: false) { errors.append($0) }
        await controller.restart()
        #expect(fake.calls == ["start begin", "start end", "reload a", "stop", "start begin", "start end"])
        #expect(errors == ["bad file"])
    }
}
