import AppKit

@MainActor final class Controller: NSObject, NSApplicationDelegate {
    let prefs = UserDefaults.standard
    let panel = QuietPanel(size: NSSize(width: Presentation.width, height: 252), isAlert: false)
    let card = CardView()
    let presenter = AlertPresenter()
    let bridge = WidgetBridge()
    var statusItem: NSStatusItem?
    var showCard: Bool { prefs.bool(forKey: "showExtraDesktopCard") }
    var tracking = Tracking()
    var book = ScheduleBook()
    var reading: Reading?
    var personal = ReminderMode.standard
    var global = AlertStyle.standard
    var fetchedAlerts = Set<String>()
    var history: [String] = []
    var userError: String?
    var fetchingPublic = false, fetchingAccount = false
    var refreshAgain = false
    var nextFetch = Date.distantPast
    var nextAccount = Date.distantPast
    var personalErrors = 0
    var asleep = false
    var lastWake = Date.distantPast
    var postsUnavailable = false
    var timer: Timer?
    var foregroundUntil = Date.distantPast
    var unread = false

    // MARK: - Persistence

    private func load<T: Decodable>(_ key: String) -> T? {
        guard let data = prefs.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func save<T: Encodable>(_ object: T, key: String) {
        prefs.set(try? JSONEncoder().encode(object), forKey: key)
    }

    private func restoreState() {
        personal = prefs.string(forKey: "personal").flatMap(ReminderMode.init) ?? .standard
        global = prefs.string(forKey: "global").flatMap(AlertStyle.init) ?? .standard
        tracking = load("tracking") ?? Tracking()
        if let restored: ScheduleBook = load("schedule-v2") {
            book = restored
        } else if let prior = tracking.forecast {
            // Migrate an earlier single forecast without replaying its alerts.
            var base = prior
            if let sig = prior.signal, prior.announcements == nil {
                base.announcements = [
                    Announcement(
                        posted: sig, id: nil,
                        slots: prior.deadline.map { [Slot(time: $0, deadline: true)] } ?? [])
                ]
            }
            _ = book.update(base, now: Date(), mode: .off)
        }
        reading = load("account")
        fetchedAlerts = Set(prefs.stringArray(forKey: "fired") ?? [])
        unread = prefs.bool(forKey: "unread")
        history = prefs.stringArray(forKey: "history") ?? []
    }

    // MARK: - Application lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
            let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            })
        {
            other.activate(options: [])
            NSApp.terminate(nil)
            return
        }

        restoreState()
        installDesktopCard()
        installMenuBarItem()
        bridge.added = { [weak self] in
            guard let self else { return }
            if !self.showCard { self.panel.orderOut(nil) }
        }
        render()
        restorePosition()
        if showCard { panel.orderFrontRegardless() }
        observeSystemEvents()
        tick()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        peek()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(FeedReader.homepage) { openSource() }
    }

    private func observeSystemEvents() {
        let wc = NSWorkspace.shared.notificationCenter
        wc.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        for event in [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            wc.addObserver(self, selector: #selector(wake), name: event, object: nil)
        }
        for event in [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
        ] {
            wc.addObserver(self, selector: #selector(screenOff), name: event, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoneChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoneChanged), name: .NSSystemClockDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(localeChanged), name: NSLocale.currentLocaleDidChangeNotification,
            object: nil)
    }

    @objc func willSleep() {
        asleep = true
        timer?.invalidate()
        screenOff()
    }

    @objc func screenOff() { presenter.screenAsleep = true }

    @objc func localeChanged() {
        render()
        bridge.publish(card.model, force: true)
    }

    @objc func zoneChanged() {
        NSTimeZone.resetSystemTimeZone()
        tick()
        bridge.publish(card.model, force: true)
    }

    @objc func wake() {
        presenter.flush()
        presenter.setup()
        let now = Date()
        // Coalesce screen, session and system wake notifications. Give Wi-Fi a moment to rejoin.
        guard asleep || now.timeIntervalSince(lastWake) > 5 else { return }
        asleep = false
        lastWake = now
        tracking.resetBackoff()
        save(tracking, key: "tracking")
        personalErrors = 0
        nextFetch = now.addingTimeInterval(4)
        if userError != nil || now.timeIntervalSince(reading?.fetchedAt ?? .distantPast) > 120 {
            nextAccount = nextFetch
        }
        tick()
    }
}
