//
//  DiagnosticsReport.swift
//  Waypoint
//

import Foundation

/// A plain-text snapshot of what the app and the system believe, safe to paste.
enum DiagnosticsReport {
    struct State: Sendable {
        var appVersion: String
        var coreRunning: Bool
        var coreRunsAsRoot: Bool
        var enhancedMode: Bool
        var systemProxy: Bool
        var controllerPort: String
        var proxyPort: Int
        var proxyPortAnswers: Bool
        var dnsPortAnswers: Bool
        var lookup: [String]
        var lastStartError: String?
        /// The switch is on, yet macOS has no proxy.
        var systemProxyCleared = false
    }

    static func render(_ state: State, appLog: String, coreLog: String) -> String {
        let lookup = state.lookup.isEmpty ? "failed"
            : DNSOverrideCheck.isOverridden(state.lookup) ? "real address" : "fake-ip"
        return redact("""
        Waypoint \(state.appVersion)
        core running: \(state.coreRunning) (as root: \(state.coreRunsAsRoot))
        enhanced mode: \(state.enhancedMode)
        system proxy: \(state.systemProxy)
        controller port: \(state.controllerPort)
        proxy port: \(state.proxyPort) (answers: \(state.proxyPortAnswers))
        local DNS answers: \(state.dnsPortAnswers)
        system lookup: \(lookup)
        last start error: \(state.lastStartError ?? "none")

        app log problems:
        \(problems(in: appLog))

        core log problems:
        \(problems(in: coreLog))
        """)
    }

    /// Only warnings and errors: info lines are a record of where the user went.
    static func problems(in log: String, limit: Int = 20) -> String {
        let lines = log.split(whereSeparator: \.isNewline).filter {
            $0.contains("level=warning") || $0.contains("level=error")
                || $0.contains("[warning]") || $0.contains("[error]")
        }
        return lines.isEmpty ? "none" : lines.suffix(limit).joined(separator: "\n")
    }

    /// Removes secrets, links, addresses and host names. Best effort.
    static func redact(_ text: String) -> String {
        let rules: [(String, String)] = [
            (#"(?i)(secret|password|passwd|token|uuid)(["']?\s*[:= ]\s*)\S+"#, "$1$2<redacted>"),
            (#"[A-Za-z][A-Za-z0-9+.-]*://[^\s"']+"#, "<url>"),
            (#"/Users/[^/\s]+"#, "/Users/<user>"),
            (#"\b(?!127\.|198\.18\.|0\.0\.0\.0)(?:\d{1,3}\.){3}\d{1,3}\b"#, "<ip>"),
            (#"\[[0-9a-fA-F:]*:[0-9a-fA-F:]+\]"#, "[<ip6>]"),
            (#"\b(?:[0-9a-fA-F]{1,4}:){3,7}[0-9a-fA-F]{0,4}(?::[0-9a-fA-F]{1,4})*"#, "<ip6>"),
            // Host names, but not the source files and configs named in logs.
            (#"\b(?:[A-Za-z0-9-]+\.)+(?!swift\b|yaml\b|yml\b|log\b|plist\b)[A-Za-z]{2,}\b"#, "<host>")
        ]
        return rules.reduce(text) { result, rule in
            result.replacingOccurrences(of: rule.0, with: rule.1, options: .regularExpression)
        }
    }
}
