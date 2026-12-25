//
//  AppDelegate+MenuActions.swift
//  Waypoint
//
//  @IBAction targets for the status menu and window presentation.
//

import Cocoa
import WaypointNetworking

// MARK: Main actions

extension AppDelegate {
    @IBAction func actionDashboard(_ sender: NSMenuItem?) {
        SwiftUIWindowController.create(
            title: "Dashboard",
            content: DashboardRootView()
        ).showWindow(sender)
    }

    @IBAction func actionConnections(_ sender: NSMenuItem?) {
        SwiftUIWindowController.create(
            title: "Connections",
            content: ConnectionsRootView()
        ).showWindow(sender)
    }

    @IBAction func actionAllowFromLan(_ sender: NSMenuItem) {
        Task { [weak self] in
            // The checkmark follows the core's config, so the new value must
            // come from there too — the local persisted flag can disagree
            // (e.g. an imported config with allow-lan: true), which made
            // unchecking re-send "allowed".
            let enable = !(ConfigManager.shared.currentConfig?.allowLan ?? false)
            guard await ApiClient.shared.updateAllowLan(enable) else { return }
            guard let self else { return }
            self.syncConfig()
            ConfigManager.allowConnectFromLan = enable
        }
    }

    @IBAction func actionEnhanceTunMode(_ sender: NSMenuItem) {
        guard !isTunToggleInFlight else { return }
        isTunToggleInFlight = true
        // The SwiftUI menu hands us freshly created NSMenuItems that don't
        // carry state, so derive the new value from the persisted setting
        // instead of the sender.
        let enable = !Settings.tunEnabled
        Settings.tunEnabled = enable
        enhanceTunModeMenuItem.state = enable ? .on : .off
        Task { [weak self, enable] in
            guard let self else { return }
            defer { self.isTunToggleInFlight = false }
            // Wait out any still-settling start attempt so the restart below
            // actually picks up the new tun setting.
            while self.coreStartInFlight {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            // A root core can switch TUN in place, so its ports stay open.
            if ConfigManager.shared.isRunning, CoreProcessManager.runsAsRoot {
                // Restore DNS before TUN goes away; set it after TUN is up.
                if !enable { await self.syncTunDNS(enabled: false) }
                if await ApiClient.shared.setTun(enabled: enable) {
                    if enable { await self.syncTunDNS(enabled: true) }
                    if Settings.killSwitchEnabled,
                       let killSwitchError = await KillSwitchManager.shared.applyNow() {
                        Logger.log("kill switch failed: \(killSwitchError)", level: .error)
                    }
                } else {
                    Settings.tunEnabled = !enable
                    self.enhanceTunModeMenuItem.state = enable ? .off : .on
                    // DNS was restored above; put it back if TUN stayed on.
                    await self.syncTunDNS(enabled: Settings.tunEnabled)
                    WaypointNotifier
                        .post(title: NSLocalizedString("Enhanced Mode Failed", comment: ""),
                              info: "The core could not switch TUN. Check the log.",
                              notiOnly: false)
                }
                return
            }
            core.stop()
            ConfigManager.shared.isRunning = false
            self.startProxy()
            // CoreProcessManager probes readiness for up to 10s before
            // settling isRunning; give the start attempt time to settle.
            for _ in 0 ..< 60 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if ConfigManager.shared.isRunning { return }
                if self.lastCoreStartError != nil { break }
            }
            guard !ConfigManager.shared.isRunning else { return }
            // Start failed (e.g. helper unavailable); revert the toggle and
            // bring back the previously working proxy without TUN.
            Settings.tunEnabled = !enable
            self.enhanceTunModeMenuItem.state = enable ? .off : .on
            WaypointNotifier
                .post(title: NSLocalizedString("Enhanced Mode Failed", comment: ""),
                      info: NSLocalizedString("Failed to apply Enhanced Mode. Please install the helper tool first.", comment: ""))
            self.startProxy()
        }
    }

