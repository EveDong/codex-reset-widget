import Foundation

enum AlertStyle: String, CaseIterable {
    case confirmed, both, off
    var label: String {
        let language = WatchLanguage.current
        switch self {
        case .confirmed: return language.text("Confirmed resets only", "仅确认全站重置时")
        case .both: return language.text("Announcements and confirmations", "全站重置预告和确认")
        case .off: return language.text("Off", "关闭全站提醒")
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
    // Older versions combined server and local delays in retryAfter. Honor all
    // such deadlines as server instructions, even across wake and relaunch.
    var retryAfter: Date?
    private(set) var localRetryAfter: Date?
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
        let language = WatchLanguage.current
        let timing =
            feed.deadline.map {
                let when = TimeText.format($0, .dateTime) + " " + TimeText.zone($0)
                return language.text("Reset expected by \(when).", "预计最晚于 \(when) 重置。")
            } ?? language.text("No time was announced.", "预告未给出具体时间。")
        if feed.last > prior.last {
            let when = TimeText.format(feed.last, .dateTime) + " " + TimeText.zone(feed.last)
            let confirmed = language.text("Site-wide reset at \(when). ", "全站重置于 \(when)。")
            return Notice(
                heading: incoming
                    ? language.text("Codex reset confirmed · New forecast", "Codex 全站重置已确认，另有新预告")
                    : language.text("Codex site-wide reset confirmed", "Codex 全站重置已确认"),
                message: confirmed
                    + (incoming ? timing : language.text("Check your quota for updates.", "请查看个人额度是否已更新。")))
        }
        if incoming {
            return Notice(
                heading: changedTime
                    ? language.text("Codex reset time changed", "Codex 重置预告时间有变")
                    : language.text("New Codex reset announced", "Codex 新的重置预告"),
                message: timing)
        }
        return nil
    }

    func earliest(_ now: Date) -> Date {
        max(
            lastAttempt?.addingTimeInterval(61) ?? .distantPast,
            retryAfter ?? .distantPast, localRetryAfter ?? .distantPast)
    }

    /// Wake may invalidate the local delay. Keep the failure visible until a successful fetch.
    mutating func resetBackoff() {
        localRetryAfter = nil
        failureCount = min(failureCount, 1)
    }

    mutating func succeeded() {
        failureCount = 0
        retryAfter = nil
        localRetryAfter = nil
    }

    mutating func failure(_ error: Error, at now: Date) {
        failureCount = min(5, failureCount + 1)
        let delay = min(900.0, 65.0 * pow(2, Double(failureCount - 1)))
        localRetryAfter = now.addingTimeInterval(delay)
        if let error = error as? FeedError, case .retry(let until) = error {
            retryAfter = max(until, retryAfter ?? .distantPast)
        }
    }
}

enum FeedReader {
    static let homepage = PublicAPI.homepage

    static func retryTime(_ header: String?, now: Date) -> Date {
        PublicAPI.retryTime(header, now: now)
    }
}
