import AppKit
import ServiceManagement

extension Controller {

    func installMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        item.button?.image = NSImage(
            systemSymbolName: "arrow.clockwise.circle", accessibilityDescription: "Codex Reset")
        item.button?.target = self
        item.button?.action = #selector(showControls)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc func showControls() {
        bridge.check()
        menu(nil, fromStatus: true)
    }

    @objc func openSource() {
        NSWorkspace.shared.open(FeedReader.homepage)
    }

    // MARK: - Menu actions

    @objc func chooseGlobal(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let selection = AlertStyle(rawValue: value)
        else { return }
        global = selection
        prefs.set(value, forKey: "global")
        tick()
    }

    @objc func choosePersonal(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let selection = ReminderMode(rawValue: value)
        else { return }
        personal = selection
        prefs.set(value, forKey: "personal")
        tick()
    }

    @objc func copyUpcoming() {
        let times = book.pending(Date())
        guard !times.isEmpty else { return }
        var lines = ["Codex 全站重置预告"]
        for time in times {
            let label = time.label
            lines.append(
                TimeText.format(time.time, "yyyy年M月d日 EEE HH:mm") + " " + TimeText.zone(time.time) + "  "
                    + label)
        }
        lines.append(FeedReader.homepage.absoluteString)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    @objc func original(_ item: NSMenuItem) {
        if let link = item.representedObject as? String, let url = URL(string: link), url.scheme == "https",
            url.host == "x.com"
        {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func testAlert() {
        presenter.send(
            Notice(
                heading: "Reset Watch 提醒测试", message: "此为测试。全站预告、重置确认和个人额度到期会分别提醒。", source: false,
                preview: true))
    }

    @objc func native() { presenter.toggleNative() }

    @objc func login() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                try service.register()
            }
        } catch {
            presenter.banner(
                Notice(heading: "未能修改登录项", message: "可在「系统设置 → 通用 → 登录项与扩展」中管理 Reset Watch。", source: false))
        }
    }

    @objc func toggleWidgetQuota() {
        prefs.set(!prefs.bool(forKey: "hideWidgetQuota"), forKey: "hideWidgetQuota")
        bridge.publish(card.model, force: true)
    }

    @objc func quit() { NSApp.terminate(nil) }

    // MARK: - Menu contents

    func menu(_ event: NSEvent?, fromStatus: Bool = false) {
        let m = NSMenu(title: "Reset Watch")
        @discardableResult func add(
            _ title: String, _ action: Selector? = nil, to menu: NSMenu? = nil, flag: Bool = false,
            value: String? = nil
        ) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = value
            entry.state = flag ? .on : .off
            (menu ?? m).addItem(entry)
            return entry
        }
        func group(_ label: String) -> NSMenu {
            let g = NSMenu()
            add(label).submenu = g
            return g
        }
        add("本地时间  ·  " + TimeZone.autoupdatingCurrent.identifier + "  " + TimeText.zone(Date()))
        if let feed = tracking.forecast {
            add("上次全站重置   " + TimeText.format(feed.last, "M月d日 HH:mm:ss"))
        }
        let pending = book.pending(Date())
        if !pending.isEmpty {
            let schedule = group("全部预告（\(pending.count) 场）")
            for (i, t) in pending.enumerated() {
                let label = t.label
                add(
                    "\(i+1)  " + TimeText.format(t.time, "yyyy/M/d  EEE  HH:mm:ss") + "  "
                        + TimeText.zone(t.time) + "  " + label, to: schedule)
            }
            schedule.addItem(.separator())
            add("复制全部预告时间", #selector(copyUpcoming), to: schedule)
        }
        let linked = book.recent.filter {
            $0.source != nil
                && ($0.slots.isEmpty
                    || $0.slots.contains { s in pending.contains(where: { $0.key == s.key }) })
        }
        if !linked.isEmpty {
            let originals = group("查看预告原文 ↗")
            for report in linked {
                add(
                    "发布于 " + TimeText.format(report.posted, "M月d日 HH:mm") + "   ↗", #selector(original(_:)),
                    to: originals, value: report.source?.absoluteString)
            }
        }
        if let reading {
            for win in reading.ordered() {
                if let r = win.resetsAt { add(win.name + "重置   " + TimeText.format(r, "M月d日 HH:mm:ss")) }
            }
            add("个人额度更新于 " + TimeText.format(reading.fetchedAt, "M月d日 HH:mm"))
        }
        if let error = userError { add(error) }
        m.addItem(.separator())
        let site = group("全站提醒   ·   " + global.label)
        for mode in AlertStyle.allCases {
            add(mode.label, #selector(chooseGlobal(_:)), to: site, flag: mode == global, value: mode.rawValue)
        }
        let account = group("个人提醒   ·   " + personal.label)
        for mode in ReminderMode.allCases {
            add(
                mode.label, #selector(choosePersonal(_:)), to: account, flag: mode == personal,
                value: mode.rawValue)
        }
        let list = group("最近提醒")
        if history.isEmpty { add("暂无提醒", to: list) } else { for item in history { add(item, to: list) } }
        add("测试通知", #selector(testAlert))
        let nativeOn = presenter.usesSystem && presenter.nativeEnabled
        add(nativeOn ? "使用 macOS 系统通知" : "改用 macOS 系统通知…", #selector(native), flag: nativeOn)
        m.addItem(.separator())
        add("刷新数据", #selector(refresh))
        add("打开 Codex Reset", #selector(openSource))
        let ready = prefs.stringArray(forKey: "widgetFamilies") ?? []
        add(ready.isEmpty ? "桌面右键 → 编辑小组件 → Reset Watch" : "系统小组件已添加")
        add("在小组件显示个人额度", #selector(toggleWidgetQuota), flag: !prefs.bool(forKey: "hideWidgetQuota"))
        if prefs.object(forKey: "summaryWritten") != nil && !prefs.bool(forKey: "summaryWritten") {
            add("小组件同步失败，桌面可能仍显示旧数据")
        }
        add("显示独立桌面卡片", #selector(toggleCard), flag: showCard)
        if showCard { add("移回主屏左上角", #selector(resetPosition)) }
        let status = SMAppService.mainApp.status
        add(
            status == .requiresApproval ? "在系统设置中允许登录时启动…" : "登录时启动", #selector(login),
            flag: status == .enabled)
        m.addItem(.separator())
        add("退出并暂停提醒", #selector(quit))
        unread = false
        prefs.set(false, forKey: "unread")
        render()
        if fromStatus, let button = statusItem?.button {
            m.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        } else if let event {
            NSMenu.popUpContextMenu(m, with: event, for: card)
        } else {
            m.popUp(positioning: nil, at: NSPoint(x: card.model.bell.minX, y: card.model.bell.maxY), in: card)
        }
    }
}
