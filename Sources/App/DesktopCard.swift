import AppKit

struct Presentation {
    var reading: Reading?
    var mode = ReminderMode.standard
    var style = AlertStyle.standard
    var feed: Forecast?
    var slots: [Slot] = []
    var untimedUntil: Date?
    var extra: CGFloat { CGFloat(max(0, min(slots.count, 3) - 1)) * 29 + (slots.count > 3 ? 21 : 0) }
    var offline = false
    var postsUnavailable = false
    var postHint = false
    var stale: Bool { offline || (feed.map { now.timeIntervalSince($0.updated) > 900 } ?? false) }
    var nextStatus: String {
        let language = WatchLanguage.current
        if stale || feed == nil { return language.text("Awaiting update", "等待同步") }
        if postHint { return language.text("Tibo post · Time TBD", "原帖预告，时间待定") }
        if untimedUntil != nil { return language.text("Time to be announced", "已有预告，时间待定") }
        if postsUnavailable { return language.text("Posts unavailable", "原帖暂不可用") }
        return language.text("None announced yet", "暂无下次预告")
    }
    var unread = false
    var footer: NSRect { NSRect(x: 14, y: height - 35, width: 138, height: 31) }
    var loading = false
    var error: String?
    var now = Date()
    private static let quotaStep: CGFloat = 90
    var quotaFrame: NSRect {
        let additional = max(0, (reading?.windows.count ?? 0) - 1)
        return NSRect(x: 0, y: 46, width: Self.width, height: 101 + CGFloat(additional) * Self.quotaStep)
    }
    var height: CGFloat { quotaFrame.maxY + 105 + extra }
    static let width: CGFloat = 338
    var windows: [UsageWindow] { reading?.ordered() ?? [] }
    var bell: NSRect { NSRect(x: 292, y: 10, width: 34, height: 34) }

