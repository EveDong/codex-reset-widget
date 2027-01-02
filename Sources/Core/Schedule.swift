import Foundation

struct Slot: Codable, Equatable {
    var time: Date
    var deadline: Bool
    var label: String { WatchLanguage.current.slotLabel(deadline: deadline) }
    var key: Int { Int(time.timeIntervalSince1970 / 60) }

    func text(compact: Bool = false) -> String {
        let when = TimeText.format(time, compact ? .compact : .withWeekday)
        return deadline ? WatchLanguage.current.text("By \(when)", "\(when) 前") : when
    }
}

struct Announcement: Codable, Equatable {
    var posted: Date
    var id: String?
    var slots: [Slot]
    var key: String { id ?? String(Int(posted.timeIntervalSince1970)) }
    var source: URL? {
        guard let id, (8...23).contains(id.count), id.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return URL(string: "https://x.com/thsottiaux/status/" + id)
    }

    static func read(_ row: [String: Any], at date: Date) -> Announcement {
        let id = (row["tweet_id"] ?? row["id"]) as? String
        let summary = row["summary"] as? String ?? ""
        let multi = ExplicitTimes.parse(String(summary.prefix(1600)), published: date)
        let by =
            summary.range(
                of: #"\b(by|before|no later than)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        var windows = (row["windows"] ?? row["official_windows"]) as? [[String: Any]] ?? []
        if windows.isEmpty, let w = (row["window"] ?? row["official_window"]) as? [String: Any] {
            windows = [w]
        }
        var items: [Slot] = []
        for w in windows {
            guard let target = Forecast.timestamp(w["end_at"]) ?? Forecast.timestamp(w["target_at"]) else {
                continue
            }
            items.append(Slot(time: target, deadline: w["target_kind"] as? String != "exact"))
        }
        if multi.count > 1 && items.count < 2 {
            items = multi.map { Slot(time: $0, deadline: by) }
        }
        return Announcement(posted: date, id: id, slots: items.sorted { $0.time < $1.time })
    }
}

extension Forecast {

    static func timeline(_ data: Data, at now: Date) throws -> Forecast {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rows = root["events"] as? [[String: Any]],
            let updated = timestamp(root["updated_at"]), updated <= now.addingTimeInterval(300)
        else { throw FeedError.invalid }
        var last: Date?
        var list: [Announcement] = []
        var confirmations: [Date] = []
        for row in rows {
            guard row["group"] as? String == "reset", row["banked_grant"] as? Bool != true,
                let status = row["announcement_state"] as? String,
                let date = timestamp(row["announced_at"]), date <= now, date <= updated
            else { continue }
            if status == "announced" {
                last = max(last ?? .distantPast, date)
                confirmations.append(date)
            }
            guard status == "hinted" || status == "announced", now.timeIntervalSince(date) < 31 * 86400 else {
                continue
            }
            let message = Announcement.read(row, at: date)
            if status == "hinted" || message.slots.count > 1 { list.append(message) }
        }
        guard let last else { throw FeedError.invalid }
        list = list.filter { a in
            (a.posted > last || a.slots.count > 1)
                && (a.slots.isEmpty
                    ? now.timeIntervalSince(a.posted) < 48 * 3600 : a.slots.contains { $0.time > now })
        }.sorted { $0.posted < $1.posted }
        let latest = list.last
        return Forecast(
            last: last, fetched: now, updated: updated, signal: latest?.posted,
            deadline: latest?.slots.first?.time,
            announcements: list, confirmations: confirmations.sorted())
    }
}

struct ScheduleBook: Codable {
    var reports: [String: Announcement] = [:]
    var consumed: Set<Int> = []
    var last: Date?
    var lastUpdate: Date?
    var checkedTimeline: Date?
    var checkedPosts: Date?
    var postHint: Announcement?
    // Keep a timestamp after an upgrade so the same post cannot return when its slot expires.
    var seenPostAt: Date?
    var recent: [Announcement] { reports.values.sorted { $0.posted > $1.posted } }

    func pending(_ now: Date) -> [Slot] {
        var seen: Set<Int> = []
        return recent.flatMap(\.slots).filter { item in
            item.time > now && !consumed.contains(item.key) && seen.insert(item.key).inserted
        }.sorted { $0.time < $1.time }
    }

