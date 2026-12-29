import SwiftUI
import WidgetKit

let site = PublicAPI.homepage

struct ResetEntry: TimelineEntry {
    var date: Date
    var snapshot: Snapshot?
    var failed = false
    var preview = false
    var slots: [Snapshot.Slot] { snapshot?.pending(at: date) ?? [] }
    var hidesQuota: Bool { snapshot?.hidesQuota == true }
    var stale: Bool { failed || (snapshot.map { $0.staleAt <= date } ?? false) }
    func countText(_ language: WatchLanguage) -> String? {
        let count = slots.count
        return count > 1 ? language.text("\(count) resets", "\(count) 场") : nil
    }

    func emptyForecastText(_ language: WatchLanguage) -> String {
        if preview { return "––:––" }
        if let expiry = snapshot?.untimedUntil, expiry > date { return language.text("Time TBD", "时间待定") }
        return stale || snapshot?.last == nil
            ? language.text("Syncing…", "等待同步") : language.text("None announced", "暂无预告")
    }
}

struct ResetView: View {
    let entry: ResetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var background
    var body: some View {
        CardContent(
            entry: entry, large: family == .systemLarge, monochrome: mode != .fullColor || !background)
    }
}

struct CardContent: View {
    let entry: ResetEntry
    let large: Bool
    let monochrome: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale

    private var language: WatchLanguage { WatchLanguage(locale: locale) }
    private func format(_ date: Date, _ pattern: TimeText.Style) -> String {
        TimeText.format(date, pattern, language: language)
    }

    private var palette: WatchPalette { WatchPalette(dark: scheme == .dark, monochrome: monochrome) }
    private var next: Snapshot.Slot? { entry.slots.first }
    private var extras: [Snapshot.Slot] { Array(entry.slots.dropFirst().prefix(2)) }
    private var account: Snapshot.Quota? { entry.hidesQuota ? nil : entry.snapshot?.preferred }
    private var remaining: Int? {
        guard let account, (account.reset ?? .distantFuture) > entry.date else { return nil }
        return account.remaining
    }
    private var quotaColor: Color { (remaining ?? 100) <= 15 ? palette.low : palette.quota }
    private var quotaLabel: String {
        if entry.hidesQuota { return language.text("Your quota", "个人额度") }
        if let snapshot = entry.snapshot, account != nil, snapshot.quotaStaleAt <= entry.date {
            return language.text("Cached quota", "额度缓存")
        }
        guard let account else { return language.text("Your quota", "个人额度剩余") }
        if !large && !language.isChinese { return language.quotaName(minutes: account.minutes) }
        return language.quotaRemaining(minutes: account.minutes, compact: false)
    }
    private var quotaValue: String {
        if entry.hidesQuota { return language.text("Hidden", "已隐藏") }
        if let remaining { return "\(remaining)%" }
        return account == nil ? language.text("Not synced", "未同步") : language.text("Updating", "更新中")
    }
    private var status: String {
        guard let state = entry.snapshot else { return entry.preview ? "" : language.text("Delayed", "同步延迟") }
        let stamp = format(state.updated ?? state.generated, entry.stale ? .compact : .time)
        return entry.stale
            ? language.text("Cached \(stamp)", "\(stamp) 缓存")
            : language.text("Updated \(stamp)", "\(stamp) 更新")
    }

    private var header: some View {
        HStack(spacing: 6) {
            OpenAIMark()
                .fill(palette.primary)
                .frame(width: large ? 21 : 19, height: large ? 21 : 19)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text("Codex Reset")
                .font(.system(size: large ? 15 : 14, weight: .semibold))
                .accessibilityLabel(
                    language.text("Codex Reset, open codex-reset.com", "Codex Reset，查看 codex-reset.com"))
            Spacer(minLength: 4)
            if !status.isEmpty {
                Text(status).foregroundStyle(entry.stale ? palette.forecast : palette.subtle)
                Text("·").foregroundStyle(palette.subtle)
            }
            Text(TimeText.zone(entry.date)).foregroundStyle(palette.subtle)
        }
        .font(.system(size: large ? 12 : 11, weight: .regular))
        .monospacedDigit()
    }

