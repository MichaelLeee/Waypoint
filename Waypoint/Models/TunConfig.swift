//
//  TunConfig.swift
//  Waypoint
//  App-side derivation of the effective config. The pure config model lives
//  in the WaypointCore package; this extension reads app settings and writes
//  the derived file under the config home.
//

import Foundation
import WaypointCore

extension TunConfig {
    /// Reads `sourcePath`, injects every enabled enhancement (TUN stack,
    /// Fake-IP DNS, ad blocking) and a default `mixed-port` when the config
    /// declares none, then writes an effective config under
    /// `~/.config/waypoint/.waypoint/`. Relative paths in the user's config
    /// still resolve against the mihomo home dir (`-d`), so the derived file can
    /// live in a subdirectory without breaking `file:` providers.
    ///
    /// Returns the effective path, or `sourcePath` unchanged when nothing is
    /// injected or the source can't be read/written (mihomo then surfaces the
    /// real error).
    /// Sets `enable` in the top-level `tun:` block, keeping the user's other
    /// TUN settings, or appends a default block when there is none.
    static func settingTun(enabled: Bool, in config: String) -> String {
        var lines = config.components(separatedBy: "\n")
        var block = TunConfig()
        block.enable = enabled
        guard let start = lines.firstIndex(where: { $0.hasPrefix("tun:") }) else {
            return apply(block, to: config)
        }
        var end = start + 1
        while end < lines.count,
              lines[end].isEmpty || lines[end].first == " " || lines[end].first == "#" {
            end += 1
        }
        let children = lines[(start + 1) ..< end].filter {
            let trimmed = $0.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !trimmed.hasPrefix("#")
        }
        let inline = lines[start].dropFirst(4).trimmingCharacters(in: .whitespaces)
        guard let first = children.first, inline.isEmpty || inline.hasPrefix("#") else {
            // Inline or empty block: replace it with ours.
            lines.removeSubrange(start ..< end)
            return apply(block, to: lines.joined(separator: "\n"))
        }
        let indent = String(first.prefix(while: { $0 == " " }))
        let setting = "\(indent)enable: \(enabled)"
        if let index = (start + 1 ..< end).first(where: { lines[$0].hasPrefix(indent + "enable:") }) {
            lines[index] = setting
        } else {
            lines.insert(setting, at: start + 1)
        }
        return lines.joined(separator: "\n")
    }

    /// Recovers domain names for connections that arrive with only an IP, so
    /// domain rules still match. A user's own `sniffer:` block is kept.
    static func addingSniffer(to config: String) -> String {
        let lines = config.components(separatedBy: "\n")
        guard !lines.contains(where: { $0.hasPrefix("sniffer:") }) else { return config }
        return config + """

        sniffer:
          enable: true
          override-destination: false
          sniff:
            HTTP:
              ports: [80, 8080-8880]
            TLS:
              ports: [443, 8443]
            QUIC:
              ports: [443, 8443]

        """
    }

    static func effectivePath(from sourcePath: String, configName: String) -> String {
        // Gate on the engine's actual bound port, not the persisted one: the
        // persisted port can be a stale last-success value after a bind
        // failure, which made MITM-matched sites time out against a dead port.
        let mitmPort = MitmProxyServer.ensureRunning()
        let mitmActive = Settings.mitmEnabled && !RewriteRuleStore.load().isEmpty && mitmPort > 0
        guard let rawText = try? String(contentsOfFile: sourcePath, encoding: .utf8) else {
            return sourcePath
        }
        // mihomo rejects hostname dns-hijack entries at TUN startup, so the
        // derived config always goes through the sanitizer even when no
        // enhancement is enabled.
        let text = TunConfig.sanitizedDNSHijackEntries(in: rawText)
        let sanitized = text != rawText
        // mihomo listens on nothing when the config omits ports; the API then
        // reports mixed-port 0 and first launch would trip "Ports Open Fail".
        let needsPorts = !text.hasTopLevelPortKey()
        // The user's own settings, kept apart from downloaded configs. It sits
        // in a subfolder so that it is not listed as a config itself.
        let override = try? String(contentsOfFile: kConfigFolderPath + "overrides/override.yaml", encoding: .utf8)
        guard override != nil || CoreProcessManager.prefersHelper || Settings.fakeIPEnabled || Settings.adBlockEnabled || mitmActive || needsPorts || sanitized else {
            return sourcePath
        }
        var injected = text
        if needsPorts {
            let port = Settings.proxyPort > 0 ? Settings.proxyPort : 7890
            injected = "mixed-port: \(port)\n" + injected
        }
        if CoreProcessManager.prefersHelper {
            // The toggle wins over the file's own `tun.enable`.
            injected = settingTun(enabled: Settings.tunEnabled, in: injected)
            injected = addingSniffer(to: injected)
        }
        if Settings.fakeIPEnabled {
            injected = DnsConfig.apply(DnsConfig(), to: injected)
        }
        if Settings.adBlockEnabled {
            injected = AdBlockConfig.apply(to: injected)
        }
        if mitmActive {
            injected = MitmConfig.apply(
                to: injected,
                port: Int(mitmPort),
                hosts: RewriteRuleStore.load().map(\.host)
            )
        }
        // Last, so that the other additions never have to read rewritten YAML.
        if let override {
            do {
                injected = try ConfigOverride.apply(override, to: injected)
            } catch {
                Logger.log("override ignored: \(error.localizedDescription)", level: .error)
                UpdateConfigAction.showError(text: "Override ignored: \(error.localizedDescription)",
                                             configName: "override.yaml")
            }
        }
        let dir = kConfigFolderPath + ".waypoint/"
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let path = dir + Paths.configFileName(for: configName)
            try injected.write(toFile: path, atomically: true, encoding: .utf8)
            return path
        } catch {
            return sourcePath
        }
    }
}