    private func age(of reset: Date, language: WatchLanguage) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(reset)))
        switch seconds {
        case ..<60: return language.text("Just now", "刚刚")
        case ..<3600: return language.text("\(seconds/60)m ago", "\(seconds/60) 分钟前")
        case ..<86400: return language.text("\(seconds/3600)h ago", "\(seconds/3600) 小时前")
        default: return language.text("\(seconds/86400)d ago", "\(seconds/86400) 天前")
        }
    }

    func render(in bounds: NSRect) {
        let language = WatchLanguage.current
        Ink.surface(bounds, radius: 23)
        Ink.mark(NSRect(x: 19, y: 16, width: 23, height: 23))
        Ink.text("Codex Reset", 49, 27, 16, .semibold, Ink.white, rounded: true)
        let globallyActive = style != .off || mode != .off
        Ink.rgb(0xE1FFF9, 0.09).setFill()
        NSBezierPath(ovalIn: bell.insetBy(dx: 2, dy: 2)).fill()
        Ink.symbol(
            !globallyActive ? "bell.slash" : "bell.fill", bell.insetBy(dx: 8, dy: 8),
            globallyActive ? Ink.mint : Ink.muted)
        if unread {
            Ink.orange.setFill()
            NSBezierPath(ovalIn: NSRect(x: 317, y: 14, width: 8, height: 8)).fill()
        }
        let state =
            stale
            ? language.text("Delayed", "同步延迟")
            : feed != nil ? language.text("Live", "监测中") : language.text("Syncing", "连接中")
        let color = stale ? Ink.orange : Ink.mint
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 229, y: 24, width: 6, height: 6)).fill()
        Ink.text(state, 241, 27, 11, .medium, color, maxWidth: 48)

        drawQuota(in: quotaFrame, language: language)
        Ink.rgb(0xC1DAEE, 0.14).setFill()
        NSRect(x: 20, y: quotaFrame.maxY, width: 298, height: 1).fill()
        let lastY = quotaFrame.maxY + 23
        let nextY = lastY + 29
        let left: CGFloat = 20
        if let f = feed {
            // Keep dates and clocks aligned as the relative times change.
            let labelX: CGFloat = 43
            let dayX: CGFloat = 140
            let clockX: CGFloat = language.isChinese ? 211 : 202
            let right = Self.width - left
            func resetRow(_ label: String, _ date: Date, _ y: CGFloat, upcoming: Bool) {
                let tint = upcoming ? Ink.orange : Ink.white
                Ink.text(label, labelX, y, 13, .semibold, Ink.muted, maxWidth: dayX - labelX - 8)
                Ink.text(
                    TimeText.format(date, .day), dayX, y, 15, .semibold, tint,
                    rounded: true, maxWidth: clockX - dayX - 6)
                Ink.text(TimeText.clock(date), clockX, y, 15, .semibold, tint, rounded: true, maxWidth: 46)
                let detail =
                    upcoming
                    ? TimeText.forecastCountdown(date.timeIntervalSince(now))
                    : age(of: date, language: language)
                Ink.text(
                    detail, right - 27, y, 11, .medium, upcoming ? Ink.orange : Ink.muted,
                    center: true, maxWidth: 54)
            }
            Ink.symbol("checkmark.circle", NSRect(x: left, y: lastY - 8, width: 16, height: 16), Ink.mint)
            resetRow(language.text("Last reset", "上次全站重置"), f.last, lastY, upcoming: false)
            if !slots.isEmpty {
                if slots.count > 1 {
                    let badge = NSRect(x: 156, y: 18, width: 60, height: 18)
                    Ink.orange.withAlphaComponent(0.14).setFill()
                    NSBezierPath(roundedRect: badge, xRadius: 9, yRadius: 9).fill()
                    Ink.text(
                        language.text("\(slots.count) resets", "\(slots.count) 场预告"),
                        badge.midX, badge.midY, 11, .semibold, Ink.orange,
                        center: true, maxWidth: badge.width - 8)
                }
                for (i, next) in slots.prefix(3).enumerated() {
                    let h = nextY + CGFloat(i) * 29
                    Ink.symbol("clock", NSRect(x: left, y: h - 8, width: 16, height: 16), Ink.orange)
                    resetRow(next.label, next.time, h, upcoming: true)
                }
                if slots.count > 3 {
                    Ink.text(
                        language.text(
                            "\(slots.count-3) more. Click the bell for all times.",
                            "另有 \(slots.count-3) 场，点铃铛查看全部预告"),
                        labelX, nextY + 82, 11, .medium, Ink.muted, maxWidth: right - labelX)
                }
            } else {
                Ink.symbol("clock", NSRect(x: left, y: nextY - 8, width: 16, height: 16), Ink.orange)
                Ink.text(
                    language.text("Next reset", "下次全站重置"), labelX, nextY, 13, .semibold, Ink.muted,
                    maxWidth: dayX - labelX - 8)
                Ink.text(
                    nextStatus,
                    dayX, nextY, 13, .medium, Ink.muted, maxWidth: right - dayX)
            }
        } else {
            Ink.text(language.text("Site-wide resets", "全站重置"), left, lastY, 15, .semibold, Ink.white)
            Ink.text(
                offline
                    ? language.text("Can’t reach Codex Reset. Retrying…", "暂时连不上 Codex Reset，将自动重试")
                    : language.text("Checking for resets and announcements…", "正在获取最新重置和预告…"),
                left, nextY, 13, .regular, Ink.muted, maxWidth: 298)
        }
        Ink.text("codex-reset.com", 21, height - 20, 11, .medium, Ink.muted)
        Ink.symbol("arrow.up.right", NSRect(x: 114, y: height - 25, width: 10, height: 10), Ink.muted)
        Ink.text(TimeText.zone(now), 164, height - 20, 11, .medium, Ink.muted, center: true, maxWidth: 68)
        let status: String
        if loading {
            status = language.text("Syncing quota…", "正在同步额度…")
        } else if let reading, error != nil {
            status = language.text("Quota cached ", "额度缓存 ") + TimeText.clock(reading.fetchedAt)
        } else if error != nil {
            status = language.text("Quota sync failed", "个人额度同步失败")
        } else if let feed {
            status = language.text("Updated  ", "全站更新  ") + TimeText.clock(feed.fetched)
        } else {
            status = language.text("Retrying…", "正在重试")
        }
        Ink.text(
            status, 268, height - 20, 11, .medium, error == nil ? Ink.muted : Ink.orange, center: true,
            maxWidth: 105)
    }

    private func drawQuota(in frame: NSRect, language: WatchLanguage) {
        let windows = self.windows
        if windows.isEmpty {
            Ink.text(
                error == nil
                    ? language.text("Checking your quota…", "正在读取个人额度…")
                    : language.text("Quota unavailable", "暂时无法读取个人额度"),
                21, frame.midY - 16, 18, .semibold, Ink.white, maxWidth: 296)
            Ink.text(
                error == nil
                    ? language.text("Connecting to Codex on this Mac", "正在连接本机 Codex")
                    : language.text("Check sign-in and network. Click to retry.", "请检查登录和网络，点按此处重试"),
                21, frame.midY + 17, 13, .regular, Ink.muted, maxWidth: 296)
            return
        }
        for (index, w) in windows.enumerated() {
            let cy = frame.minY + 44 + CGFloat(index) * Self.quotaStep
            if index > 0 {
                Ink.rgb(0xBEDFEE, 0.13).setFill()
                NSRect(x: 20, y: cy + 5 - Self.quotaStep / 2, width: 298, height: 1).fill()
            }
            let expired = w.resetsAt.map { $0 <= now } ?? false
            if let date = w.resetsAt, date > now {
                let parts = TimeText.countdown(date.timeIntervalSince(now))
                let mainSize: CGFloat = windows.count == 1 ? 34 : 32
                var x: CGFloat = 20
                for part in parts {
                    let maxSize: CGFloat = parts.count == 3 ? 46 : 86
                    x +=
                        Ink.text(
                            part.0, x, cy, mainSize, .semibold, Ink.white, rounded: true, maxWidth: maxSize)
                        + 3
                    x += Ink.text(part.1, x, cy + 7, 14, .medium, Ink.muted) + 9
                }
            } else {
                Ink.text(
                    expired ? language.text("Reset due", "已到重置时间") : language.text("Time unknown", "暂无重置时间"),
                    20, cy, 23, .semibold, Ink.white, maxWidth: 210)
            }
            let ty = cy + 36
            Ink.symbol("calendar", NSRect(x: 21, y: ty - 8, width: 16, height: 16), Ink.muted)
            let detail: String
            if expired {
                detail = language.text("Waiting for a quota update", "等待 Codex 更新额度")
            } else if let date = w.resetsAt {
                let time = TimeText.dateTime(date)
                detail = language.text("Resets \(time)", "\(time) 重置")
            } else {
                detail = language.text("Waiting for a reset time", "等待 Codex 返回时间")
            }
            Ink.text(detail, 44, ty, 13, .medium, Ink.muted, maxWidth: 187)
            let center = NSPoint(x: 277, y: cy + 5)
            let radius: CGFloat = windows.count == 1 ? 37 : 34
            let active = w.remaining <= 15 ? Ink.orange : Ink.mint
            let track = NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            track.lineWidth = 5
            Ink.rgb(0xD4F7FF, 0.13).setStroke()
            track.stroke()
            if w.remaining > 0 && !expired {
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: center, radius: radius, startAngle: -90,
                    endAngle: -90 + CGFloat(w.remaining) * 3.60, clockwise: false)
                arc.lineWidth = 5
                arc.lineCapStyle = .round
                active.setStroke()
                arc.stroke()
            }
            Ink.text(
                expired ? "—" : "\(w.remaining)%", center.x, center.y - 8, 21, .bold, Ink.white, center: true,
                rounded: true, maxWidth: 58)
            // The lower arc leaves room for about five full-width characters.
            Ink.text(
                language.quotaRemaining(minutes: w.windowDurationMins, compact: true),
                center.x, center.y + 12, 10, .medium, Ink.muted, center: true, maxWidth: 49)
        }
    }
}

final class CardView: NSView {
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var model = Presentation() { didSet { needsDisplay = true } }
    var onMenu: ((NSEvent?) -> Void)?

    override func accessibilityPerformPress() -> Bool {
        guard let show = onMenu else { return false }
        show(nil)
        return true
    }
    var onMove: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onLink: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) { model.render(in: bounds) }

    override func rightMouseDown(with event: NSEvent) { onMenu?(event) }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if model.footer.contains(point) {
            onLink?()
            return
        }
        if model.bell.contains(point) || event.modifierFlags.contains(.control) {
            onMenu?(event)
            return
        }
        if event.clickCount == 2 {
            onRefresh?()
            return
        }
        if model.windows.isEmpty && model.error != nil && model.quotaFrame.contains(point) {
            onRefresh?()
            return
        }
        window?.performDrag(with: event)
        onMove?()
    }
}
