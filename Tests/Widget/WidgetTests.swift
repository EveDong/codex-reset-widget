import Foundation
import ImageIO
import SwiftUI
import WidgetKit

@main struct WidgetTests {
    @MainActor static func main() throws {
        let now = Date(timeIntervalSince1970: 1_801_627_200)
        let account = [
            Snapshot.Quota(remaining: 55, minutes: 300, reset: now.addingTimeInterval(600)),
            Snapshot.Quota(remaining: 72, minutes: 10080, reset: now.addingTimeInterval(352800)),
        ]
        let slots = (0..<5).map {
            Snapshot.Slot(
                time: now.addingTimeInterval([14400, 79200, 183600, 291600, 374400][$0]),
                deadline: $0 % 2 == 0)
        }
        let state = Snapshot(
            generated: now, last: now.addingTimeInterval(-16320), times: Array(slots.prefix(3)),
            account: account, updated: now.addingTimeInterval(-180))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let encoded = try encoder.encode(state)
        precondition(Snapshot.decode(encoded, now: now) == state)
        precondition(Snapshot.decode(Data("{}".utf8), now: now) == nil)
        precondition(state.preferred?.remaining == 72)
        precondition(TimeText.zone(now, timeZone: TimeZone(secondsFromGMT: 19800)!) == "UTC+5:30")
        precondition(TimeText.zone(now, timeZone: TimeZone(secondsFromGMT: -12600)!) == "UTC−3:30")
        let timeline = ResetProvider.timeline(for: state, now: now)
        // A single snapshot must render correctly after changing the Mac's language.
        precondition(WatchLanguage(locale: Locale(identifier: "en_CN")) == .english)
        precondition(WatchLanguage(locale: Locale(identifier: "zh-Hans-US")) == .chinese)
        precondition(WatchLanguage(locale: Locale(identifier: "zh-Hant-TW")) == .chinese)
        precondition(WatchLanguage(locale: Locale(identifier: "fr_FR")) == .english)
        precondition(WatchLanguage.chinese.slotLabel(deadline: true) == "预计最晚重置")
        precondition(WatchLanguage.chinese.slotLabel(deadline: false) == "预告时间")
        precondition(WatchLanguage.english.slotLabel(deadline: true) == "Expected by")
        precondition(WatchLanguage.english.slotLabel(deadline: false) == "Scheduled for")
        precondition(!String(decoding: encoded, as: UTF8.self).contains("name"))
        let oldQuota = Data(#"{"remaining":72,"name":"周额度"}"#.utf8)
        let legacy = try JSONDecoder().decode(Snapshot.Quota.self, from: oldQuota)
        precondition(legacy.minutes == 10080)
        precondition(WatchLanguage.english.quotaName(minutes: legacy.minutes) == "Weekly quota")
        precondition(WatchLanguage.chinese.quotaName(minutes: legacy.minutes) == "周额度")
        let oldShort = Data(#"{"remaining":20,"name":"5 小时额度"}"#.utf8)
        let short = try JSONDecoder().decode(Snapshot.Quota.self, from: oldShort)
        precondition(short.minutes == 300)
        var legacyState = state
        legacyState.account = [short, legacy]
        precondition(legacyState.preferred == legacy)
        precondition(timeline.entries.first?.countText(.english) == "3 resets")
        precondition(timeline.entries.first?.countText(.chinese) == "3 场")
        precondition(timeline.entries.first { $0.date == slots[0].time }?.countText(.chinese) == "2 场")
        precondition(timeline.entries.first { $0.date == slots[1].time }?.countText(.chinese) == nil)
        precondition(timeline.entries.first { $0.date == slots[2].time }?.slots.isEmpty == true)
        precondition(timeline.entries.contains { $0.date == account[1].reset })
        let fallback = Forecast(lastReset: now, deadline: now.addingTimeInterval(900), updated: now)
        let combined = Snapshot.combined(state, fallback, now: now)
        precondition(combined?.last == now && combined?.preferred == account[1] && combined?.times.count == 1)
        let hidden = state.forWidget(hidingQuota: true)
        precondition(Snapshot.combined(hidden, fallback, now: now)?.hidesQuota == true)
        precondition(Snapshot.combined(hidden, fallback, now: now)?.account.isEmpty == true)
        // The older snapshot format has no untimedUntil key.
        precondition(Snapshot.decode(encoded, now: now)?.untimedUntil == nil)
        var untimed = state
        untimed.times = []
        let expiry = now.addingTimeInterval(600)
        untimed.untimedUntil = expiry
        let summary = try untimed.forWidget(hidingQuota: true).encode()
        let decoded = Snapshot.decode(summary, now: now)
        precondition(decoded?.untimedUntil == expiry && decoded?.account.isEmpty == true)
        let waiting = ResetProvider.timeline(for: decoded, now: now)
        precondition(waiting.entries.first?.emptyForecastText(.chinese) == "时间待定")
        precondition(waiting.entries.first?.countText(.chinese) == nil)
        precondition(waiting.entries.first { $0.date == expiry }?.emptyForecastText(.chinese) == "暂无预告")
        precondition(waiting.entries.first?.emptyForecastText(.english) == "Time TBD")
        precondition(
            waiting.entries.first { $0.date == expiry }?.emptyForecastText(.english) == "None announced")
        let unchanged = Forecast(lastReset: state.last!, deadline: nil, updated: now)
        precondition(Snapshot.combined(decoded, unchanged, now: now)?.untimedUntil == expiry)
        let confirmed = Forecast(lastReset: now, deadline: nil, updated: now)
        precondition(Snapshot.combined(decoded, confirmed, now: now)?.untimedUntil == nil)
        let resolved = Forecast(lastReset: state.last!, deadline: slots[0].time, updated: now)
        let timed = Snapshot.combined(decoded, resolved, now: now)
        precondition(timed?.untimedUntil == nil && timed?.pending(at: now).first == slots[0])
        print("PASS untimed announcement, exact expiry, rescheduling, confirmation and private summary")
        print(
            "PASS JSON seconds, freshest state, preferred weekly quota, time zones, timeline boundaries and count"
        )
        for localeID in ["zh-Hans", "en"] {
            for index in 0..<8 {
                let large = index % 2 == 1
                let dark = (index / 2) % 2 == 1
                let mono = index >= 4
                let width: CGFloat = index >= 4 ? 310 : 344
                let height: CGFloat = large ? (index >= 4 ? 310 : 344) : (index >= 4 ? 146 : 164)
                var current = state
                switch index {
                case 0, 1: current.times = Array(slots.prefix(1))
                case 2, 3: current.times = Array(slots.prefix(3))
                case 4, 5:
                    current.times = slots
                    current.account = [
                        .init(remaining: 100, minutes: 10080, reset: now.addingTimeInterval(9000))
                    ]
                default:
                    current.times = []
                    current.account = []
                }
                if index == 5 { current = current.forWidget(hidingQuota: true) }
                if index == 6 { current.untimedUntil = expiry }
                let content = CardContent(
                    entry: ResetEntry(date: now, snapshot: current), large: large, monochrome: mono
                )
                .frame(width: width, height: height).background {
                    if mono { dark ? Color.black : Color.white } else { WidgetSurface() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                .environment(\.locale, Locale(identifier: localeID))
                .environment(\.colorScheme, dark ? .dark : .light)
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                guard let image = renderer.cgImage, image.width == Int(width * 2),
                    image.height == Int(height * 2)
                else { fatalError("render") }
                let prefix = localeID == "en" ? "preview-en" : "preview"
                let output = URL(fileURLWithPath: ".build/\(prefix)\(index).png")
                let writer = CGImageDestinationCreateWithURL(
                    output as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(writer, image, nil)
                precondition(CGImageDestinationFinalize(writer))
            }
        }
        print("PASS 16 headless SwiftUI renders in Chinese and English")
    }
}
