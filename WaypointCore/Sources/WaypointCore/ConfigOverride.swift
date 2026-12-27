//
//  ConfigOverride.swift
//  WaypointCore
//

import Foundation
import Yams

/// Applies the user's own settings on top of a config, so they survive
/// subscription updates.
///
/// Maps are merged key by key; any other value replaces the one in the config.
/// `prepend-rules` and `append-rules` add to `rules` instead of replacing it.
/// `tun.enable` is ignored because the Enhanced Mode switch owns it.
public enum ConfigOverride {
    public enum Failure: LocalizedError, Equatable {
        case overrideIsNotAMap
        case configIsNotAMap
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .overrideIsNotAMap: "The override file must be a set of `key: value` settings."
            case .configIsNotAMap: "The config is not a set of `key: value` settings."
            case let .unreadable(reason): "The override file could not be read. \(reason)"
            }
        }
    }

    public static func apply(_ overrideText: String, to configText: String) throws -> String {
        // An empty or comment-only file changes nothing.
        let parsed: Node?
        do {
            parsed = try Yams.compose(yaml: overrideText)
        } catch {
            // The library's own description names the line or the repeated key;
            // `localizedDescription` would only give an error number.
            throw Failure.unreadable(String(describing: error))
        }
        guard let overrideNode = parsed else { return configText }
        guard case let .mapping(loaded) = overrideNode else { throw Failure.overrideIsNotAMap }
        guard let configNode = try Yams.compose(yaml: configText),
              case let .mapping(config) = configNode else { throw Failure.configIsNotAMap }

        var extra = loaded
        let prepended = take("prepend-rules", from: &extra)
        let appended = take("append-rules", from: &extra)
        if case var .mapping(tun)? = extra[Node("tun")] {
            _ = take("enable", from: &tun)
            extra[Node("tun")] = .mapping(tun)
        }

        var result = merge(extra, into: config)
        if !prepended.isEmpty || !appended.isEmpty {
            var rules = result[Node("rules")]?.sequence.map(Array.init) ?? []
            rules.insert(contentsOf: prepended, at: 0)
            // A MATCH rule catches everything, so added rules must precede it.
            let end = rules.firstIndex { $0.string?.hasPrefix("MATCH,") == true } ?? rules.count
            rules.insert(contentsOf: appended, at: end)
            result[Node("rules")] = Node(rules)
        }
        return try Yams.serialize(node: .mapping(result), width: -1, allowUnicode: true)
    }

    /// Removes `key` and returns its items, if it held a list.
    private static func take(_ key: String, from mapping: inout Node.Mapping) -> [Node] {
        var items: [Node] = []
        let kept = mapping.filter { pair in
            guard pair.key.string == key else { return true }
            items = pair.value.sequence.map(Array.init) ?? []
            return false
        }
        mapping = Node.Mapping(kept.map { ($0.key, $0.value) })
        return items
    }

    private static func merge(_ extra: Node.Mapping, into base: Node.Mapping) -> Node.Mapping {
        var result = base
        for (key, value) in extra {
            if case let .mapping(inner) = value, case let .mapping(existing)? = result[key] {
                result[key] = .mapping(merge(inner, into: existing))
            } else {
                result[key] = value
            }
        }
        return result
    }
}
