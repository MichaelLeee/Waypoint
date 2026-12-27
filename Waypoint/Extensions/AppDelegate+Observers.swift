//
//  AppDelegate+Observers.swift
//  Waypoint
//
//  Menu/status-item data bindings: NotificationCenter publishers replacing
//  the old ConfigManager Combine bridge.
//

import Cocoa
import Combine
import WaypointNetworking

extension AppDelegate {
    func setupStatusMenuItemData() {
        enhanceTunModeMenuItem.state = Settings.tunEnabled ? .on : .off
        OverrideFile.startWatching()
        GroupMonitor.shared.start()
        HealthMonitor.shared.start()
        // The sink below only fires on a change, so show the saved choice now.
        proxySettingMenuItem.state = ConfigManager.shared.proxyPortAutoSet ? .on : .off
        // Otherwise the checkmark is stale until the first toggle: the action
        // now derives its new value from the manager, and this sink mirrors it.
        showNetSpeedIndicatorMenuItem.state = ConfigManager.shared.showNetSpeedIndicator ? .on : .off
        // The remaining publishers drive the NSStatusItem view only. The SwiftUI
        // MenuBarExtra draws the icon with no room for rates and there is no
        // NSStatusItem view behind it, so "Show Network Indicator" cannot have
        // any effect while it is selected — say so in the log rather than
        // silently ignoring the setting.
        guard !Settings.useSwiftUIMenu else {
            if ConfigManager.shared.showNetSpeedIndicator {
                Logger.log("network speed indicator is unavailable while the SwiftUI status menu is enabled",
                           level: .warning)
            }
            return
        }
        NotificationCenter.default
            .publisher(for: .waypointShowNetSpeedIndicatorDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let show = ConfigManager.shared.showNetSpeedIndicator
                    self.showNetSpeedIndicatorMenuItem.state = show ? .on : .off
                    self.statusItemView.showSpeedContainer(show: show)
                }
            }.store(in: &cancellables)

