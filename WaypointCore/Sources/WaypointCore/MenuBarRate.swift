//
//  MenuBarRate.swift
//  WaypointCore
//

/// The speed shown in the menu bar: steady enough to read, and cheap to draw.
public enum MenuBarRate {
    /// Three digits in KB/s ("007KB/s"), then MB/s. From 100 KB/s it moves in
    /// steps of 10, so small jitter does not change the text.
    public static func text(bytesPerSecond: Int) -> String {
        var kilobytes = (max(bytesPerSecond, 0) + 512) / 1024
        if kilobytes >= 100 { kilobytes = (kilobytes + 5) / 10 * 10 }
        if kilobytes < 1000 { return pad(kilobytes) + "KB/s" }

        let tenths = (kilobytes * 10 + 512) / 1024
        if tenths < 100 { return "\(tenths / 10).\(tenths % 10)MB/s" }
        return pad(min((tenths + 5) / 10, 999)) + "MB/s"
    }

    private static func pad(_ value: Int) -> String {
        String(repeating: "0", count: max(0, 3 - String(value).count)) + String(value)
    }

    /// Averages one-per-second samples, so the display changes half as often.
    public struct Averager: Sendable {
        private var up: [Int] = []
        private var down: [Int] = []
        private let size: Int

        public init(size: Int = 2) {
            self.size = size
        }

        public mutating func add(up newUp: Int, down newDown: Int) -> (up: Int, down: Int)? {
            up.append(newUp)
            down.append(newDown)
            guard up.count >= size else { return nil }
            defer {
                up.removeAll(keepingCapacity: true)
                down.removeAll(keepingCapacity: true)
            }
            return (up.reduce(0, +) / up.count, down.reduce(0, +) / down.count)
        }
    }
}
