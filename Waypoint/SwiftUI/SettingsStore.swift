//
//  SettingsStore.swift
//  Waypoint
//

import WaypointNetworking
import WaypointCore
import AppKit
import Observation
import Foundation

@MainActor
@Observable
final class SettingsStore {
    // General
    var launchAtLogin = LaunchAtLogin.shared.isEnabled {
        didSet {
            guard launchAtLogin != LaunchAtLogin.shared.isEnabled else { return }
            LaunchAtLogin.shared.isEnabled = launchAtLogin
        }
    }
    var useICloud = ICloudManager.shared.userEnableiCloud {
        didSet { ICloudManager.shared.userEnableiCloud = useICloud }
    }
    var reduceNotifications = Settings.disableNoti {
        didSet { Settings.disableNoti = reduceNotifications }
    }
    var benchmarkUrl = Settings.benchMarkUrl {
        didSet { if benchmarkUrl.isValidHttpUrl() || benchmarkUrl.isEmpty { Settings.benchMarkUrl = benchmarkUrl } }
    }
    var useSwiftUIMenu = Settings.useSwiftUIMenu {
        didSet { Settings.useSwiftUIMenu = useSwiftUIMenu }
    }

    var proxyIgnoreListText = Settings.proxyIgnoreList.joined(separator: ",") {
        didSet { Settings.proxyIgnoreList = CommaSeparatedList.parse(proxyIgnoreListText) }
    }
    var ssidSuspendListText = Settings.disableSSIDList.joined(separator: ",") {
        didSet { Settings.disableSSIDList = CommaSeparatedList.parse(ssidSuspendListText) }
    }

    /// Re-reads the values that the menu can change while this window is open.
    /// Each `didSet` ignores a value equal to the saved one, so this only
    /// updates what is shown.
    func refreshExternalChanges() {
        if tunEnabled != Settings.tunEnabled { tunEnabled = Settings.tunEnabled }
        let launches = LaunchAtLogin.shared.isEnabled
        if launchAtLogin != launches { launchAtLogin = launches }
    }

    // Network & API
    var proxyPortText = Settings.proxyPort > 0 ? "\(Settings.proxyPort)" : "" {
        didSet {
            guard let port = Int(proxyPortText), port != Settings.proxyPort else { return }
            Settings.proxyPort = port
            Task {
                if await ApiClient.shared.updateProxyPort(port) {
                    // Refresh currentConfig so the port-change observer
                    // re-applies the system proxy with the new port.
                    AppDelegate.shared.syncConfig()
                } else {
                    WaypointNotifier.postConfigErrorNotice(
                        msg: NSLocalizedString("Failed to update the proxy port on the core.", comment: ""))
                }
            }
        }
    }
    var apiPortText = Settings.apiPort > 0 ? "\(Settings.apiPort)" : "" {
        didSet {
            guard let port = Int(apiPortText) else { return }
            Settings.apiPort = port
        }
    }
    var apiPortAllowLan = Settings.apiPortAllowLan {
        didSet { Settings.apiPortAllowLan = apiPortAllowLan }
    }
    var apiSecret = Settings.apiSecret {
        didSet { Settings.apiSecret = apiSecret }
    }
    var overrideConfigSecret = Settings.overrideConfigSecret {
        didSet { Settings.overrideConfigSecret = overrideConfigSecret }
    }
    var enableIPv6 = Settings.enableIPV6 {
        didSet {
            Settings.enableIPV6 = enableIPv6
            Task {
                if !(await ApiClient.shared.updateIPv6(enableIPv6)) {
                    WaypointNotifier.postConfigErrorNotice(
                        msg: NSLocalizedString("Failed to update IPv6 on the core.", comment: ""))
                }
            }
        }
    }

