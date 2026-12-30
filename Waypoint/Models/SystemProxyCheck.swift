//
//  SystemProxyCheck.swift
//  Waypoint
//

import SystemConfiguration

/// Reads what macOS is really using, which needs no helper.
enum SystemProxyCheck {
    /// True when macOS has no web proxy at all. A proxy set by another app is
    /// not "off", so it is never treated as something to overwrite.
    static func isOff(_ settings: [String: Any]?) -> Bool {
        guard let settings else { return false }
        return (settings["HTTPEnable"] as? Int ?? 0) == 0 && (settings["HTTPSEnable"] as? Int ?? 0) == 0
    }

    static func currentlyOff() -> Bool {
        isOff(SCDynamicStoreCopyProxies(nil) as? [String: Any])
    }
}
