//
//  ConfigCompleteness.swift
//  WaypointCore
//

import Yams

/// mihomo accepts a file that is cut off or misspells a section, and then runs
/// with nothing in it. This finds what such a file is missing.
public enum ConfigCompleteness {
    public static func missing(in text: String) -> [String] {
        // Unreadable YAML is left to mihomo, whose message names the line.
        guard let node = try? Yams.compose(yaml: text), case let .mapping(root) = node else { return [] }
        func filled(_ key: String) -> Bool {
            switch root[Node(key)] {
            case let .sequence(items)?: !items.isEmpty
            case let .mapping(items)?: !items.isEmpty
            default: false
            }
        }
        var missing: [String] = []
        if !filled("proxies"), !filled("proxy-providers") { missing.append("servers (proxies or proxy-providers)") }
        if !filled("rules") { missing.append("rules") }
        return missing
    }
}
