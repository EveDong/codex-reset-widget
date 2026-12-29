import Foundation

enum AlertStyle: String, CaseIterable {
    case confirmed, both, off
    var label: String {
        switch self {
        case .confirmed: return "仅确认全站重置时"
        case .both: return "全站重置预告和确认"
        case .off: return "关闭全站提醒"
        }
    }
    static let standard = AlertStyle.both
}

struct Notice: Equatable {
    let heading: String
    let message: String
    var source = true
    var preview = false
    var reminder: Reminder?

    // The screen may have slept through a reminder's expiry or a time zone change.
    func forDelivery(at now: Date) -> Notice? {
        guard let reminder else { return self }
        return reminder.active(at: now)?.notice
    }
}

struct Forecast: Codable, Equatable {
    let last: Date
    let fetched: Date
    let updated: Date
    let signal: Date?
    let deadline: Date?
    var announcements: [Announcement]?
    var confirmations: [Date]?

    func hasSignal(at now: Date) -> Bool {
        guard let at = signal, at > last, at <= now else { return false }
        return deadline.map { $0 > now } ?? (now.timeIntervalSince(at) < 48 * 3600)
    }

    static func timestamp(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let t = formatter.date(from: string) { return t }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    static func decode(_ data: Data, at now: Date) throws -> Forecast {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let last = timestamp(root["last_reset_at"]), let updated = timestamp(root["updated_at"]),
            last <= now, last <= updated, updated <= now.addingTimeInterval(300)
        else { throw FeedError.invalid }
        let signal = root["official_signal"] as? [String: Any]
        let announced = timestamp(signal?["at"])
        let window = signal?["window"] as? [String: Any]
        let deadline = timestamp(window?["end_at"]) ?? timestamp(window?["target_at"])
        var messages: [Announcement] = []
        if let signal, let announced, announced <= now {
            let a = Announcement.read(signal, at: announced)
            if announced > last || a.slots.count > 1 { messages.append(a) }
        }
        return Forecast(
            last: last, fetched: now, updated: updated, signal: announced, deadline: deadline,
            announcements: messages)
    }
}

struct Tracking: Codable {
    var forecast: Forecast?
    var seenSignal: Date?
    var seenDeadline: Date?
    var lastAttempt: Date?
    var retryAfter: Date?
    var failureCount = 0
    mutating func accept(_ feed: Forecast, mode: AlertStyle, now: Date) -> Notice? {
        let previous = forecast
        if let prior = previous, feed.updated < prior.updated || feed.last < prior.last { return nil }
        forecast = feed
        let newSignal = feed.signal.map { $0 > (seenSignal ?? .distantPast) } ?? false
        let changedTime =
            feed.signal != nil && feed.signal == seenSignal && feed.deadline != nil
            && feed.deadline != seenDeadline
        if newSignal, let at = feed.signal, at <= now {
            seenSignal = at
            seenDeadline = feed.deadline
        } else if changedTime {
            seenDeadline = feed.deadline
        }
        guard let prior = previous, mode != .off else { return nil }
        let incoming = mode == .both && feed.hasSignal(at: now) && (changedTime || newSignal)
        let timing =
            feed.deadline.map {
                "预计最晚于 " + TimeText.format($0, "M月d日 HH:mm") + " " + TimeText.zone($0) + " 重置。"
            } ?? "预告未给出具体时间。"
        if feed.last > prior.last {
            let confirmed =
                "全站重置于 " + TimeText.format(feed.last, "M月d日 HH:mm") + " " + TimeText.zone(feed.last) + "。"
            return Notice(
                heading: incoming ? "Codex 全站重置已确认，另有新预告" : "Codex 全站重置已确认",
                message: confirmed + (incoming ? timing : "请查看个人额度是否已更新。"))
        }
        if incoming {
            return Notice(heading: changedTime ? "Codex 重置预告时间有变" : "Codex 新的重置预告", message: timing)
        }
        return nil
    }

    func earliest(_ now: Date) -> Date {
        max(lastAttempt?.addingTimeInterval(61) ?? .distantPast, retryAfter ?? .distantPast)
    }
    mutating func failure(_ error: Error, at now: Date) {
        failureCount = min(5, failureCount + 1)
        let delay = min(900.0, 65.0 * pow(2, Double(failureCount - 1)))
        retryAfter = now.addingTimeInterval(delay)
        if let error = error as? FeedError, case .retry(let until) = error {
            retryAfter = max(until, retryAfter!)
        }
    }
}

enum FeedReader {
    static let homepage = PublicAPI.homepage

    static func retryTime(_ header: String?, now: Date) -> Date {
        PublicAPI.retryTime(header, now: now)
    }

    static func fetch(timeline: Bool = false) async throws -> Forecast {
        let data = try await PublicAPI.fetch(timeline ? .timeline : .forecast)
        if timeline { return try Forecast.timeline(data, at: Date()) }
        return try Forecast.decode(data, at: Date())
    }
}
