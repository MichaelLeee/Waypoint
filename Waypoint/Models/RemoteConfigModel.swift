//
//  RemoteConfigModel.swift
//  Waypoint
//

import Cocoa

// @unchecked: effectively main-thread confined; updateConfig only mutates it
// from MainActor.run hops.
class RemoteConfigModel: Codable, @unchecked Sendable {
    var url: String
    var name: String
    var updateTime: Date?
    /// Why the last update failed; nil after a success.
    var lastError: String?
    var updating = false
    var isPlaceHolderName = false

    init(url: String, name: String, updateTime: Date? = nil) {
        self.url = url
        self.name = name
        self.updateTime = updateTime
    }

    private enum CodingKeys: String, CodingKey {
        case url, name, updateTime, lastError
    }

    func displayingTimeString() -> String {
        if updating { return NSLocalizedString("Updating", comment: "") }
        let dateFormater = DateFormatter()
        dateFormater.dateFormat = "MM-dd HH:mm"
        let time = updateTime.map(dateFormater.string(from:)) ?? NSLocalizedString("Never", comment: "")
        return lastError == nil ? time : "\(time) ⚠︎ failed"
    }
}

extension RemoteConfigModel: Equatable {
    static func == (lhs: RemoteConfigModel, rhs: RemoteConfigModel) -> Bool {
        return lhs.name == rhs.name && lhs.url == rhs.url
    }
}
