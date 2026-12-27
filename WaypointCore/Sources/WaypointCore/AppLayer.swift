//
//  AppLayer.swift
//  WaypointCore
//

import Yams

/// The settings the app itself lays over a config, applied to the parsed YAML
/// so that indentation and style in the user's file cannot break them.
public enum AppLayer {
    private static let sniffer = """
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

    /// Sets `tun.enable`, keeping the other TUN settings, and adds a sniffer
    /// when the config has none. `defaultTun` supplies a missing `tun` block.
    public static func apply(tunEnabled: Bool, defaultTun: String, to config: String) throws -> String {
        guard let node = try Yams.compose(yaml: config), case var .mapping(root) = node else {
            throw ConfigOverride.Failure.configIsNotAMap
        }
        var tun = try mapping(root[Node("tun")]) ?? mapping(under: "tun", in: defaultTun)
        tun[Node("enable")] = try Yams.compose(yaml: tunEnabled ? "true" : "false")
        root[Node("tun")] = .mapping(tun)

        if root[Node("sniffer")] == nil {
            root[Node("sniffer")] = try .mapping(mapping(under: "sniffer", in: sniffer))
        }
        return try Yams.serialize(node: .mapping(root), width: -1, allowUnicode: true)
    }

    private static func mapping(_ node: Node?) -> Node.Mapping? {
        guard case let .mapping(value)? = node else { return nil }
        return value
    }

    private static func mapping(under key: String, in text: String) throws -> Node.Mapping {
        mapping(try Yams.compose(yaml: text)?.mapping?[Node(key)]) ?? Node.Mapping([])
    }
}
