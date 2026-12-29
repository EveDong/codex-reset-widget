import AppKit
import UserNotifications

final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(size: NSSize, isAlert: Bool) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        collectionBehavior =
            isAlert
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        level =
            isAlert ? .statusBar : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }
}

final class Banner: NSView {
    var dismiss: (() -> Void)?
    var open: (() -> Void)?
    var notice: Notice

    init(_ item: Notice) {
        notice = item
        super.init(frame: NSRect(x: 0, y: 0, width: 380, height: 116))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.heading + WatchLanguage.current.text(". ", "。") + item.message)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ rect: NSRect) {
        let language = WatchLanguage.current
        Ink.surface(bounds, radius: 19)
        Ink.mark(NSRect(x: 16, y: 16, width: 27, height: 27))
        Ink.text(notice.heading, 54, 27, 15, .semibold, Ink.white, maxWidth: 285)
        Ink.symbol("xmark", NSRect(x: 350, y: 19, width: 14, height: 14), Ink.muted)
        let format = NSMutableParagraphStyle()
        format.lineBreakMode = .byWordWrapping
        format.lineSpacing = 2
        let box = NSRect(x: 54, y: 45, width: 310, height: 43)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let message = notice.message as NSString
        var attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: Ink.white, .paragraphStyle: format,
        ]
        // A reset announcement can include two dates and their individual UTC offsets.
        for size: CGFloat in [13, 12, 11] {
            attributes[.font] = Ink.font(size, .regular)
            let measured = message.boundingRect(
                with: NSSize(width: box.width, height: .greatestFiniteMagnitude),
                options: options, attributes: attributes)
            if measured.height <= box.height { break }
        }
        message.draw(with: box, options: options, attributes: attributes)
        Ink.text(
            notice.preview
                ? language.text("Test notification", "测试通知")
                : notice.source ? "codex-reset.com ↗" : language.text("View details", "查看桌面组件"),
            54, 95, 11, .medium, Ink.mint)
        Ink.text(language.text("Dismiss", "知道了"), 318, 95, 12, .medium, Ink.muted, maxWidth: 46)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.x < 310 && !notice.preview { open?() }
        dismiss?()
    }
}

@MainActor final class AlertPresenter: NSObject, UNUserNotificationCenterDelegate {
    private var displayed: [QuietPanel] = []
    var open: ((Bool) -> Void)?
    private(set) var nativeEnabled = false
    var usesSystem: Bool { UserDefaults.standard.bool(forKey: "useSystem") }
    private var held: [Notice] = []
    var screenAsleep = false

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.getNotificationSettings { settings in
            let enabled = settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
            DispatchQueue.main.async { self.nativeEnabled = enabled }
        }
    }

    func toggleNative() {
        if nativeEnabled && usesSystem {
            UserDefaults.standard.set(false, forKey: "useSystem")
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async {
                self.nativeEnabled = allowed
                UserDefaults.standard.set(allowed, forKey: "useSystem")
                if !allowed {
                    let language = WatchLanguage.current
                    self.banner(
                        Notice(
                            heading: language.text("Using Reset Watch banners", "将继续使用组件横幅"),
                            message: language.text(
                                "To use macOS alerts, allow Reset Watch in System Settings → Notifications.",
                                "如需系统通知，请在系统设置的「通知」中允许 Reset Watch 提醒。"),
                            source: false))
                }
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let source = response.notification.request.content.userInfo["source"] as? Bool ?? false
        await MainActor.run { self.open?(source) }
    }

    func send(_ pending: Notice) {
        guard let item = pending.forDelivery(at: Date()) else { return }
        if screenAsleep {
            if !held.contains(item) { held.append(item) }
            return
        }
        if usesSystem && nativeEnabled {
            let content = UNMutableNotificationContent()
            content.title = item.heading
            content.body = item.message
            content.sound = .default
            content.userInfo = ["source": item.source]
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            ) { err in
                if err != nil {
                    DispatchQueue.main.async {
                        if let current = item.forDelivery(at: Date()) { self.banner(current) }
                    }
                }
            }
        } else {
            banner(item)
        }
    }

    func flush() {
        screenAsleep = false
        let pending = held
        held.removeAll()
        for item in pending { send(item) }
    }

    func banner(_ item: Notice) {
        let view = Banner(item)
        let box = QuietPanel(size: view.frame.size, isAlert: true)
        box.title = item.heading
        box.contentView = view
        box.isFloatingPanel = true
        box.level = .statusBar
        view.open = { [weak self] in self?.open?(item.source) }
        view.dismiss = { [weak self, weak box] in
            guard let self, let box else { return }
            box.orderOut(nil)
            self.displayed.removeAll { $0 === box }
            self.layout()
        }
        displayed.append(box)
        layout()
        box.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + (item.preview ? 6 : 35)) { [weak view] in
            view?.dismiss?()
        }
    }

    func layout() {
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        for (i, box) in displayed.enumerated() {
            box.setFrameTopLeftPoint(
                NSPoint(
                    x: area.maxX - box.frame.width - 16,
                    y: area.maxY - 12 - CGFloat(i) * (box.frame.height + 10)))
        }
    }
}