    private var nextLabel: some View {
        HStack(spacing: 6) {
            Text(
                next.map { language.slotLabel(deadline: $0.deadline) }
                    ?? language.text("Next site-wide reset", "下次全站重置")
            )
            .font(.system(size: large ? 14 : 12, weight: .medium))
            .foregroundStyle(palette.subtle)
            if let count = entry.countText(language) {
                Text(count)
                    .font(.system(size: large ? 12 : 11, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .foregroundStyle(palette.forecast)
                    .background(palette.forecast.opacity(0.14), in: Capsule())
                    .widgetAccentable()
            }
        }
    }

    private func focus(timeSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: large ? 3 : 2) {
            nextLabel
            if let slot = next {
                HStack(spacing: large ? 12 : 10) {
                    Text(format(slot.time, .time))
                        .font(.system(size: timeSize, weight: .medium, design: .rounded))
                        .tracking(-timeSize * 0.035)
                        .monospacedDigit()
                        .layoutPriority(1)
                    if large { Spacer(minLength: 0) }
                    VStack(alignment: large ? .trailing : .leading, spacing: large ? 2 : 1) {
                        Text(format(slot.time, .day))
                            .font(.system(size: large ? 19 : 13, weight: .medium))
                        Text(format(slot.time, large ? .weekday : .shortWeekday))
                            .font(.system(size: large ? 14 : 12))
                            .foregroundStyle(palette.subtle)
                    }
                }
            } else {
                Text(entry.emptyForecastText(language))
                    .font(.system(size: large ? 31 : 23, weight: .medium))
                    .frame(height: timeSize * 1.15, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var bar: some View {
        GeometryReader { bounds in
            Capsule().fill(palette.primary.opacity(0.13))
                .overlay(alignment: .leading) {
                    if let remaining, remaining > 0 {
                        Capsule().fill(quotaColor).widgetAccentable()
                            .frame(
                                width: max(bounds.size.height, bounds.size.width * CGFloat(remaining) / 100))
                    }
                }
        }
        .frame(height: large ? 7 : 4)
        .accessibilityHidden(true)
    }

    private var smallQuota: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(quotaLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.subtle)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(quotaValue)
                    .font(.system(size: remaining == nil ? 16 : 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if !language.isChinese && remaining != nil {
                    Text("left").font(.system(size: 12, weight: .medium))
                }
            }
            .foregroundStyle(remaining == nil ? palette.subtle : quotaColor)
            .frame(height: 31)
            if remaining != nil { bar }
        }
        .frame(width: language.isChinese ? 78 : 88, alignment: .trailing)
        .accessibilityElement(children: .combine)
        .privacySensitive()
    }

    private var largeQuota: some View {
        VStack(spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(quotaLabel).font(.system(size: 14, weight: .medium))
                Spacer()
                Text(quotaValue)
                    .font(.system(size: remaining == nil ? 16 : 24, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(remaining == nil ? palette.subtle : quotaColor)
            }
            if remaining != nil { bar }
        }
        .accessibilityElement(children: .combine)
        .privacySensitive()
    }

    private func detail(_ label: String, date: Date?, fallback: String? = nil, forecast: Bool = false)
        -> some View
    {
        HStack(alignment: .firstTextBaseline, spacing: large ? 8 : 5) {
            Text(label).foregroundStyle(palette.subtle)
            if large { Spacer(minLength: 3) }
            if let fallback {
                Text(fallback)
            } else if let date {
                if large {
                    Text(format(date, .dayWithWeekday)).foregroundStyle(palette.subtle)
                }
                Text(format(date, large ? .time : .compact))
                    .font(.system(size: large ? 15 : 12, weight: .medium))
                    .foregroundStyle(forecast ? palette.forecast : palette.primary)
            } else {
                Text("—")
            }
        }
        .font(.system(size: large ? 13 : 11.5))
        .monospacedDigit().accessibilityElement(children: .combine)
    }

    private var history: some View {
        let label =
            large || remaining == nil
            ? language.text("Last site-wide reset", "上次全站重置") : language.text("Last reset", "上次全站")
        return detail(label, date: entry.snapshot?.last)
    }
    @ViewBuilder private var personal: some View {
        // Quota already communicates hidden, missing or expired data.
        if remaining != nil, let account {
            let label =
                large
                ? language.quotaName(minutes: account.minutes) + language.text(" resets", "重置")
                : language.text("Your reset", "个人重置")
            detail(
                label, date: account.reset,
                fallback: account.reset == nil ? language.text("Time TBD", "时间待定") : nil
            ).privacySensitive()
        }
    }
    private var divider: some View { Rectangle().fill(palette.hairline).frame(height: 0.65) }

    private var compact: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 6) {
                focus(timeSize: 40)
                Spacer(minLength: 0)
                smallQuota
            }
            .frame(maxHeight: .infinity)
            divider
            HStack(spacing: 6) {
                history
                Spacer(minLength: 2)
                personal
            }.padding(.top, 9)
        }
        .padding(.horizontal, 17).padding(.vertical, 14)
    }

    private var expanded: some View {
        let multiple = !extras.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 8)
            focus(timeSize: multiple ? 49 : 60)
            if multiple {
                Spacer(minLength: 6)
                VStack(spacing: 6) {
                    ForEach(extras, id: \.time) { slot in
                        detail(language.slotLabel(deadline: slot.deadline), date: slot.time, forecast: true)
                    }
                }
            }
            Spacer(minLength: 8)
            divider
            Spacer(minLength: 6)
            largeQuota
            Spacer(minLength: 10)
            VStack(spacing: multiple ? 7 : 12) {
                personal
                history
            }
        }
        .padding(multiple ? 18 : 20)
    }

    var body: some View {
        Group { if large { expanded } else { compact } }
            .foregroundStyle(palette.primary)
            .lineLimit(1).minimumScaleFactor(0.80)
    }
}