    func untimedUntil(_ now: Date) -> Date? {
        if let post = activePost(now) { return post.posted.addingTimeInterval(48 * 3600) }
        guard
            let latest = recent.first(where: {
                $0.slots.isEmpty && $0.posted > (last ?? .distantPast) && $0.posted <= now
            })
        else { return nil }
        let end = latest.posted.addingTimeInterval(48 * 3600)
        return now < end ? end : nil
    }

    func hasUntimed(_ now: Date) -> Bool {
        untimedUntil(now) != nil
    }
    mutating func update(_ feed: Forecast, now: Date, mode: AlertStyle) -> [Notice] {
        if let prev = last, feed.last < prev { return [] }
        if let previous = lastUpdate, feed.updated < previous { return [] }
        let original = last
        let alreadyHinted = activePost(now).map { $0.posted > feed.last } ?? false
        let previousTimes = Set(pending(now).map(\.key))
        var untimed = false
        var revised = false
        let changes = feed.announcements ?? []
        for a in changes where a.posted <= now {
            // Reports can share an instant across the timeline and forecast API.
            let match =
                reports[a.key] ?? recent.first { $0.posted == a.posted && ($0.id == nil || a.id == nil) }
            if let match {
                if match.slots.count > 1 && a.slots.count <= 1 { continue }
                if !match.slots.isEmpty && a.slots.isEmpty { continue }
                if match.slots != a.slots { revised = true }
                reports.removeValue(forKey: match.key)
            } else if a.slots.isEmpty && a.posted > feed.last {
                untimed = true
            }
            reports[a.key] = a
        }
        let confirmed = (feed.confirmations ?? [feed.last]).filter { $0 > (original ?? feed.last) }.sorted()
        for date in confirmed {
            // Consume at most one matching slot. A later date in the same announcement survives.
            let candidates = reports.values.filter { $0.posted < date }.flatMap(\.slots)
                .filter { !consumed.contains($0.key) && $0.time >= date.addingTimeInterval(-3600) }
                .sorted { $0.time < $1.time }
            if let hit = candidates.first {
                let early = hit.time.timeIntervalSince(date)
                if early <= (hit.deadline ? 86400 : 3600) { consumed.insert(hit.key) }
            }
        }
        last = feed.last
        lastUpdate = feed.updated
        if activePost(now) == nil { postHint = nil }
        for a in changes where a.posted > feed.last && a.posted <= now {
            seenPostAt = max(seenPostAt ?? .distantPast, a.posted)
            if a.posted >= (postHint?.posted ?? .distantFuture)
                || a.slots.contains(where: { $0.time > now && !consumed.contains($0.key) })
            {
                postHint = nil
            }
        }
        reports = reports.filter { _, a in
            if a.slots.isEmpty { return a.posted > feed.last && now.timeIntervalSince(a.posted) < 48 * 3600 }
            return a.slots.contains { $0.time > now.addingTimeInterval(-7200) }
        }
        consumed = consumed.filter { $0 >= Int(now.timeIntervalSince1970 / 60) - 1440 }
        guard original != nil, mode == .both else { return [] }
        let added = pending(now).filter { !previousTimes.contains($0.key) }
        let language = WatchLanguage.current
        if !added.isEmpty {
            let title =
                revised
                ? language.text("Codex reset time changed", "Codex 重置预告时间有变")
                : language.text(
                    added.count == 1
                        ? "New Codex reset announced" : "\(added.count) new Codex resets announced",
                    "Codex 新增 \(added.count) 场重置预告")
            let text = added.prefix(2).map { $0.text(compact: true) + " " + TimeText.zone($0.time) }.joined(
                separator: language.text(" · ", "、"))
            let end =
                added.count > 2
                ? language.text(". See all in the menu bar.", "等，菜单栏可看全部。")
                : language.text(".", "。")
            return [Notice(heading: title, message: text + end)]
        } else if untimed && !alreadyHinted {
            return [
                Notice(
                    heading: language.text("New Codex reset announced", "Codex 新的重置预告"),
                    message: language.text(
                        "Time to be announced. Check the original post.", "具体时间待定，请查看公告原文。"))
            ]
        }
        return []
    }
}
