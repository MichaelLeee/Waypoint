//
//  AppDelegate+ProxyLifecycle.swift
//  Waypoint
//
//  Core (mihomo) process lifecycle and config reload orchestration.
//

import Cocoa
import WaypointCore
import WaypointNetworking

extension AppDelegate {
    func updateConfigFiles() {
        guard let menu = configSeparatorLine.menu else { return }
        MenuItemFactory.generateSwitchConfigMenuItems {
            items in
            guard let lineIndex = menu.items.firstIndex(of: self.configSeparatorLine) else {
                Logger.log("updateConfigFiles: config separator missing from the menu", level: .error)
                return
            }
            for _ in 0 ..< lineIndex {
                menu.removeItem(at: 0)
            }
            for item in items.reversed() {
                menu.insertItem(item, at: 0)
            }
        }
    }

    func updateLoggingLevel() {
        Task {
            if !(await ApiClient.shared.updateLogLevel(ConfigManager.selectLoggingApiLevel)) {
                Logger.log("failed to update core log level", level: .error)
            }
        }
        for item in logLevelMenuItem.submenu?.items ?? [] {
            item.state = item.title.lowercased() == ConfigManager.selectLoggingApiLevel.rawValue ? .on : .off
        }
        NotificationCenter.default.post(name: .reloadDashboard, object: nil)
    }

    func startProxy() {
        proxyOperations.add { [weak self] in
            _ = await self?.performStart()
        }
    }

    /// Starts the core if it is not running. Only call from inside a
    /// `proxyOperations` operation, so two starts never overlap.
    func performStart() async -> Bool {
        if ConfigManager.shared.isRunning { return true }
        lastCoreStartError = nil

        if !Settings.isApiSecretSet {
            if #available(macOS 11.0, *), let password = SecCreateSharedWebCredentialPassword() as? String {
                Settings.apiSecret = password
            } else {
                Settings.apiSecret = UUID().uuidString
            }
        }

        let secret = ConfigManager.shared.overrideSecret ?? Settings.apiSecret
        let port = Settings.apiPort > 0 ? Settings.apiPort : 9090
        // Loopback only, always. The controller API hands out full control of
        // the proxy (select a node, close connections, rewrite the route) and it
        // speaks plain HTTP, so a 0.0.0.0 bind would hand that to every host on
        // the network along with the secret, which travels in the clear.
        // Settings.apiPortAllowLan is deliberately ignored until the API can be
        // served over TLS; the setting is left in place so the choice can be
        // revisited rather than silently lost.
        if Settings.apiPortAllowLan {
            Logger.log("ignoring 'Allow LAN connections to API': the controller is loopback-only in this build",
                       level: .warning)
        }
        let apiAddr = "127.0.0.1:\(port)"

        var externalUI: String?
        if let htmlPath = Bundle.main.path(forResource: "index", ofType: "html", inDirectory: "dashboard") {
            externalUI = URL(fileURLWithPath: htmlPath).deletingLastPathComponent().path
        }

        Logger.log("Trying start proxy, allow lan: \(ConfigManager.allowConnectFromLan) custom port: \(Settings.proxyPort)")

        await waitForHelperCheck()
        MitmProxyServer.ensureRunning()
        let configPath: String = await withCheckedContinuation { continuation in
            ConfigManager.getEffectiveConfigPath(configName: ConfigManager.selectConfigName) {
                continuation.resume(returning: $0)
            }
        }

        core.onUnexpectedExit = { [weak self] in
            ConfigManager.shared.isRunning = false
            MitmProxyServer.shared.stop()
            // The core held the pf anchor's pass rules; drop the lockout
            // immediately so the user keeps network access.
            Task { await KillSwitchManager.shared.clear() }
            self?.proxyModeMenuItem.isEnabled = false
            self?.dashboardMenuItem.isEnabled = false
            WaypointNotifier.postConfigErrorNotice(msg: "mihomo core exited unexpectedly.")
        }

