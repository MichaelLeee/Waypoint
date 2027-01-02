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
        record(enabled: enable)
        proxyOperations.add { [weak self] in
            guard let self else { return }
            defer { self.isTunToggleInFlight = false }
            await EnhancedModeSwitcher.apply(enable: enable, in: self)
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
                confirmSystemProxyApplied()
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

extension AppDelegate: ProxyEngine {
    func stopCore() {
        core.stop()
        ConfigManager.shared.isRunning = false
    }
}

extension AppDelegate: EnhancedModeEnvironment {
    var canSwitchInPlace: Bool {
        ConfigManager.shared.isRunning && CoreProcessManager.runsAsRoot
    }

    func record(enabled: Bool) {
        Settings.tunEnabled = enabled
        enhanceTunModeMenuItem.state = enabled ? .on : .off
        refreshStatusIcon()
    }

    func setTun(enabled: Bool) async -> Bool {
        await ApiClient.shared.setTun(enabled: enabled)
    }

    func setDNS(enabled: Bool) async {
        await syncTunDNS(enabled: enabled)
    }

    func restartCore() async -> Bool {
        await ProxyController.shared.restartInTurn()
    }

    func reapplyKillSwitch() async {
        guard Settings.killSwitchEnabled,
              let error = await KillSwitchManager.shared.applyNow() else { return }
        Logger.log("kill switch failed: \(error)", level: .error)
    }

    func report(_ failure: EnhancedModeFailure) {
        let info = switch failure {
        case .couldNotSwitch: "The core could not switch TUN. Check the log."
        case .couldNotStart: "The core could not start. Check the helper tool and the log."
        }
        WaypointNotifier.post(title: NSLocalizedString("Enhanced Mode Failed", comment: ""),
                              info: info,
                              notiOnly: false)
    }
}

extension AppDelegate {
    /// The menu bar icon is lit when Waypoint is handling traffic either way:
    /// through the system proxy (and not paused), or through Enhanced Mode.
    func refreshStatusIcon() {
        let config = ConfigManager.shared
        let proxying = config.proxyPortAutoSet && !config.isProxySetByOther && !config.proxyShouldPaused
        statusItemView.updateViewStatus(enableProxy: proxying || Settings.tunEnabled)
    }
}

extension AppDelegate {
    /// A helper that is switched off fails without a word, which would leave
    /// the switch showing "on". So look at what macOS actually has.
    func confirmSystemProxyApplied() {
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let config = ConfigManager.shared
            guard config.proxyPortAutoSet, !config.proxyShouldPaused,
                  !SSIDSuspendTool.shared.shouldSuspend(),
                  SystemProxyCheck.currentlyOff() else { return }
            config.proxyPortAutoSet = false
            refreshStatusIcon()
            WaypointNotifier.post(title: "System proxy was not set",
                                  info: "macOS did not accept it. Check that Waypoint is allowed under "
                                      + "System Settings, General, Login Items & Extensions.",
                                  notiOnly: false)
        }
    }
}
