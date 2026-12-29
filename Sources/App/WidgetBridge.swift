import AppKit
import WidgetKit

extension Snapshot {
    init(_ model: Presentation) {
        self.init(
            generated: model.reading?.fetchedAt ?? model.now,
            last: model.feed?.last,
            times: model.slots.map { Slot(time: $0.time, deadline: $0.deadline) },
            account: model.windows.map {
                Quota(remaining: $0.remaining, minutes: $0.windowDurationMins, reset: $0.resetsAt)
            },
            updated: model.feed?.updated, untimedUntil: model.untimedUntil)
    }
}

@MainActor final class WidgetBridge {
    private var prior: Snapshot?
    private var lastReload = Date.distantPast
    private var lastCheck = Date.distantPast
    private var checking = false
    static let kind = "ResetWatchWidget"
    var added: (() -> Void)?

    func publish(_ model: Presentation, force: Bool = false) {
        let prefs = UserDefaults.standard
        let item = Snapshot(model).forWidget(hidingQuota: prefs.bool(forKey: "hideWidgetQuota"))
        if force || item != prior {
            do {
                try SummaryFile.write(item, home: FileManager.default.homeDirectoryForCurrentUser)
                if prefs.object(forKey: "widgetSnapshot") != nil {
                    prefs.removeObject(forKey: "widgetSnapshot")
                }
                prefs.set(true, forKey: "summaryWritten")
            } catch {
                prefs.set(false, forKey: "summaryWritten")
                return
            }
            let shouldReload =
                force || prior?.last != item.last || prior?.times != item.times
                || prior?.untimedUntil != item.untimedUntil
                || prior?.hidesQuota != item.hidesQuota || prior?.account != item.account
                || Date().timeIntervalSince(lastReload) >= 900
            prior = item
            if shouldReload {
                lastReload = Date()
                WidgetCenter.shared.reloadTimelines(ofKind: Self.kind)
            }
        }
        if force || Date().timeIntervalSince(lastCheck) > 45 { check() }
    }

    func check() {
        if checking { return }
        lastCheck = Date()
        checking = true
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.checking = false
                let prefs = UserDefaults.standard
                switch result {
                case .success(let items):
                    let configured = items.filter { $0.kind == Self.kind }
                    prefs.set(configured.map { String(describing: $0.family) }, forKey: "widgetFamilies")
                    prefs.removeObject(forKey: "registrationError")
                    if !configured.isEmpty { self.added?() }
                case .failure(let error):
                    let e = error as NSError
                    prefs.set(e.domain + " " + String(e.code), forKey: "registrationError")
                }
            }
        }
    }
}
