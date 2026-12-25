//
//  EnhancedModeSwitcherTests.swift
//  WaypointTests
//

import Testing
@testable import Waypoint

@MainActor
private final class FakeEnvironment: EnhancedModeEnvironment {
    var canSwitchInPlace = true
    var tunSucceeds = true
    var restartSucceeds = true
    var calls: [String] = []

    func record(enabled: Bool) { calls.append("record \(enabled)") }
    func setTun(enabled: Bool) async -> Bool {
        calls.append("tun \(enabled)")
        return tunSucceeds
    }
    func setDNS(enabled: Bool) async { calls.append("dns \(enabled)") }
    func restartCore() async -> Bool {
        calls.append("restart")
        return restartSucceeds
    }
    func reapplyKillSwitch() async { calls.append("killswitch") }
    func report(_ failure: EnhancedModeFailure) { calls.append("report \(failure)") }
}

@Suite("Enhanced Mode switching")
@MainActor
struct EnhancedModeSwitcherTests {
    @Test("DNS is set after TUN comes up")
    func enable() async {
        let fake = FakeEnvironment()
        await EnhancedModeSwitcher.apply(enable: true, in: fake)
        #expect(fake.calls == ["record true", "tun true", "dns true", "killswitch"])
    }

    @Test("DNS is restored before TUN goes away")
    func disable() async {
        let fake = FakeEnvironment()
        await EnhancedModeSwitcher.apply(enable: false, in: fake)
        #expect(fake.calls == ["record false", "dns false", "tun false", "killswitch"])
    }

    @Test("A failed disable puts the setting and DNS back")
    func failedSwitch() async {
        let fake = FakeEnvironment()
        fake.tunSucceeds = false
        await EnhancedModeSwitcher.apply(enable: false, in: fake)
        #expect(fake.calls == ["record false", "dns false", "tun false",
                               "record true", "dns true", "report couldNotSwitch"])
    }

    @Test("A failed enable by restart goes back to a plain core")
    func failedEnableByRestart() async {
        let fake = FakeEnvironment()
        fake.canSwitchInPlace = false
        fake.restartSucceeds = false
        await EnhancedModeSwitcher.apply(enable: true, in: fake)
        #expect(fake.calls == ["record true", "restart", "report couldNotStart",
                               "record false", "restart"])
    }

    @Test("Turning it off sticks when the restart fails")
    func failedDisableByRestart() async {
        let fake = FakeEnvironment()
        fake.canSwitchInPlace = false
        fake.restartSucceeds = false
        await EnhancedModeSwitcher.apply(enable: false, in: fake)
        #expect(fake.calls == ["record false", "restart", "report couldNotStart"])
    }
}
