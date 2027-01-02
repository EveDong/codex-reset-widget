import AppKit

extension Controller {

    private func deliver(_ item: Notice) {
        history.insert(
            TimeText.format(Date(), .history) + "  " + item.heading + "  " + item.message, at: 0)
        history = Array(history.prefix(8))
        prefs.set(history, forKey: "history")
        unread = true
        prefs.set(true, forKey: "unread")
        presenter.send(item)
    }

    private func due(_ now: Date) {
        let alerts = Reminder.events(reading, personal)
        let ready = Reminder.ready(alerts, now: now, past: fetchedAlerts)
        for a in ready {
            fetchedAlerts.insert(a.id)
            fetchedAlerts = Set(fetchedAlerts.sorted().suffix(50))
            prefs.set(Array(fetchedAlerts), forKey: "fired")
            deliver(a.notice)
            if a.lead == 0 { nextAccount = .distantPast }
        }
    }

    @objc func refresh() {
        tracking.resetBackoff()
        nextFetch = .distantPast
        nextAccount = .distantPast
        tick()
    }

    func tick() {
        guard !asleep else { return }
        let now = Date()
        due(now)
        if !fetchingPublic && now >= max(nextFetch, tracking.earliest(now)) { updatePublic() }
        if !fetchingAccount && now >= nextAccount { updatePersonal() }
        render()

        // Use a single one-shot timer for countdown boundaries, alerts and network polls.
        let updates = Reminder.events(reading, personal).map(\.due).filter { $0 > now }
        let resets = reading?.windows.compactMap(\.resetsAt) ?? []
        let forecasts = card.model.slots.prefix(3).map(\.time)
        var target = now.addingTimeInterval(60)
        for date in resets + forecasts where date > now {
            let distance = date.timeIntervalSince(now)
            let step: Double = distance <= 60 ? 1 : 60
            target = min(
                target, now.addingTimeInterval(max(0.15, distance - (ceil(distance / step) - 1) * step)))
        }
        for item in updates { target = min(target, item) }
        if let boundary = forecasts.first { target = min(target, boundary) }
        if !fetchingPublic { target = min(target, max(nextFetch, tracking.earliest(now))) }
        if !fetchingAccount { target = min(target, nextAccount) }
        timer?.invalidate()
        let newTimer = Timer(fire: max(target, Date().addingTimeInterval(0.1)), interval: 0, repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = newTimer
        RunLoop.main.add(newTimer, forMode: .common)
    }

    private func updatePublic() {
        fetchingPublic = true
        let start = Date()
        let endpoint = book.endpoint(at: start, tracking: tracking)
        if endpoint == .timeline { book.checkedTimeline = start }
        if endpoint == .feed { book.checkedPosts = start }
        tracking.lastAttempt = start
        save(tracking, key: "tracking")
        Task {
            var notices: [Notice] = []
            defer {
                save(book, key: "schedule-v2")
                save(tracking, key: "tracking")
                for item in notices { deliver(item) }
                fetchingPublic = false
                tick()
            }
            do {
                let data = try await PublicAPI.fetch(endpoint)
                let now = Date()
                guard !asleep, start >= lastWake else {
                    nextFetch = lastWake.addingTimeInterval(4)
                    return
                }
                if endpoint == .feed {
                    if let last = book.last, let post = try PostFeed.latest(data, after: last, now: now),
                        let notice = book.acceptPost(post, now: now, mode: global)
                    {
                        notices.append(notice)
                    }
                    postsUnavailable = false
                } else {
                    let feed = try endpoint == .timeline
                        ? Forecast.timeline(data, at: now) : Forecast.decode(data, at: now)
                    let old = tracking.forecast
                    tracking.succeeded()
                    if let result = tracking.accept(feed, mode: global == .off ? .off : .confirmed, now: now) {
                        notices.append(result)
                    }
                    notices += book.update(feed, now: now, mode: global)
                    if let old, feed.last > old.last {
                        if fetchingAccount { refreshAgain = true } else { nextAccount = .distantPast }
                    }
                }
                nextFetch = now.addingTimeInterval(75)
            } catch {
                let now = Date()
                if endpoint == .feed {
                    // A supplemental outage cannot invalidate the primary reset record.
                    postsUnavailable = true
                    if case FeedError.retry(let until) = error { tracking.retryAfter = until }
                    nextFetch = now.addingTimeInterval(75)
                } else {
                    tracking.failure(error, at: now)
                    nextFetch = tracking.earliest(now)
                }
                if start < lastWake || now.timeIntervalSince(lastWake) < 35 {
                    tracking.resetBackoff()
                    nextFetch = lastWake.addingTimeInterval(4)
                }
            }
        }
    }

    private func updatePersonal() {
        fetchingAccount = true
        let start = Date()
        Task {
            let result = await Task.detached(priority: .utility) { Result { try UsageReader.read() } }.value
            let now = Date()
            // A pre-sleep CLI response may be hours old. Never timestamp it as fresh.
            if start < lastWake || asleep {
                fetchingAccount = false
                refreshAgain = false
                nextAccount = lastWake.addingTimeInterval(4)
                tick()
                return
            }
            due(now)
            switch result {
            case .success(let windows):
                userError = nil
                personalErrors = 0
                let latest = Reading(windows: windows, fetchedAt: now)
                reading = latest
                save(latest, key: "account")
                let old = windows.contains { ($0.resetsAt ?? .distantFuture) <= now }
                let next = windows.compactMap(\.resetsAt).filter { $0 > now }.min()
                nextAccount = min(now.addingTimeInterval(old ? 90 : 600), next ?? .distantFuture)
            case .failure(let error):
                userError = error.localizedDescription
                personalErrors = min(5, personalErrors + 1)
                let delay = QuotaRetry.delay(failures: personalErrors, started: start, wake: lastWake)
                nextAccount = now.addingTimeInterval(delay)
            }
            if refreshAgain {
                refreshAgain = false
                nextAccount = .distantPast
            }
            fetchingAccount = false
            tick()
        }
    }
}