        do {
            try await core.start(configPath: configPath,
                                                      homeDir: kConfigFolderPath,
                                                      externalController: apiAddr,
                                                      secret: secret,
                                                      externalUI: externalUI)
            ConfigManager.shared.allowExternalControl = !apiAddr.contains("127.0.0.1") && !apiAddr.contains("localhost")
            ConfigManager.shared.apiPort = String(port)
            ConfigManager.shared.apiSecret = secret
            ConfigManager.shared.isRunning = true
            self.proxyModeMenuItem.isEnabled = true
            self.dashboardMenuItem.isEnabled = true
            // A running core is all the streams need, so start them (and take
            // a config snapshot) here instead of only after a successful
            // config PUT. A failed PUT used to leave the speed indicator,
            // the dashboard and "Set as system proxy" with nothing to read,
            // for the rest of the session.
            self.syncConfig()
            self.resetStreamApi()
            await self.syncTunDNS(enabled: Settings.tunEnabled)
            if Settings.killSwitchEnabled {
                if let killSwitchError = await KillSwitchManager.shared.applyNow() {
                    Logger.log("kill switch failed: \(killSwitchError)", level: .error)
                }
            }
        } catch {
            lastCoreStartError = error
            ConfigManager.shared.isRunning = false
            self.proxyModeMenuItem.isEnabled = false
            // The engine was started above because building the effective
            // config needs its bound port; with no core to feed it, leaving
            // it listening would keep intercepting after the app reports the
            // proxy as off.
            MitmProxyServer.shared.stop()
            Logger.log(error.localizedDescription, level: .error)
            WaypointNotifier.postConfigErrorNotice(msg: error.localizedDescription)
        }
        Logger.log("Start proxy done")
        if ConfigManager.shared.isRunning { await ensureProxyPort() }
        return ConfigManager.shared.isRunning
    }

    /// Waits for the helper check, so that a launch does not start a user core
    /// just because the check had not answered yet.
    private func waitForHelperCheck() async {
        for _ in 0 ..< 30 {
            if CoreProcessManager.helperInstalled
                || PrivilegedHelperManager.shared.isHelperCheckFinished.value { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// mihomo keeps running when a port fails to bind, typically just after a
    /// relaunch while old connections linger, and does not retry by itself.
    /// Only call from inside a `proxyOperations` operation.
    func ensureProxyPort() async {
        let preferred = Settings.proxyPort > 0 ? Settings.proxyPort : 7890
        if let config = await ApiClient.shared.requestConfig(), isUsable(config) {
            applyProxy(config)
            return
        }
        // Retry the preferred port for a few seconds, then try the next ones.
        let candidates = Array(repeating: preferred, count: 6) + Array(preferred + 2 ..< preferred + 12)
        for candidate in candidates {
            guard let port = UInt16(exactly: candidate),
                  !CoreProcessManager.isListening(port: port),
                  await ApiClient.shared.updateProxyPort(candidate) else { continue }
            try? await Task.sleep(nanoseconds: 500_000_000)
            // The PATCH succeeds even when the bind fails: read the port back.
            guard let config = await ApiClient.shared.requestConfig(), isUsable(config) else { continue }
            Logger.log("proxy port recovered on \(config.usedHttpPort)", level: .warning)
            applyProxy(config)
            return
        }
        if ConfigManager.shared.proxyPortAutoSet {
            systemProxy.disableProxy(forceDisable: false, complete: nil)
        }
        WaypointNotifier.postConfigErrorNotice(msg: "The proxy port could not be opened.")
    }

    private func isUsable(_ config: WaypointConfig) -> Bool {
        guard config.usedSocksPort > 0, let port = UInt16(exactly: config.usedHttpPort), port > 0 else { return false }
        return CoreProcessManager.isListening(port: port)
    }

    private func applyProxy(_ config: WaypointConfig) {
        ConfigManager.shared.currentConfig = config
        guard ConfigManager.shared.proxyPortAutoSet, !ConfigManager.shared.proxyShouldPaused else { return }
        systemProxy.enableProxy()
    }

    func applyRuntimeGeneralSettings() async {
        await selectAllowLanWithMenory()
        _ = await ApiClient.shared.updateIPv6(Settings.enableIPV6)
        if Settings.proxyPort > 0 {
            _ = await ApiClient.shared.updateProxyPort(Settings.proxyPort)
        }
    }

    func syncConfig() {
        // Every menu open and every reload path calls this, so overlapping
        // requests could land out of order and leave a stale config on screen.
        configSyncTask?.cancel()
        configSyncTask = Task {
            let config = await ApiClient.shared.requestConfig()
            guard !Task.isCancelled else { return }
            ConfigManager.shared.currentConfig = config
        }
    }

    /// macOS can't route DNS for a local-network server into TUN, so point the
    /// system at the core's own DNS while Enhanced Mode is on.
    func syncTunDNS(enabled: Bool) async {
        guard CoreProcessManager.runsAsRoot,
              let helper = PrivilegedHelperManager.shared.helper() else { return }
        // Never point DNS at a port nothing answers on.
        var listening = CoreProcessManager.isListening(port: 53)
        if enabled, !listening {
            listening = await reopenDNSListener()
        }
        if enabled, !listening {
            WaypointNotifier.postConfigErrorNotice(
                msg: "Nothing is listening on DNS port 53, so system DNS was not changed. "
                    + "Check `dns.listen: 127.0.0.1:53` and the core log.")
        }
        let apply = enabled && listening
        helper.setTunDNS(apply) { error in
            if let error {
                Logger.log("failed to set DNS: \(error)", level: .error)
            } else if apply {
                Task { @MainActor in await AppDelegate.shared.warnIfDNSOverridden() }
            }
        }
    }

    /// mihomo never retries a DNS listener that failed to bind, and a plain
    /// reload keeps it dead. It does reopen after the address is cleared and
    /// set again, so reload twice. Only call from inside `proxyOperations`.
    private func reopenDNSListener() async -> Bool {
        let name = ConfigManager.selectConfigName
        let path: String = await withCheckedContinuation { continuation in
            ConfigManager.getEffectiveConfigPath(configName: name) {
                continuation.resume(returning: $0)
            }
        }
        guard let config = try? String(contentsOfFile: path, encoding: .utf8),
              let cleared = DNSOverrideCheck.clearingListener(in: config) else { return false }
        let temporary = kConfigFolderPath + ".waypoint/dns-reopen.yaml"
        defer { try? FileManager.default.removeItem(atPath: temporary) }
        do {
            try cleared.write(toFile: temporary, atomically: true, encoding: .utf8)
            try await ApiClient.shared.requestConfigUpdate(configPath: temporary)
            try await ApiClient.shared.requestConfigUpdate(configPath: path)
        } catch {
            Logger.log("failed to reopen DNS listener: \(error.localizedDescription)", level: .error)
            return false
        }
        // A reload resets runtime settings and reopens the proxy ports.
        await ApiClient.shared.reapplyRuntimeSettings()
        await ensureProxyPort()
        try? await Task.sleep(nanoseconds: 500_000_000)
        return CoreProcessManager.isListening(port: 53)
    }

    /// A DNS profile or filter can answer instead of the core without any
    /// error, so look a name up the way apps do.
    private func warnIfDNSOverridden() async {
        let name = ConfigManager.selectConfigName
        let path: String = await withCheckedContinuation { continuation in
            ConfigManager.getEffectiveConfigPath(configName: name) {
                continuation.resume(returning: $0)
            }
        }
        guard let config = try? String(contentsOfFile: path, encoding: .utf8),
              DNSOverrideCheck.usesDefaultFakeIP(config) else { return }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let addresses = await Task.detached { DNSOverrideCheck.resolveIPv4("www.gstatic.com") }.value
        guard Settings.tunEnabled, DNSOverrideCheck.isOverridden(addresses) else { return }
        WaypointNotifier.post(
            title: "Enhanced Mode: DNS is handled elsewhere",
            info: "A DNS profile, network filter or VPN is answering instead of Waypoint, "
                + "so some domain rules may not apply.",
            notiOnly: false)
    }

    func resetStreamApi() {
        trafficStreamTask?.cancel()
        logStreamTask?.cancel()
        let apiRequest = ApiClient.shared
        trafficStreamTask = Task { [weak self] in
            for await traffic in await apiRequest.trafficStream() {
                self?.statusItemView.updateSpeedLabel(up: traffic.up, down: traffic.down)
            }
        }
        logStreamTask = Task {
            for await entry in await apiRequest.logStream(level: ConfigManager.selectLoggingApiLevel.rawValue) {
                Logger.log(entry.log, level: WaypointLogLevel(rawValue: entry.level) ?? .unknow)
            }
        }
    }

    /// Runs `mihomo -t` on what the core would actually load.
    private func missingParts(ofConfig name: String) async -> [String] {
        let path: String = await withCheckedContinuation { continuation in
            ConfigManager.getConfigPath(configName: name) {
                continuation.resume(returning: $0)
            }
        }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return ConfigCompleteness.missing(in: text)
    }

    func validateConfig(named name: String) async -> ErrorString? {
        let path: String = await withCheckedContinuation { continuation in
            ConfigManager.getEffectiveConfigPath(configName: name) {
                continuation.resume(returning: $0)
            }
        }
        let homeDir = kConfigFolderPath
        return await Task.detached { () -> String? in
            do {
                let text = try String(contentsOfFile: path, encoding: .utf8)
                return CoreProcessManager.testConfig(configString: text, homeDir: homeDir)
            } catch {
                return error.localizedDescription
            }
        }.value
    }

    func updateConfig(configName: String? = nil, showNotification: Bool = true, completeHandler: ((ErrorString?) -> Void)? = nil) {
        let config = configName ?? ConfigManager.selectConfigName

        ProxyNameMeasurer.cleanCache()

        proxyOperations.add { [weak self] in
            guard let self else { return }
            // The built-in starter config is minimal on purpose.
            if config != "config" {
                let missing = await self.missingParts(ofConfig: config)
                if !missing.isEmpty {
                    let reason = "Not loaded. The file has no \(missing.joined(separator: " and no ")). "
                        + "It may be cut off or have a misspelled section. The previous config stays in use."
                    Logger.log(reason, level: .error)
                    UpdateConfigAction.showError(text: reason, configName: config)
                    completeHandler?(reason)
                    return
                }
            }
            // Reject a bad file before it can touch the running core.
            if let invalid = await self.validateConfig(named: config) {
                Logger.log(invalid, level: .error)
                UpdateConfigAction.showError(text: invalid, configName: config)
                completeHandler?(invalid)
                return
            }
            guard await self.performStart() else {
                // The start's own error is already posted; tell this caller too.
                let err: ErrorString = lastCoreStartError?.localizedDescription
                    ?? NSLocalizedString("Proxy core is not running. Check the log for details.", comment: "")
                UpdateConfigAction.showError(text: err, configName: config)
                completeHandler?(err)
                return
            }
            var err: ErrorString?
            do {
                try await ApiClient.shared.requestConfigUpdate(configName: config)
                ConfigManager.shared.isRunning = true
                // A file reload resets every runtime PATCH; re-apply the
                // app's runtime state on top of the file's values.
                await ApiClient.shared.reapplyRuntimeSettings()
            } catch {
                err = error.localizedDescription
            }

            defer {
                completeHandler?(err)
            }

            if let err {
                UpdateConfigAction.showError(text: err, configName: config)
            } else {
                // A reload reopens the listeners, so check them again.
                await self.ensureProxyPort()
                self.syncConfig()
                self.resetStreamApi()
                self.runAfterConfigReload?()
                self.runAfterConfigReload = nil
                if showNotification {
                    WaypointNotifier
                        .post(title: NSLocalizedString("Reload Config Succeed", comment: ""),
                              info: config,
                              notiOnly: false)
                }

                if let newConfigName = configName {
                    ConfigManager.selectConfigName = newConfigName
                }
                self.selectProxyGroupWithMemory()
                await self.selectOutBoundModeWithMenory()
                MenuItemFactory.recreateProxyMenuItems()
                NotificationCenter.default.post(name: .reloadDashboard, object: nil)
            }
        }
    }

    @objc func resetProxySettingOnWakeupFromSleep() {
        guard !ConfigManager.shared.isProxySetByOther,
              ConfigManager.shared.proxyPortAutoSet else { return }
        guard NetworkChangeNotifier.getPrimaryInterface() != nil else { return }
        if !NetworkChangeNotifier.isCurrentSystemSetToWaypoint() {
            let rawProxy = NetworkChangeNotifier.getRawProxySetting()
            Logger.log("Resting proxy setting, current:\(rawProxy)", level: .warning)
            systemProxy.disableProxy(forceDisable: false, complete: nil)
            systemProxy.enableProxy()
        }

        if RemoteControlManager.selectConfig != nil {
            resetStreamApi()
        }
    }

    @objc func healthCheckOnNetworkChange() {
        Task {
            guard let proxyResp = await ApiClient.shared.getMergedProxyData() else { return }

            var providers = Set<WaypointProxyName>()

            let groups = proxyResp.proxyGroups.filter(\.type.isAutoGroup)
            for group in groups {
                group.all?.compactMap {
                    proxyResp.providerNamesByProxy[$0]
                }.forEach {
                    providers.insert($0)
                }
            }

            for group in groups {
                Logger.log("Start auto health check for group \(group.name)")
            }
            for provider in providers {
                Logger.log("Start auto health check for provider \(provider)")
            }

            await withTaskGroup(of: Void.self) { taskGroup in
                for group in groups {
                    // Capture the Sendable name, not the non-Sendable group.
                    let name = group.name
                    taskGroup.addTask { await ApiClient.shared.healthCheck(proxy: name) }
                }
                for provider in providers {
                    taskGroup.addTask { await ApiClient.shared.healthCheck(proxy: provider) }
                }
            }
        }
    }
}