        refreshStatusIcon()
    }

    func setupData() {
        SSIDSuspendTool.shared.setup()
        NotificationCenter.default
            .publisher(for: .waypointShowNetSpeedIndicatorDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resetStreamApi()
                }
            }.store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .waypointProxyStatusDidChange)
            .receive(on: DispatchQueue.main)
            .map { _ -> NSControl.StateValue in
                MainActor.assumeIsolated {
                    if (ConfigManager.shared.isProxySetByOther || ConfigManager.shared.proxyShouldPaused) && ConfigManager.shared.proxyPortAutoSet {
                        return .mixed
                    }
                    return ConfigManager.shared.proxyPortAutoSet ? .on : .off
                }
            }.removeDuplicates()
            .sink { [weak self] status in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.proxySettingMenuItem.state = status
                    self.refreshStatusIcon()
                }
            }.store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .waypointCurrentConfigDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard self.configStreamPrimed else {
                        self.configStreamPrimed = true
                        self.previousStreamedConfig = ConfigManager.shared.currentConfig
                        return
                    }
                    let old = self.previousStreamedConfig
                    let config = ConfigManager.shared.currentConfig
                    self.previousStreamedConfig = config
                    guard let config else { return }
                    self.proxyModeDirectMenuItem.state = .off
                    self.proxyModeGlobalMenuItem.state = .off
                    self.proxyModeRuleMenuItem.state = .off

                    switch config.mode {
                    case .direct: self.proxyModeDirectMenuItem.state = .on
                    case .global: self.proxyModeGlobalMenuItem.state = .on
                    case .rule: self.proxyModeRuleMenuItem.state = .on
                    }
                    self.allowFromLanMenuItem.state = config.allowLan ? .on : .off

                    self.proxyModeMenuItem.title = "\(NSLocalizedString("Proxy Mode", comment: "")) (\(config.mode.name))"

                    if old?.usedHttpPort != config.usedHttpPort || old?.usedSocksPort != config.usedSocksPort {
                        Logger.log("port config updated,new: \(config.usedHttpPort),\(config.usedSocksPort)")
                        if ConfigManager.shared.proxyPortAutoSet {
                            self.systemProxy.enableProxy(port: config.usedHttpPort, socksPort: config.usedSocksPort)
                        }
                    }

                    self.httpPortMenuItem.title = "Http Port: \(config.usedHttpPort)"
                    self.socksPortMenuItem.title = "Socks Port: \(config.usedSocksPort)"
                    self.apiPortMenuItem.title = "Api Port: \(ConfigManager.shared.apiPort)"
                    self.ipMenuItem.title = "IP: \(NetworkChangeNotifier.getPrimaryIPAddress() ?? "")"

                    if RemoteControlManager.selectConfig == nil {
                        WaypointStatusTool.checkPortConfig(cfg: config)
                    }
                }
            }.store(in: &cancellables)

        if !helperInstaller.isHelperCheckFinished.value &&
            ConfigManager.shared.proxyPortAutoSet {
            helperInstaller.isHelperCheckFinished
                .first { $0 }
                .receive(on: DispatchQueue.main)
                .sink { _ in
                    MainActor.assumeIsolated {
                        if ConfigManager.shared.proxyPortAutoSet {
                            self.systemProxy.enableProxy()
                        }
                    }
                }.store(in: &cancellables)
        } else if ConfigManager.shared.proxyPortAutoSet {
            systemProxy.enableProxy()
        }

        LaunchAtLogin.shared
            .isEnableVirable
            .receive(on: DispatchQueue.main)
            .sink { enable in
                MainActor.assumeIsolated {
                    AppDelegate.shared.autoStartMenuItem.state = enable ? .on : .off
                }
            }.store(in: &cancellables)

        remoteConfigAutoupdateMenuItem.state = RemoteConfigManager.autoUpdateEnable ? .on : .off

        if !helperInstaller.isHelperCheckFinished.value {
            proxySettingMenuItem.target = nil
            helperInstaller.isHelperCheckFinished
                .first { $0 }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.proxySettingMenuItem.target = self
                    }
                }.store(in: &cancellables)
        }
    }

    func setupNetworkNotifier() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            NetworkChangeNotifier.start()
        }

        NotificationCenter.default
            .publisher(for: .systemNetworkStatusDidChange)
            .receive(on: DispatchQueue.main)
            .delay(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { _ in
                MainActor.assumeIsolated {
                    guard NetworkChangeNotifier.getPrimaryInterface() != nil else { return }
                    let proxySetted = NetworkChangeNotifier.isCurrentSystemSetToWaypoint()
                    ConfigManager.shared.isProxySetByOther = !proxySetted
                    if !proxySetted && ConfigManager.shared.proxyPortAutoSet {
                        let proxiesSetting = NetworkChangeNotifier.getRawProxySetting()
                        Logger.log("Proxy changed by other process!, current:\(proxiesSetting), is Interface Set: \(NetworkChangeNotifier.hasInterfaceProxySetToWaypoint())", level: .warning)
                    }
                }
            }.store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(resetProxySettingOnWakeupFromSleep),
            name: NSWorkspace.didWakeNotification, object: nil
        )

        NotificationCenter.default
            .publisher(for: .systemNetworkStatusIPUpdate)
            // The first operator, before every closure in the chain. This
            // notification is posted from NetworkChangeNotifier's
            // SCDynamicStore callback, which runs on its own CFRunLoop thread
            // (see startIPChangeWatch). The closures below are written in a
            // @MainActor context, so the compiler puts a main-actor check at
            // their entry; invoking one on that thread trips the check and kills
            // the process in a debug build (EXC_BREAKPOINT, SIGTRAP, reported
            // from _dispatch_assert_queue_fail). The crash reports for this were
            // on wake from sleep, when the IPv4 state changes and that callback
            // fires. Every other chain in this file already leads with
            // `receive(on:)` for the same reason.
            .receive(on: DispatchQueue.main)
            .map { _ in NetworkChangeNotifier.getPrimaryIPAddress(allowIPV6: false) }
            .prepend(NetworkChangeNotifier.getPrimaryIPAddress(allowIPV6: false))
            .removeDuplicates()
            .dropFirst()
            .filter { $0 != nil }
            .debounce(for: .seconds(5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.healthCheckOnNetworkChange()
                }
            }.store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .waypointProxyStatusDidChange)
            .receive(on: DispatchQueue.main)
            .sink { _ in
                MainActor.assumeIsolated {
                    let setByOther = ConfigManager.shared.isProxySetByOther
                    guard setByOther != self.lastSetByOtherObserved else { return }
                    self.lastSetByOtherObserved = setByOther
                    guard setByOther else { return }
                    guard ConfigManager.shared.proxyPortAutoSet, !ConfigManager.shared.proxyShouldPaused else { return }
                    let rawProxy = NetworkChangeNotifier.getRawProxySetting()
                    Logger.log("proxy changed to no Waypoint setting: \(rawProxy)", level: .warning)
                    WaypointNotifier.postProxyChangeByOtherAppNotice()
                }
            }.store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .systemNetworkStatusIPUpdate)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    if RemoteControlManager.selectConfig != nil {
                        self?.resetStreamApi()
                    }
                }
            }.store(in: &cancellables)
    }
}
