import Foundation

struct Reading: Codable {
    var windows: [UsageWindow]
    var fetchedAt: Date

    func ordered() -> [UsageWindow] {
        windows.sorted { ($0.resetsAt ?? .distantFuture) < ($1.resetsAt ?? .distantFuture) }
    }
}

extension UsageWindow {
    var name: String { WatchLanguage.current.quotaName(minutes: windowDurationMins) }
    var remaining: Int { Int(max(0, min(100, 100 - usedPercent)).rounded()) }
}

extension TimeText {
    static func clock(_ date: Date) -> String { format(date, .time) }

    static func dateTime(_ date: Date) -> String { format(date, .withWeekday) }

    static func countdown(_ interval: TimeInterval) -> [(String, String)] {
        let language = WatchLanguage.current
        let secs = max(0, Int(ceil(interval)))
        let min = (secs + 59) / 60
        func digits(_ n: Int) -> String { String(format: "%02d", n) }
        let hours = language.text("h", "时")
        let minutes = language.text("m", "分")
        if min >= 1440 {
            return [
                (String(min / 1440), language.text("d", "天")), (digits(min / 60 % 24), hours),
                (digits(min % 60), minutes),
            ]
        }
        if secs < 60 { return [(String(secs), language.text("s", "秒"))] }
        return [(String(min / 60), hours), (digits(min % 60), minutes)]
    }

    static func compact(_ interval: TimeInterval) -> String {
        countdown(interval).map { $0.0 + $0.1 }.joined(separator: WatchLanguage.current.text(" ", ""))
    }

    /// The desktop schedule has room for two nonzero units beside the local time.
    static func forecastCountdown(_ interval: TimeInterval) -> String {
        let language = WatchLanguage.current
        let seconds = max(0, Int(ceil(interval)))
        if seconds < 60 { return String(seconds) + language.text("s", "秒") }
        let minutes = (seconds + 59) / 60
        let parts = [
            (minutes / 1440, language.text("d", "天")),
            (minutes / 60 % 24, language.text("h", "时")),
            (minutes % 60, language.text("m", "分")),
        ]
        return parts.filter { $0.0 > 0 }.prefix(2).map { String($0.0) + $0.1 }
            .joined(separator: language.text(" ", ""))
    }
}

enum ReminderMode: String, CaseIterable {
    case reset, both, before, off
    static let standard = ReminderMode.reset
    var label: String {
        let language = WatchLanguage.current
        switch self {
        case .reset: return language.text("At reset", "重置时")
        case .both: return language.text("30 minutes before and at reset", "提前 30 分钟和重置时")
        case .before: return language.text("30 minutes before", "提前 30 分钟")
        case .off: return language.text("Off", "关闭提醒")
        }
    }
    var leads: [Int] {
        switch self {
        case .reset: return [0]
        case .both: return [1800, 0]
        case .before: return [1800]
        case .off: return []
        }
    }
}

struct Reminder: Equatable {
    let reset: Date
    let lead: Int
    let windows: [UsageWindow]
    var due: Date { reset.addingTimeInterval(-Double(lead)) }
    var id: String { "codex.\(Int(reset.timeIntervalSince1970)).\(lead)" }
    var title: String {
        if WatchLanguage.current.isChinese {
            return "Codex " + windows.map(\.name).joined(separator: "、") + (lead == 0 ? "已到重置时间" : "即将重置")
        }
        return lead == 0 ? "Codex quota reset due" : "Upcoming Codex quota reset"
    }
    var message: String {
        let when = TimeText.dateTime(reset) + " " + TimeText.zone(reset)
        if WatchLanguage.current.isChinese {
            return lead == 0 ? "本轮计划重置时间为 \(when)，可查看最新额度。" : "计划于 \(when) 重置。"
        }
        let names = windows.map(\.name).joined(separator: " · ")
        return "\(names) · \(when)." + (lead == 0 ? " Check your balance." : "")
    }

    var notice: Notice { Notice(heading: title, message: message, source: false, reminder: self) }

    private func expiresAt(_ window: UsageWindow) -> Date {
        if lead > 0 { return reset }
        return reset.addingTimeInterval(Double(min(1440, window.windowDurationMins ?? 1440)) * 60)
    }

    // Windows sharing a reset instant can expire at different times. Keep the same ID
    // when only a subset remains valid, so a delayed wake cannot replay the alert.
    func active(at now: Date) -> Reminder? {
        guard now >= due else { return nil }
        let current = windows.filter { now < expiresAt($0) }
        guard !current.isEmpty else { return nil }
        return Reminder(reset: reset, lead: lead, windows: current)
    }

    static func events(_ reading: Reading?, _ mode: ReminderMode) -> [Reminder] {
        let list = (reading?.windows ?? []).filter { $0.resetsAt != nil }
        let groups = Dictionary(grouping: list, by: { $0.resetsAt! })
        return groups.flatMap { date, items in
            mode.leads.map { Reminder(reset: date, lead: $0, windows: items) }
        }.sorted { $0.due < $1.due }
    }

    static func ready(_ events: [Reminder], now: Date, past: Set<String>) -> [Reminder] {
        events.compactMap { past.contains($0.id) ? nil : $0.active(at: now) }
    }
}

enum QuotaRetry {
    static func delay(failures: Int, started: Date, wake: Date) -> TimeInterval {
        // Make one early retry if connectivity was still returning after wake.
        if failures == 1, (0...30).contains(started.timeIntervalSince(wake)) { return 15 }
        return min(900, 60 * pow(2, Double(failures - 1)))
    }
}