    // TUN & DNS
    var tunEnabled = Settings.tunEnabled {
        didSet {
            // Equal means this is only a refresh from the saved value.
            guard tunEnabled != Settings.tunEnabled,
                  let item = AppDelegate.shared.enhanceTunModeMenuItem else { return }
            // Same path as the menu bar, so the change takes effect now.
            AppDelegate.shared.actionEnhanceTunMode(item)
            // The switch can be refused or reverted: show what really happened.
            Task { [weak self] in
                // An empty operation finishes once the switch queued above has.
                await AppDelegate.shared.proxyOperations.add {}.value
                self?.tunEnabled = Settings.tunEnabled
            }
        }
    }
    var fakeIPEnabled = Settings.fakeIPEnabled {
        didSet { Settings.fakeIPEnabled = fakeIPEnabled }
    }
    var adBlockEnabled = Settings.adBlockEnabled {
        didSet { Settings.adBlockEnabled = adBlockEnabled }
    }
    var killSwitchEnabled = Settings.killSwitchEnabled {
        didSet {
            guard killSwitchEnabled != Settings.killSwitchEnabled else { return }
            Settings.killSwitchEnabled = killSwitchEnabled
            Task { [killSwitchEnabled] in
                if !killSwitchEnabled {
                    await KillSwitchManager.shared.clear()
                } else if ConfigManager.shared.isRunning {
                    if let error = await KillSwitchManager.shared.applyNow() {
                        Logger.log("kill switch failed: \(error)", level: .error)
                    }
                }
            }
        }
    }

    // Update channel (mirrors AutoUpgardeManager.current)
    var updateChannel = AutoUpgardeManager.shared.selectedChannel {
        didSet { AutoUpgardeManager.shared.selectedChannel = updateChannel }
    }

    // MITM & rewrite
    var mitmEnabled = Settings.mitmEnabled {
        didSet {
            guard mitmEnabled != Settings.mitmEnabled else { return }
            Settings.mitmEnabled = mitmEnabled
            if mitmEnabled {
                _ = MitmProxyServer.ensureRunning()
            } else {
                MitmProxyServer.shared.stop()
            }
            if ConfigManager.shared.isRunning {
                Task { [weak self] in
                    guard let self else { return }
                    if !(await self.reloadConfig()) {
                        WaypointNotifier.postConfigErrorNotice(
                            msg: NSLocalizedString("Failed to reload the config after the MITM change.", comment: ""))
                    }
                }
            }
        }
    }
    private(set) var rewriteRules = RewriteRuleStore.load()
    var mitmCertificateNote: String?

    private var rewriteReloadWorkItem: DispatchWorkItem?

    func addRewriteRule() {
        rewriteRules.append(RewriteRule(kind: .requestHeader,
                                        host: "",
                                        headerKey: "",
                                        headerValue: ""))
        touchRewriteRules()
    }

    func deleteRewriteRule(at offsets: IndexSet) {
        rewriteRules.remove(atOffsets: offsets)
        touchRewriteRules()
    }

    /// Field-level edit from the rules UI; persists immediately and schedules
    /// a debounced core reload so typing doesn't spam mihomo.
    func updateRewriteRule(at index: Int, mutate: (inout RewriteRule) -> Void) {
        guard rewriteRules.indices.contains(index) else { return }
        var rule = rewriteRules[index]
        mutate(&rule)
        rewriteRules[index] = rule
        touchRewriteRules()
    }

    private func touchRewriteRules() {
        RewriteRuleStore.save(rewriteRules)
        MitmProxyServer.ensureRunning()
        rewriteReloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { await self.reloadConfig() }
        }
        rewriteReloadWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func installMitmCertificate() {
        mitmCertificateNote = MitmCertificateAuthority.shared.installAndTrust()
    }

    func exportMitmCertificate() {
        do {
            let url = try MitmCertificateAuthority.shared.exportCertificate()
            NSWorkspace.shared.activateFileViewerSelecting([url])
            mitmCertificateNote = NSLocalizedString("Certificate exported.", comment: "")
        } catch {
            mitmCertificateNote = error.localizedDescription
        }
    }

    func resetIgnoreList() {
        proxyIgnoreListText = Settings.proxyIgnoreListDefaultValue.joined(separator: ",")
    }

    func reloadConfig() async -> Bool {
        MitmProxyServer.ensureRunning()
        do {
            try await ApiClient.shared.requestConfigUpdate(configName: ConfigManager.selectConfigName)
            ConfigManager.shared.isRunning = true
            await ApiClient.shared.reapplyRuntimeSettings()
            return true
        } catch {
            Logger.log("reload config failed: \(error.localizedDescription)", level: .error)
            return false
        }
    }

    func flushFakeIPCache() async {
        await ApiClient.shared.resetFakeIpCache()
    }
}
