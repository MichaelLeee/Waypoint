//
//  UpdateConfigAction.swift
//  Waypoint
//

import AppKit
import Foundation

enum UpdateConfigAction {
    @MainActor private static var shownErrors = Set<String>()

    static func showError(text: String, configName: String) {
        Task { @MainActor in
            // An autosaving editor must not stack up alerts.
            // Only an identical one is dropped: a second, different problem
            // must not vanish behind an alert that is still open.
            let key = configName + text
            guard shownErrors.insert(key).inserted else { return }
            defer { shownErrors.remove(key) }
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = NSLocalizedString("Reload Config Fail", comment: "")
            alert.informativeText = text
            alert.addButton(withTitle: NSLocalizedString("Edit in Text Mode", comment: ""))
            alert.addButton(withTitle: NSLocalizedString("OK", comment: ""))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                ConfigManager.getConfigPath(configName: configName) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: $0))
                }
            }
        }
    }
}
