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
        nextFetch = .distantPast
        nextAccount = .distantPast
        tick()
    }

    func tick() {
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
        tracking.lastAttempt = Date()
        save(tracking, key: "tracking")
        Task {
            do {
                let useList = Date().timeIntervalSince(book.checkedTimeline ?? .distantPast) > 300
                if useList { book.checkedTimeline = Date() }
                let feed = try await FeedReader.fetch(timeline: useList)
                let old = tracking.forecast
                tracking.failureCount = 0
                tracking.retryAfter = nil
                var notices: [Notice] = []
                // Tracking handles confirmations. ScheduleBook merges all previews across posts.
                if let result = tracking.accept(feed, mode: global == .off ? .off : .confirmed, now: Date()) {
                    notices.append(result)
                }
                notices += book.update(feed, now: Date(), mode: global)
                save(book, key: "schedule-v2")
                nextFetch = Date().addingTimeInterval(75)
                save(tracking, key: "tracking")
                for item in notices { deliver(item) }
                if let old, feed.last > old.last {
                    if fetchingAccount { refreshAgain = true } else { nextAccount = .distantPast }
                }
            } catch {
                tracking.failure(error, at: Date())
                nextFetch = tracking.retryAfter ?? Date().addingTimeInterval(120)
                save(tracking, key: "tracking")
            }
            fetchingPublic = false
            tick()
        }
    }

    private func updatePersonal() {
        fetchingAccount = true
        Task {
            let result = await Task.detached(priority: .utility) { Result { try UsageReader.read() } }.value
            let now = Date()
            // The old window may have expired while the CLI was running.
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
                nextAccount = now.addingTimeInterval(min(900, 60 * pow(2, Double(personalErrors - 1))))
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
