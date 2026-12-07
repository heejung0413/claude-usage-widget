import Foundation

struct UsageWindow {
    let usedPercent: Double
    let resetsAt: Date?

    /// The value to show at `date`: once the window has reset, usage is back to 0.
    func percent(at date: Date) -> Double {
        if let resetsAt, date >= resetsAt { return 0 }
        return min(max(usedPercent, 0), 100)
    }

    func hasReset(at date: Date) -> Bool {
        if let resetsAt { return date >= resetsAt }
        return false
    }
}

struct ScopedLimit {
    let name: String
    let window: UsageWindow
}

struct UsageSnapshot {
    let updatedAt: Date?
    let fiveHour: UsageWindow?
    let sevenDay: UsageWindow?
    var scoped: [ScopedLimit] = []

    static let placeholder = UsageSnapshot(
        updatedAt: Date(),
        fiveHour: UsageWindow(usedPercent: 42, resetsAt: Date().addingTimeInterval(2 * 3600)),
        sevenDay: UsageWindow(usedPercent: 18, resetsAt: Date().addingTimeInterval(4 * 86400))
    )
}

enum UsageStore {
    /// Real home folder, also from inside the widget's sandbox.
    static var feedURL: URL {
        var home = NSHomeDirectory()
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            home = String(cString: dir)
        }
        return URL(fileURLWithPath: home).appendingPathComponent(".claude/usage-widget.json")
    }

    static func load() -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: feedURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let limits = root["rate_limits"] as? [String: Any] ?? [:]
        return UsageSnapshot(
            updatedAt: date(root["updated_at"]),
            fiveHour: window(limits["five_hour"]),
            sevenDay: window(limits["seven_day"]),
            scoped: (root["scoped"] as? [[String: Any]] ?? []).compactMap { item in
                guard let name = item["name"] as? String, let w = window(item) else { return nil }
                return ScopedLimit(name: name, window: w)
            }
        )
    }

    private static func window(_ raw: Any?) -> UsageWindow? {
        guard let dict = raw as? [String: Any], let used = number(dict["used_percentage"]) else { return nil }
        return UsageWindow(usedPercent: used, resetsAt: date(dict["resets_at"]))
    }

    private static func number(_ raw: Any?) -> Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func date(_ raw: Any?) -> Date? {
        if let n = number(raw) {
            // Epoch seconds, or milliseconds when the number is too large for seconds.
            return Date(timeIntervalSince1970: n > 100_000_000_000 ? n / 1000 : n)
        }
        if let s = raw as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)
        }
        return nil
    }
}