    @IBAction func actionStartAtLogin(_ sender: NSMenuItem) {
        LaunchAtLogin.shared.isEnabled = !LaunchAtLogin.shared.isEnabled
    }

    @IBAction func actionSwitchProxyMode(_ sender: NSMenuItem) {
        let mode: WaypointProxyMode
        switch sender {
        case proxyModeGlobalMenuItem:
            mode = .global
        case proxyModeDirectMenuItem:
            mode = .direct
        case proxyModeRuleMenuItem:
            mode = .rule
        default:
            return
        }
        switchProxyMode(mode: mode)
    }

    func switchProxyMode(mode: WaypointProxyMode) {
        let config = ConfigManager.shared.currentConfig?.copy()
        config?.mode = mode
        Task {
            // Only persist and propagate on API success; otherwise the menu
            // checkmark and the core's actual mode desync.
            guard await ApiClient.shared.updateOutBoundMode(mode) else { return }
            ConfigManager.shared.currentConfig = config
            ConfigManager.selectOutBoundMode = mode
            MenuItemFactory.recreateProxyMenuItems()
        }
    }

    @IBAction func actionShowNetSpeedIndicator(_ sender: NSMenuItem) {
        // Derive from the manager, not the sender: SwiftUI-created items carry
        // no state. The observers sink mirrors the new value into the menu.
        ConfigManager.shared.showNetSpeedIndicator = !ConfigManager.shared.showNetSpeedIndicator
    }

    @IBAction func actionSetSystemProxy(_ sender: Any?) {
        var canSaveProxy = true
        if ConfigManager.shared.proxyPortAutoSet && ConfigManager.shared.proxyShouldPaused {
            ConfigManager.shared.proxyPortAutoSet = false
        } else if ConfigManager.shared.isProxySetByOther {
            // should reset proxy to waypoint
            ConfigManager.shared.isProxySetByOther = false
            ConfigManager.shared.proxyPortAutoSet = true
            // clear then reset.
            canSaveProxy = false
            systemProxy.disableProxy(port: 0, socksPort: 0, forceDisable: true, complete: nil)
        } else {
            ConfigManager.shared.proxyPortAutoSet = !ConfigManager.shared.proxyPortAutoSet
        }

        if ConfigManager.shared.proxyPortAutoSet {
            if canSaveProxy {
                systemProxy.saveProxy()
            }
            // The ports come from the running core, so with none the toggle
            // flips to "on" over a proxy that was never set — which looks
            // exactly like a silent failure. Say so instead.
            let config = ConfigManager.shared.currentConfig
            if (config?.usedHttpPort ?? 0) > 0, (config?.usedSocksPort ?? 0) > 0 {
                systemProxy.enableProxy()
            } else {
                Logger.log("set system proxy: core reports no usable proxy port", level: .error)
                WaypointNotifier.post(
                    title: NSLocalizedString("System proxy not set", comment: ""),
                    info: NSLocalizedString(
                        "The proxy core is not reporting a listening port yet, so the system proxy was left unchanged. Make sure the proxy is running, then try again.",
                        comment: ""))
            }
        } else {
            systemProxy.disableProxy(forceDisable: false, complete: nil)
        }
    }

    @IBAction func actionCopyExportCommand(_ sender: NSMenuItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let port = ConfigManager.shared.currentConfig?.usedHttpPort ?? 0
        let socksport = ConfigManager.shared.currentConfig?.usedSocksPort ?? 0
        let localhost = "127.0.0.1"
        let isLocalhostCopy = sender == copyExportCommandMenuItem
        let ip = isLocalhostCopy ? localhost :
            NetworkChangeNotifier.getPrimaryIPAddress() ?? localhost
        pasteboard.setString("export https_proxy=http://\(ip):\(port) http_proxy=http://\(ip):\(port) all_proxy=socks5://\(ip):\(socksport)", forType: .string)
    }

