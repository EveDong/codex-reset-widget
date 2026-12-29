import Foundation

/// Language selection is independent of the region, clock and time zone.
enum WatchLanguage: Sendable {
    case english, chinese

    init(locale: Locale) {
        self = locale.language.languageCode?.identifier == "zh" ? .chinese : .english
    }

    static var current: Self {
        Self(locale: Locale(identifier: Locale.preferredLanguages.first ?? "en"))
    }

    var isChinese: Bool { self == .chinese }
    var locale: Locale { Locale(identifier: text("en_US_POSIX", "zh_CN")) }

    func text(_ english: String, _ chinese: String) -> String {
        isChinese ? chinese : english
    }

    func slotLabel(deadline: Bool) -> String {
        deadline ? text("Expected by", "预计最晚重置") : text("Scheduled for", "预告时间")
    }

    func quotaName(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return text("Quota", "额度") }
        if minutes == 10080 { return text("Weekly quota", "周额度") }
        if minutes == 1440 { return text("Daily quota", "每日额度") }
        if minutes % 1440 == 0 { return text("\(minutes / 1440)-day quota", "\(minutes / 1440) 天额度") }
        if minutes % 60 == 0 { return text("\(minutes / 60)-hour quota", "\(minutes / 60) 小时额度") }
        return text("\(minutes)-minute quota", "\(minutes) 分钟额度")
    }

    func quotaRemaining(minutes: Int?, compact: Bool) -> String {
        if !compact { return quotaName(minutes: minutes) + text(" remaining", "剩余") }
        guard let minutes, minutes > 0 else { return text("Left", "额度剩余") }
        if minutes == 10080 { return text("Weekly", "周额度剩余") }
        if minutes == 1440 { return text("Daily", "每日剩余") }
        if minutes % 1440 == 0 { return text("\(minutes / 1440)d left", "\(minutes / 1440)天剩余") }
        if minutes % 60 == 0 { return text("\(minutes / 60)h left", "\(minutes / 60)小时剩余") }
        return text("\(minutes)m left", "\(minutes)分剩余")
    }
}
