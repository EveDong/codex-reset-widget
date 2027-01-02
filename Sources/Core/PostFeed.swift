import Foundation

/// Posts can supplement a public forecast but never confirm a reset or set a clock.
enum PostFeed {
    static func latest(_ data: Data, after last: Date, now: Date) throws -> Announcement? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = root["profile"] as? [String: Any],
            profile["handle"] as? String == "thsottiaux",
            root["stale"] as? Bool == false,
            let fetched = Forecast.timestamp(root["fetched_at"]),
            (-300...900).contains(now.timeIntervalSince(fetched)),
            let tweets = root["tweets"] as? [[String: Any]]
        else { throw FeedError.invalid }

        // A reply can be tagged "other", while an unrelated newer reply is tagged "signal".
        // Match a complete, affirmative statement, never a keyword, probability or question.
        let pattern = #"(?i)^\s*(?:(?:today|tomorrow)\s*=\s*(?:codex\s+)?reset|(?:(?:we(?:'ll| will)\s+)?reset|codex reset)(?:\s+again)?\s+(?:today|tomorrow))[.!]*\s*$"#
        var latest: Announcement?
        for tweet in tweets {
            guard let text = tweet["text"] as? String, text.utf8.count <= 160,
                text.range(of: pattern, options: .regularExpression) != nil,
                let posted = Forecast.timestamp(tweet["at"]), posted > last, posted <= now,
                posted <= fetched, now.timeIntervalSince(posted) < 48 * 3600,
                posted > (latest?.posted ?? .distantPast),
                let id = tweet["id"] as? String,
                tweet["url"] as? String == "https://x.com/thsottiaux/status/" + id
            else { continue }
            let item = Announcement(posted: posted, id: id, slots: [])
            if item.source != nil { latest = item }
        }
        return latest
    }
}

extension ScheduleBook {
    func endpoint(at now: Date, tracking: Tracking) -> PublicAPI.Endpoint {
        if now.timeIntervalSince(checkedTimeline ?? .distantPast) >= 300 { return .timeline }
        // Reserve a regular poll for posts only when the primary data is healthy and current.
        if tracking.failureCount == 0, let feed = tracking.forecast, feed.last == last,
            now.timeIntervalSince(feed.updated) < 300,
            now.timeIntervalSince(checkedPosts ?? .distantPast) >= 300
        {
            return .feed
        }
        return .forecast
    }

    func activePost(_ now: Date) -> Announcement? {
        guard let postHint, let last, postHint.posted > last, postHint.posted <= now,
            now.timeIntervalSince(postHint.posted) < 48 * 3600
        else { return nil }
        return postHint
    }

    mutating func acceptPost(_ post: Announcement, now: Date, mode: AlertStyle) -> Notice? {
        guard let last, post.posted > last, post.posted <= now, post.slots.isEmpty, post.source != nil,
            now.timeIntervalSince(post.posted) < 48 * 3600, post.posted > (seenPostAt ?? .distantPast),
            pending(now).isEmpty, !hasUntimed(now)
        else { return nil }
        postHint = post
        seenPostAt = post.posted
        guard mode == .both else { return nil }
        let language = WatchLanguage.current
        return Notice(
            heading: language.text("Codex reset mentioned by Tibo", "Tibo 发布了重置预告"),
            message: language.text(
                "No exact time yet. See the original post in the menu bar.",
                "具体时间待定，可在菜单栏查看原帖。"))
    }
}
