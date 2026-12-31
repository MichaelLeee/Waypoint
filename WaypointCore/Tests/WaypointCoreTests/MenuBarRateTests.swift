//
//  MenuBarRateTests.swift
//  WaypointCoreTests
//

import Testing
@testable import WaypointCore

@Suite("Menu bar rate")
struct MenuBarRateTests {
    @Test("Blank at zero, fixed width, coarse steps, then MB")
    func text() {
        #expect(MenuBarRate.text(bytesPerSecond: 0) == "\u{2007}\u{2007}\u{2007}KB/s")
        #expect(MenuBarRate.text(bytesPerSecond: 7 * 1024) == "\u{2007}\u{2007}7KB/s")
        #expect(MenuBarRate.text(bytesPerSecond: 281 * 1024) == "280KB/s")
        #expect(MenuBarRate.text(bytesPerSecond: 2_548_000) == "2.4MB/s")
        #expect(MenuBarRate.text(bytesPerSecond: 10 * 1024 * 1024) == "\u{2007}10MB/s")
        #expect(MenuBarRate.text(bytesPerSecond: 998 * 1024) == "1.0MB/s")
    }

    @Test("Two samples make one update")
    func averaging() {
        var averager = MenuBarRate.Averager()
        #expect(averager.add(up: 2, down: 10) == nil)
        let result = averager.add(up: 4, down: 30)
        #expect(result?.up == 3 && result?.down == 20)
    }
}
