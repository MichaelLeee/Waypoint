//
//  AppDelegate+Diagnostics.swift
//  Waypoint
//

import AppKit

extension AppDelegate {
    func copyDiagnostics() {
        let port = ConfigManager.shared.currentConfig?.usedHttpPort ?? 0
        let logs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Waypoint/Logs")
        let coreLog = CoreProcessManager.runsAsRoot
            ? URL(fileURLWithPath: "/Library/Logs/Waypoint/core.log")
            : logs.appendingPathComponent("core.log")
        let appLog = Logger.shared.logFilePath()
        var state = DiagnosticsReport.State(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            coreRunning: ConfigManager.shared.isRunning,
            coreRunsAsRoot: CoreProcessManager.runsAsRoot,
            enhancedMode: Settings.tunEnabled,
            systemProxy: ConfigManager.shared.proxyPortAutoSet,
            controllerPort: ConfigManager.shared.apiPort,
            proxyPort: port,
            proxyPortAnswers: UInt16(exactly: port).map { CoreProcessManager.isListening(port: $0) } ?? false,
            dnsPortAnswers: CoreProcessManager.isListening(port: 53),
            lookup: [],
            lastStartError: lastCoreStartError?.localizedDescription)

        Task {
            let report = await Task.detached { [state] () -> String in
                var state = state
                state.lookup = DNSOverrideCheck.resolveIPv4("www.gstatic.com")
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
