//
//  DNSOverrideCheck.swift
//  Waypoint
//

import Foundation

/// Detects that system lookups are not being answered by the core.
enum DNSOverrideCheck {
    /// Only fake-ip in the default range can be recognised from an answer.
    static func usesDefaultFakeIP(_ config: String) -> Bool {
        guard config.contains("enhanced-mode: fake-ip") else { return false }
        let range = config.components(separatedBy: "\n")
            .first { $0.contains("fake-ip-range:") }
        return range?.contains("198.18.") ?? true
    }

    /// The config with its port 53 DNS listener blanked, or nil if it has none.
    static func clearingListener(in config: String) -> String? {
        let pattern = #"(?m)^([ \t]+listen:)[ \t]*["']?[^\s"']*:53["']?[ \t]*$"#
        guard config.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return config.replacingOccurrences(of: pattern, with: #"$1 """#, options: .regularExpression)
    }

    /// An empty answer is a failed lookup, not proof of an override.
    static func isOverridden(_ addresses: [String]) -> Bool {
        !addresses.isEmpty && !addresses.contains { $0.hasPrefix("198.18.") || $0.hasPrefix("198.19.") }
    }

    /// Resolves through the system resolver, as apps do. Blocks the caller.
    nonisolated static func resolveIPv4(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var addresses: [String] = []
        var next = list
        while let info = next {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &buffer,
                           socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append(String(cString: buffer))
            }
            next = info.pointee.ai_next
        }
        return addresses
    }
}
