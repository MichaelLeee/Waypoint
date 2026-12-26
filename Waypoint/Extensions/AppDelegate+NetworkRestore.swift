//
//  AppDelegate+NetworkRestore.swift
//  Waypoint
//

extension AppDelegate: NetworkRestoreEnvironment {
    func restoreNetwork() async {
        await NetworkRestore.run(in: self)
    }

    func turnOffEnhancedModeSetting() {
        record(enabled: false)
    }

    func turnOffSystemProxy() {
        ConfigManager.shared.proxyPortAutoSet = false
        // Forced: clear the proxy instead of restoring what was saved earlier.
        systemProxy.disableProxy(port: 0, socksPort: 0, forceDisable: true, complete: nil)
        refreshStatusIcon()
    }

    func restoreDNS() async {
        guard let helper = PrivilegedHelperManager.shared.helper() else { return }
        helper.setTunDNS(false) { error in
            if let error {
                Logger.log("failed to restore DNS: \(error)", level: .error)
            }
        }
    }

    /// Queued, so it cannot overlap a start or reload that is still running.
    func restartCoreInTurn() async {
        await proxyOperations.add { [weak self] in
            _ = await self?.restartCore()
        }.value
    }
}
