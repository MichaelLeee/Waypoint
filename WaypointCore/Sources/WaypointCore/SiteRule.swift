//
//  SiteRule.swift
//  WaypointCore
//

/// Adds a per-website rule to the override file's text, leaving the user's
/// comments and other settings as they are.
public enum SiteRule {
    /// Only names can be given a domain rule.
    public static func canRoute(_ host: String) -> Bool {
        !host.contains(":") && host.contains(".") && host.contains(where: \.isLetter)
    }

    public static func adding(host: String, target: String, to text: String) -> String {
        let prefix = "DOMAIN-SUFFIX,\(host),"
        let rule = "'" + (prefix + target).replacingOccurrences(of: "'", with: "''") + "'"
        // A newer choice for the same site replaces the older one.
        var lines = text.components(separatedBy: "\n").filter {
            let line = $0.trimmingCharacters(in: .whitespaces)
            return !(line.hasPrefix("- ") && line.dropFirst(2).drop(while: { $0 == "'" || $0 == "\"" })
                .hasPrefix(prefix))
        }
        if let key = lines.firstIndex(where: { $0.hasPrefix("prepend-rules:") }) {
            // `prepend-rules: []` becomes a block list.
            lines[key] = "prepend-rules:"
            let next = lines[(key + 1)...].first { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            let indent = next.map { String($0.prefix(while: { $0 == " " })) } ?? ""
            lines.insert("\(indent)- \(rule)", at: key + 1)
            return lines.joined(separator: "\n")
        }
        var result = lines.joined(separator: "\n")
        if !result.isEmpty, !result.hasSuffix("\n") { result += "\n" }
        return result + "prepend-rules:\n- \(rule)\n"
    }
}
