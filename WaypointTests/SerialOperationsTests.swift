//
//  SerialOperationsTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@MainActor
private final class Log {
    var events: [String] = []
}

@Suite("Serial operations")
@MainActor
struct SerialOperationsTests {
    @Test("A slow operation finishes before the next one starts")
    func noOverlap() async {
        let queue = SerialOperations()
        let log = Log()
        queue.add {
            log.events.append("first start")
            try? await Task.sleep(nanoseconds: 50_000_000)
            log.events.append("first end")
        }
        let last = queue.add { log.events.append("second") }
        await last.value
        #expect(log.events == ["first start", "first end", "second"])
    }

    @Test("An operation can queue a follow-up without waiting for it")
    func followUp() async {
        let queue = SerialOperations()
        let log = Log()
        var next: Task<Void, Never>?
        await queue.add {
            next = queue.add { log.events.append("follow-up") }
            log.events.append("outer")
        }.value
        await next?.value
        #expect(log.events == ["outer", "follow-up"])
    }
}
