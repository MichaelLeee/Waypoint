//
//  AppDelegate+Diagnostics.swift
//  Waypoint
//

import AppKit

extension AppDelegate {
    func showStatusPanel() {
        SwiftUIWindowController.create(title: "Status", content: StatusPanelView())
            .showWindow(nil)
    }

    /// The app's flag alone can be stale: a root core that is killed does not
    /// always report back. So ask the controller port too.
    var coreIsAnswering: Bool {
        guard ConfigManager.shared.isRunning,
              let port = UInt16(ConfigManager.shared.apiPort) else { return false }
        return CoreProcessManager.isListening(port: port)
    }

    /// What the app and the system believe right now.
    func diagnosticsState() async -> DiagnosticsReport.State {
        let port = ConfigManager.shared.currentConfig?.usedHttpPort ?? 0
        var state = DiagnosticsReport.State(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            coreRunning: coreIsAnswering,
            coreRunsAsRoot: CoreProcessManager.runsAsRoot,
            enhancedMode: Settings.tunEnabled,
            systemProxy: ConfigManager.shared.proxyPortAutoSet,
            controllerPort: ConfigManager.shared.apiPort,
            proxyPort: port,
            proxyPortAnswers: UInt16(exactly: port).map { CoreProcessManager.isListening(port: $0) } ?? false,
            dnsPortAnswers: CoreProcessManager.isListening(port: 53),
            lookup: [],
            lastStartError: lastCoreStartError?.localizedDescription)
        state.systemProxyCleared = state.systemProxy && !ConfigManager.shared.proxyShouldPaused
            && !SSIDSuspendTool.shared.shouldSuspend() && SystemProxyCheck.currentlyOff()
        state.lookup = await Task.detached { DNSOverrideCheck.resolveIPv4("www.gstatic.com") }.value
        return state
    }

    func copyDiagnostics() {
        let logs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Waypoint/Logs")
        let coreLog = CoreProcessManager.runsAsRoot
            ? URL(fileURLWithPath: "/Library/Logs/Waypoint/core.log")
            : logs.appendingPathComponent("core.log")
        let appLog = Logger.shared.logFilePath()

        Task {
            let state = await ProxyController.shared.refresh()
            let report = await Task.detached {
                let app = (try? String(contentsOfFile: appLog, encoding: .utf8)) ?? ""
                let core = (try? String(contentsOf: coreLog, encoding: .utf8)) ?? ""
                return DiagnosticsReport.render(state, appLog: app, coreLog: core)
            }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report, forType: .string)
            WaypointNotifier.post(title: "Diagnostics copied",
                                  info: "Read it through before you share it.",
                                  notiOnly: false)
        }
    }
}

extension AppDelegate {
    @objc func actionShowStatus(_ sender: Any?) {
        showStatusPanel()
    }

    @objc func actionEditOverride(_ sender: Any?) {
        OverrideFile.openInEditor()
    }

    @objc func actionCopyDiagnostics(_ sender: Any?) {
        copyDiagnostics()
    }
}
