//
//  OverrideFile.swift
//  Waypoint
//

import AppKit
import WaypointCore

/// The user's override file: create it, open it, and reload when it changes.
@MainActor
enum OverrideFile {
    static var path: String { kConfigFolderPath + "overrides/override.yaml" }

    /// Every line is a comment, so a new file changes nothing.
    nonisolated static let starter = """
    # Your own settings, applied on top of whichever config is active.
    # Maps are merged; lists replace the config's list. Saving reloads.
    # Each key may appear only once.
    #
    # dns:
    #   enable: true
    #   listen: 127.0.0.1:53
    #   enhanced-mode: fake-ip
    #   nameserver:
    #   - https://1.1.1.1/dns-query
    #
    # prepend-rules:
    # - DOMAIN-SUFFIX,ads.example.com,REJECT

    """

    private static var watcher: Task<Void, Never>?

    /// Writes a rule for `host`. The watcher then reloads the config.
    static func route(host: String, to target: String) {
        let url = URL(fileURLWithPath: path)
        do {
            var text = starter
            if FileManager.default.fileExists(atPath: path) {
                // Never replace a file that exists but cannot be read.
                text = try String(contentsOf: url, encoding: .utf8)
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try SiteRule.adding(host: host, target: target, to: text)
                .write(to: url, atomically: true, encoding: .utf8)
        } catch {
            Logger.log("could not save the rule: \(error.localizedDescription)", level: .error)
        }
    }

    static func openInEditor() {
        let url = URL(fileURLWithPath: path)
        do {
            if !FileManager.default.fileExists(atPath: path) {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try starter.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            Logger.log("could not create the override file: \(error.localizedDescription)", level: .error)
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Editors often save by renaming a new file into place, so compare the
    /// contents now and then rather than watching one file handle.
    static func startWatching() {
        watcher?.cancel()
        watcher = Task {
            var last = try? String(contentsOfFile: path, encoding: .utf8)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let current = try? String(contentsOfFile: path, encoding: .utf8)
                guard current != last else { continue }
                last = current
                AppDelegate.shared.updateConfig()
            }
        }
    }
}
