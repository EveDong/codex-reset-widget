import Foundation

// Only the three public timestamps used by the widget enter its local cache.
struct Forecast: Codable, Equatable {
    let lastReset: Date
    let deadline: Date?
    let updated: Date

    static func parse(_ data: Data, now: Date) -> Forecast? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ value: Any?) -> Date? {
            guard let text = value as? String else { return nil }
            return fractional.date(from: text) ?? plain.date(from: text)
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let reset = date(root["last_reset_at"]), reset <= now,
            let updated = date(root["updated_at"]), updated >= reset,
            updated <= now.addingTimeInterval(300)
        else { return nil }
        var deadline: Date?
        if root["mode"] as? String == "announced",
            let signal = root["official_signal"] as? [String: Any],
            let window = signal["window"] as? [String: Any],
            let issued = date(signal["at"]) ?? date(window["start_at"]),
            issued > reset, issued <= now,
            let end = date(window["end_at"]), end > now
        {
            deadline = end
        }
        return Forecast(lastReset: reset, deadline: deadline, updated: updated)
    }

    func activeDeadline(at now: Date) -> Date? {
        guard let deadline, deadline > now, !isStale(at: now) else { return nil }
        return deadline
    }

    var staleAt: Date { updated.addingTimeInterval(3600) }
    func isStale(at now: Date) -> Bool { now >= staleAt }
}
