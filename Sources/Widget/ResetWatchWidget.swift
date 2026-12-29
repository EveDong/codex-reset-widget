import Foundation
import SwiftUI
import WidgetKit

private let cacheKey = "forecast-v1"

struct ResetProvider: TimelineProvider {
    private var cached: Forecast? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(Forecast.self, from: data)
    }

    func placeholder(in context: Context) -> ResetEntry {
        let now = Date()
        let demo = Snapshot(
            generated: now, last: now.addingTimeInterval(-18000),
            times: [.init(time: now.addingTimeInterval(14400), deadline: true)],
            account: [.init(remaining: 72, minutes: 10080, reset: now.addingTimeInterval(302400))],
            updated: now)
        return ResetEntry(date: now, snapshot: demo, preview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (ResetEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let state = Snapshot.combined(Snapshot.read(now: now), cached, now: now)
        completion(ResetEntry(date: now, snapshot: state, preview: state == nil))
    }

    static func timeline(for state: Snapshot?, now: Date, failed: Bool = false, retry: Date? = nil)
        -> Timeline<ResetEntry>
    {
        // Maintain boundary entries even if the system defers the next network reload.
        var changes = Set<Date>()
        if let state {
            changes.insert(state.staleAt)
            changes.insert(state.quotaStaleAt)
            if let expiry = state.untimedUntil { changes.insert(expiry) }
            for slot in state.pending(at: now).prefix(10) { changes.insert(slot.time) }
            for quota in state.account { if let reset = quota.reset { changes.insert(reset) } }
        }
        let future = changes.filter { $0 > now }.sorted()
        let entries = ([now] + future).map { ResetEntry(date: $0, snapshot: state, failed: failed) }
        let next = min(now.addingTimeInterval(900), future.first ?? .distantFuture)
        return Timeline(entries: entries, policy: .after(max(next, retry ?? .distantPast)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResetEntry>) -> Void) {
        let start = Date()
        let local = Snapshot.read(now: start)
        if let local, local.last != nil, start.timeIntervalSince(local.generated) < 1800,
            local.staleAt > start
        {
            completion(Self.timeline(for: local, now: start))
            return
        }
        Task {
            let previous = cached
            var fresh: Forecast?
            var retry: Date?
            do {
                let data = try await PublicAPI.fetch(.forecast)
                if let result = Forecast.parse(data, now: Date()),
                    result.updated >= (previous?.updated ?? .distantPast),
                    result.lastReset >= (previous?.lastReset ?? .distantPast)
                {
                    UserDefaults.standard.set(try JSONEncoder().encode(result), forKey: cacheKey)
                    fresh = result
                }
            } catch FeedError.retry(let until) {
                retry = until
            } catch {
                // Retain the last valid data, marked as cached in the widget.
            }
            let now = Date()
            // Re-read after the request in case the user has hidden their quota in the meantime.
            let state = Snapshot.combined(Snapshot.read(now: now), fresh ?? previous, now: now)
            completion(Self.timeline(for: state, now: now, failed: fresh == nil, retry: retry))
        }
    }
}

#if !PREVIEW
    @main
    struct ResetWatchWidget: Widget {
        var body: some WidgetConfiguration {
            StaticConfiguration(kind: "ResetWatchWidget", provider: ResetProvider()) { entry in
                ResetView(entry: entry)
                    .widgetURL(site)
                    .containerBackground(for: .widget) { WidgetSurface() }
            }
            .configurationDisplayName("Codex Reset")
            .description(
                Text(
                    verbatim: WatchLanguage.current.text(
                        "See the last Codex reset, upcoming resets and your remaining quota in local time.",
                        "查看上次全站重置、重置预告和个人剩余额度，按本地时区显示。"))
            )
            .supportedFamilies([.systemMedium, .systemLarge])
            .contentMarginsDisabled()
        }
    }
#endif
