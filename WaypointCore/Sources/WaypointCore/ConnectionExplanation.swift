//
//  ConnectionExplanation.swift
//  WaypointCore
//

/// Says in words why a connection went where it did.
public enum ConnectionExplanation {
    public static func lines(host: String, destinationIP: String, rule: String,
                             rulePayload: String, chains: [String]) -> [String] {
        let onlyAddress = host.isEmpty || host == destinationIP
        var lines = [onlyAddress
            ? "Destination: \(destinationIP.isEmpty ? "unknown" : destinationIP)"
            : "Destination: \(host)"]

        if rule.isEmpty {
            lines.append("No rule was used, as in Global or Direct mode.")
        } else {
            lines.append("Matched rule: \(rule)\(rulePayload.isEmpty ? "" : " (\(rulePayload))")")
        }
        if rule == "Match" {
            lines.append("No earlier rule matched, so the catch-all applied.")
        }
        if onlyAddress {
            lines.append("Only an IP address was known, so domain rules could not match.")
        }
        // The core lists the node first; read from the group down to the node.
        if !chains.isEmpty {
            lines.append("Path: \(chains.reversed().joined(separator: " → "))")
        }
        return lines
    }
}
