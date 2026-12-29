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
    var unread = false
    var footer: NSRect { NSRect(x: 14, y: height - 35, width: 138, height: 31) }
    var loading = false
    var error: String?
    var now = Date()
    var height: CGFloat { ((reading?.windows.count ?? 0) > 1 ? 342 : 252) + extra }
    static let width: CGFloat = 338
    var windows: [UsageWindow] { reading?.ordered() ?? [] }
    var bell: NSRect { NSRect(x: 292, y: 10, width: 34, height: 34) }

    func render(in bounds: NSRect) {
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
        let stale = offline || (feed.map { now.timeIntervalSince($0.updated) > 900 } ?? false)
        let state = stale ? "同步延迟" : feed != nil ? "监测中" : "连接中"
        let color = stale ? Ink.orange : Ink.mint
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 229, y: 24, width: 6, height: 6)).fill()
        Ink.text(state, 241, 27, 11, .medium, color, maxWidth: 48)
        let left: CGFloat = 20
        if let f = feed {
            let elapsed = max(0, Int(now.timeIntervalSince(f.last)))
            let ago =
                elapsed < 60
                ? "刚刚"
                : elapsed < 3600
                    ? "\(elapsed/60) 分钟前" : elapsed < 86400 ? "\(elapsed/3600) 小时前" : "\(elapsed/86400) 天前"
            Ink.symbol("checkmark.circle", NSRect(x: left, y: 55, width: 16, height: 16), Ink.mint)
            Ink.text("上次全站重置", 43, 63, 13, .semibold, Ink.muted)
            Ink.text(TimeText.format(f.last, "M月d日  HH:mm"), 133, 63, 15, .semibold, Ink.white, rounded: true)
            Ink.text(ago, 287, 63, 11, .medium, Ink.muted, center: true, maxWidth: 52)
            if !slots.isEmpty {
                for (i, next) in slots.prefix(3).enumerated() {
                    let h: CGFloat = 92 + CGFloat(i) * 29
                    Ink.symbol("clock", NSRect(x: left, y: h - 8, width: 16, height: 16), Ink.orange)
                    let labelWidth = Ink.text(next.label, 43, h, 13, .semibold, Ink.muted)
                    let countShown = i == 0 && slots.count > 1
                    if countShown {
                        Ink.orange.withAlphaComponent(0.14).setFill()
                        NSBezierPath(
                            roundedRect: NSRect(x: 49 + labelWidth, y: h - 9, width: 35, height: 18),
                            xRadius: 9, yRadius: 9
                        ).fill()
                        Ink.text(
                            "\(slots.count) 场", 66.5 + labelWidth, h, 11, .semibold, Ink.orange, center: true,
                            maxWidth: 32)
                    }
                    Ink.text(
                        TimeText.format(next.time, "M/d EEE HH:mm"), slots.count > 1 ? 174 : 143, h,
                        15, .semibold, Ink.orange, rounded: true, maxWidth: slots.count > 1 ? 144 : 175)
                }
                if slots.count > 3 {
                    Ink.text("另有 \(slots.count-3) 场，点铃铛查看全部预告", 43, 174, 11, .medium, Ink.muted)
                }
            } else {
                Ink.symbol("clock", NSRect(x: left, y: 84, width: 16, height: 16), Ink.orange)
                Ink.text("下次全站重置", 43, 92, 13, .semibold, Ink.muted)
                Ink.text(untimedUntil != nil ? "已有预告，时间待定" : "暂无新预告", 133, 92, 13, .medium, Ink.muted)
            }
        } else {
            Ink.text("全站重置", left, 64, 15, .semibold, Ink.white)
            Ink.text(offline ? "暂时连不上 Codex Reset，将自动重试" : "正在获取最新重置和预告…", left, 90, 13, .regular, Ink.muted)
        }
        Ink.rgb(0xC1DAEE, 0.14).setFill()
        NSRect(x: 20, y: 115 + extra, width: 298, height: 1).fill()
        Ink.text("codex-reset.com", 21, height - 20, 11, .medium, Ink.muted)
        Ink.symbol("arrow.up.right", NSRect(x: 114, y: height - 25, width: 10, height: 10), Ink.muted)
        Ink.text(TimeText.zone(now), 164, height - 20, 11, .medium, Ink.muted, center: true, maxWidth: 68)
        let status =
            error != nil
            ? "个人额度同步失败"
            : loading ? "正在同步额度…" : (feed.map { "全站更新  " + TimeText.clock($0.fetched) } ?? "正在重试")
        Ink.text(
            status, 268, height - 20, 11, .medium, error == nil ? Ink.muted : Ink.orange, center: true,
            maxWidth: 105)
        if windows.isEmpty {
            Ink.text(error == nil ? "正在读取个人额度…" : "暂时无法读取个人额度", 21, 154 + extra, 18, .semibold, Ink.white)
            Ink.text(
                error == nil ? "正在连接本机 Codex" : "请检查登录和网络，点按此处重试", 21, 187 + extra, 13, .regular, Ink.muted)
            return
        }
        for (index, w) in windows.enumerated() {
            let cy: CGFloat = 164 + extra + CGFloat(index) * 92
            if index > 0 {
                Ink.rgb(0xBEDFEE, 0.13).setFill()
                NSRect(x: 20, y: cy - 45, width: 298, height: 1).fill()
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
                Ink.text(expired ? "已到重置时间" : "暂无重置时间", 20, cy, 23, .semibold, Ink.white)
            }
            let ty = cy + 36
            Ink.symbol("calendar", NSRect(x: 21, y: ty - 8, width: 16, height: 16), Ink.muted)
            let detail =
                expired
                ? "等待 Codex 更新额度" : w.resetsAt.map { TimeText.dateTime($0) + " 重置" } ?? "等待 Codex 返回时间"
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
            Ink.text(
                w.name + "剩余", center.x, center.y + 12, 10, .medium, Ink.muted, center: true, maxWidth: 58)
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
        if model.windows.isEmpty && model.error != nil && point.y > 108 {
            onRefresh?()
            return
        }
        window?.performDrag(with: event)
        onMove?()
    }
}
