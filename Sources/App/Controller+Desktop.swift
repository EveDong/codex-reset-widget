import AppKit

extension Controller {
    var autoScreen: NSScreen? { NSScreen.screens.first ?? NSScreen.main }
    var desktopLevel: NSWindow.Level { .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) }

    func installDesktopCard() {
        panel.title = "Reset Watch"
        panel.contentView = card
        card.onMenu = { [weak self] e in self?.menu(e) }
        card.onRefresh = { [weak self] in self?.refresh() }
        card.onMove = { [weak self] in self?.savePosition() }
        card.onLink = { [weak self] in self?.openSource() }
        card.setAccessibilityElement(true)
        card.setAccessibilityRole(.button)
        presenter.open = { [weak self] source in
            if source { self?.openSource() } else { self?.peek() }
        }
        presenter.setup()
    }

    @objc func displayChanged() {
        restorePosition()
        presenter.layout()
    }

    @objc func toggleCard() {
        let enable = !showCard
        prefs.set(enable, forKey: "showExtraDesktopCard")
        if enable {
            restorePosition()
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    @objc func peek() {
        if !showCard {
            DispatchQueue.main.async { [weak self] in self?.showControls() }
            return
        }
        panel.level = .floating
        panel.orderFrontRegardless()
        foregroundUntil = Date().addingTimeInterval(8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.1) { [weak self] in
            if let self, Date() >= self.foregroundUntil { self.panel.level = self.desktopLevel }
        }
    }

    func savePosition() {
        prefs.set(NSStringFromPoint(NSPoint(x: panel.frame.minX, y: panel.frame.maxY)), forKey: "position")
    }

    func restorePosition() {
        if let stored = prefs.string(forKey: "position") {
            let point = NSPointFromString(stored)
            if let area = NSScreen.screens.map(\.visibleFrame).first(where: {
                $0.contains(NSPoint(x: point.x + 20, y: point.y - 20))
            }) {
                panel.setFrameTopLeftPoint(
                    NSPoint(
                        x: min(area.maxX - panel.frame.width, max(area.minX, point.x)),
                        y: max(area.minY + panel.frame.height, min(area.maxY, point.y))))
                return
            }
        }
        if let area = autoScreen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.minX + 20, y: area.maxY - 20))
        }
    }

    @objc func resetPosition() {
        prefs.removeObject(forKey: "position")
        restorePosition()
    }

    func render() {
        var model = Presentation()
        model.mode = personal
        model.style = global
        model.feed = tracking.forecast
        model.slots = book.pending(model.now)
        model.untimedUntil = book.untimedUntil(model.now)
        model.reading = reading
        model.offline = tracking.failureCount > 0
        model.postsUnavailable = postsUnavailable
        model.postHint = book.activePost(model.now) != nil
        model.unread = unread
        model.error = userError
        model.loading = fetchingAccount
        if panel.frame.height != model.height {
            let top = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
            panel.setContentSize(NSSize(width: Presentation.width, height: model.height))
            panel.setFrameTopLeftPoint(top)
            restorePosition()
        }
        card.model = model
        let language = WatchLanguage.current
        let personalText = model.windows.map { win in
            let label = language.quotaRemaining(minutes: win.windowDurationMins, compact: false)
            let reset =
                win.resetsAt.map {
                    let when = TimeText.format($0, .precise)
                    return language.text("  Resets \(when)", "  \(when) 重置")
                } ?? ""
            return label + " " + String(win.remaining) + "%" + reset
        }.joined(separator: "\n")
        let siteText =
            model.feed.map {
                language.text("Last site-wide reset  ", "上次全站重置  ")
                    + TimeText.format($0.last, .precise)
            } ?? ""
        let upcoming = model.slots.map { $0.label + "  " + TimeText.format($0.time, .withWeekday) }
            .joined(separator: "\n")
        let tip = [
            personalText, userError ?? "", siteText, upcoming.isEmpty ? model.nextStatus : upcoming,
            TimeText.zone(model.now) + "  ·  "
                + language.text(
                    "Drag to move, double-click to refresh, or click the bell for alerts.",
                    "拖动移动，双击刷新，点击铃铛设置提醒"),
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        bridge.publish(model)
        statusItem?.button?.toolTip =
            (["Codex Reset", siteText, upcoming, personalText].filter { !$0.isEmpty }).joined(separator: "\n")
        statusItem?.button?.title = model.slots.count > 1 ? " " + String(model.slots.count) : ""
        card.toolTip = tip
        card.setAccessibilityLabel(tip)
    }
}
