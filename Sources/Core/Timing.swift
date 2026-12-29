import Foundation

struct Reading: Codable {
    var windows: [UsageWindow]
    var fetchedAt: Date

    func ordered() -> [UsageWindow] {
        windows.sorted { ($0.resetsAt ?? .distantFuture) < ($1.resetsAt ?? .distantFuture) }
    }
}

extension UsageWindow {
    var name: String {
        guard let duration = windowDurationMins, duration > 0 else { return "额度" }
        switch duration {
        case 10080: return "周额度"
        case 1440: return "每日额度"
        case 300: return "5 小时额度"
        case let n where n % 1440 == 0: return "\(n / 1440) 天额度"
        case let n where n % 60 == 0: return "\(n / 60) 小时额度"
        default: return "\(duration) 分钟额度"
        }
    }
    var remaining: Int { Int(max(0, min(100, 100 - usedPercent)).rounded()) }
}

extension TimeText {
    static func clock(_ date: Date) -> String { format(date, "HH:mm") }

    static func dateTime(_ date: Date) -> String { format(date, "M月d日 EEE  HH:mm") }

    static func countdown(_ interval: TimeInterval) -> [(String, String)] {
        let secs = max(0, Int(ceil(interval)))
        let min = (secs + 59) / 60
        func digits(_ n: Int) -> String { String(format: "%02d", n) }
        if min >= 1440 {
            return [(String(min / 1440), "天"), (digits(min / 60 % 24), "时"), (digits(min % 60), "分")]
        }
        if secs < 60 { return [(String(secs), "秒")] }
        return [(String(min / 60), "时"), (digits(min % 60), "分")]
    }

    static func compact(_ interval: TimeInterval) -> String {
        countdown(interval).map { $0.0 + $0.1 }.joined()
    }
}

enum ReminderMode: String, CaseIterable {
    case reset, both, before, off
    static let standard = ReminderMode.reset
    var label: String {
        switch self {
        case .reset: return "重置时"
        case .both: return "提前 30 分钟和重置时"
        case .before: return "提前 30 分钟"
        case .off: return "关闭提醒"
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
        "Codex " + windows.map(\.name).joined(separator: "、") + (lead == 0 ? "已到重置时间" : "即将重置")
    }
    var message: String {
        let when = TimeText.dateTime(reset) + " " + TimeText.zone(reset)
        return lead == 0 ? "本轮计划重置时间为 \(when)，可查看最新额度。" : "计划于 \(when) 重置。"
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
