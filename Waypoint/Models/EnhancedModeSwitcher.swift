//
//  EnhancedModeSwitcher.swift
//  Waypoint
//

/// What switching Enhanced Mode needs from the rest of the app.
@MainActor
protocol EnhancedModeEnvironment: AnyObject {
    /// True when a root core is running, so TUN can change without a restart.
    var canSwitchInPlace: Bool { get }
    func record(enabled: Bool)
    func setTun(enabled: Bool) async -> Bool
    func setDNS(enabled: Bool) async
    /// Restarts the core and reports whether it came up.
    func restartCore() async -> Bool
    func reapplyKillSwitch() async
    func report(_ failure: EnhancedModeFailure)
}

enum EnhancedModeFailure: Equatable {
    case couldNotSwitch
    case couldNotStart
}

/// The order of operations for turning Enhanced Mode on or off.
@MainActor
enum EnhancedModeSwitcher {
    static func apply(enable: Bool, in environment: EnhancedModeEnvironment) async {
        environment.record(enabled: enable)
        if environment.canSwitchInPlace {
            await switchInPlace(enable: enable, in: environment)
        } else {
            await switchByRestart(enable: enable, in: environment)
        }
    }

    private static func switchInPlace(enable: Bool, in environment: EnhancedModeEnvironment) async {
        // Restore DNS before TUN goes away; set it only after TUN is up.
        if !enable { await environment.setDNS(enabled: false) }
        guard await environment.setTun(enabled: enable) else {
            environment.record(enabled: !enable)
            await environment.setDNS(enabled: !enable)
            environment.report(.couldNotSwitch)
            return
        }
        if enable { await environment.setDNS(enabled: true) }
        await environment.reapplyKillSwitch()
    }

    private static func switchByRestart(enable: Bool, in environment: EnhancedModeEnvironment) async {
        if await environment.restartCore() { return }
        environment.report(.couldNotStart)
        // Turning it off must stick, even when the restart failed.
        guard enable else { return }
        environment.record(enabled: false)
        _ = await environment.restartCore()
    }
}
