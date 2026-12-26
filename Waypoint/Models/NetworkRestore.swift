//
//  NetworkRestore.swift
//  Waypoint
//

/// What restoring the network needs from the rest of the app.
@MainActor
protocol NetworkRestoreEnvironment: AnyObject {
    func turnOffEnhancedModeSetting()
    func turnOffSystemProxy()
    func restoreDNS() async
    func restartCoreInTurn() async
}

/// The way out when something is stuck. Proxy and DNS are undone first, and
/// directly, so a hung start or reload cannot delay them.
@MainActor
enum NetworkRestore {
    static func run(in environment: NetworkRestoreEnvironment) async {
        environment.turnOffEnhancedModeSetting()
        environment.turnOffSystemProxy()
        await environment.restoreDNS()
        // Restarting drops TUN and leaves a plain core ready to use again.
        await environment.restartCoreInTurn()
    }
}