    @IBAction func actionSpeedTest(_ sender: Any) {
        if isSpeedTesting {
            WaypointNotifier.postSpeedTestingNotice()
            return
        }
        WaypointNotifier.postSpeedTestBeginNotice()

        isSpeedTesting = true

        Task { [weak self] in
            let resp = await ApiClient.shared.getMergedProxyData()
            let group = DispatchGroup()

            for (name, _) in resp?.enclosingProviderResp?.providers ?? [:] {
                group.enter()
                Task {
                    await ApiClient.shared.healthCheck(proxy: name)
                    group.leave()
                }
            }

            for p in resp?.proxiesMap["GLOBAL"]?.all ?? [] {
                group.enter()
                Task {
                    _ = await ApiClient.shared.getProxyDelay(proxyName: p)
                    group.leave()
                }
            }
            group.notify(queue: DispatchQueue.main) { [weak self] in
                MainActor.assumeIsolated {
                    WaypointNotifier.postSpeedTestFinishNotice()
                    self?.isSpeedTesting = false
                }
            }
        }
    }

    @IBAction func actionUpdateExternalResource(_ sender: Any) {
        UpdateExternalResourceAction.run()
    }

    @IBAction func actionQuit(_ sender: Any) {
        NSApplication.shared.terminate(self)
    }

    @IBAction func actionMoreSetting(_ sender: Any) {
        SwiftUIWindowController.create(
            title: "Settings",
            content: SettingsRootView()
        ).showWindow(sender)
    }
}

// MARK: Help actions

extension AppDelegate {
    @IBAction func actionShowLog(_ sender: Any?) {
        NSWorkspace.shared.open(URL(fileURLWithPath: Logger.shared.logFilePath()))
    }

    @IBAction func actionShowAbout(_ sender: Any?) {
        SwiftUIWindowController.create(
            title: "About",
            content: AboutView()
        ).showWindow(sender)
    }
}

// MARK: Manager windows

extension AppDelegate {
    @IBAction func actionShowRemoteConfigManager(_ sender: Any?) {
        SwiftUIWindowController.create(
            title: NSLocalizedString("Remote config", comment: ""),
            minimumSize: CGSize(width: 460, height: 260),
            content: RemoteConfigRootView()
        ).showWindow(sender)
    }

    @IBAction func actionShowExternalControlManager(_ sender: Any?) {
        SwiftUIWindowController.create(
            title: NSLocalizedString("Remote controller", comment: ""),
            minimumSize: CGSize(width: 460, height: 220),
            content: ExternalControlRootView()
        ).showWindow(sender)
    }
}

// MARK: Config actions

extension AppDelegate {
    @IBAction func openConfigFolder(_ sender: Any) {
        if ICloudManager.shared.useiCloud.value {
            Task {
                let url: URL? = await withCheckedContinuation { continuation in
                    ICloudManager.shared.getUrl { continuation.resume(returning: $0) }
                }
                if let url {
                    NSWorkspace.shared.open(url)
                }
            }
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: kConfigFolderPath))
        }
    }

    @IBAction func actionUpdateConfig(_ sender: AnyObject) {
        updateConfig()
    }

    @IBAction func actionSetLogLevel(_ sender: NSMenuItem) {
        let level = WaypointLogLevel(rawValue: sender.title.lowercased()) ?? .unknow
        ConfigManager.selectLoggingApiLevel = level
        Logger.setLevel(level)
        updateLoggingLevel()
        resetStreamApi()
    }

    @IBAction func actionAutoUpdateRemoteConfig(_ sender: Any) {
        RemoteConfigManager.autoUpdateEnable = !RemoteConfigManager.autoUpdateEnable
        remoteConfigAutoupdateMenuItem.state = RemoteConfigManager.autoUpdateEnable ? .on : .off
    }

    @IBAction func actionUpdateRemoteConfig(_ sender: Any) {
        RemoteConfigManager.shared.updateCheck(ignoreTimeLimit: true, showNotification: true)
    }

    @IBAction func actionSetUpdateInterval(_ sender: Any) {
        RemoteConfigManager.showAdd()
    }
}
