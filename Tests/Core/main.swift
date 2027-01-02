// Offline regression suite. Uses an isolated temporary directory for summary writes.
// No CLI, network, preferences or notification APIs.
import Foundation

var checks = 0
var failures = 0
@MainActor func check(_ condition: Bool, _ label: String, line: Int = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL \(line): \(label)")
    }
}

let base = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!
func at(_ seconds: Double) -> Date { base.addingTimeInterval(seconds) }
func iso(_ seconds: Double) -> String { ISO8601DateFormatter().string(from: at(seconds)) }

func sample(
    _ updated: Double, last: Double = -3600, signal: Double? = nil,
    end: Double? = nil, target: Double? = nil, now: Double? = nil
) throws -> Forecast {
    var root: [String: Any] = ["last_reset_at": iso(last), "updated_at": iso(updated)]
    if let s = signal {
        var window = [String: String]()
        if let t = end { window["end_at"] = iso(t) }
        if let t = target { window["target_at"] = iso(t) }
        root["official_signal"] = ["at": iso(s), "kind": "signal", "window": window] as [String: Any]
    }
    return try Forecast.decode(JSONSerialization.data(withJSONObject: root), at: at(now ?? updated))
}
func restored(_ state: Tracking) throws -> Tracking {
    try JSONDecoder().decode(Tracking.self, from: JSONEncoder().encode(state))
}

let zh = WatchLanguage.current.isChinese
if let index = CommandLine.arguments.firstIndex(of: "-AppleLanguages"),
    let languages = CommandLine.arguments.dropFirst(index + 1).first
{
    if languages == "(zh-Hans)" { check(zh, "Chinese language override took effect") }
    if languages == "(en)" { check(!zh, "English language override took effect") }
}
let changedTitle = zh ? "Codex 重置预告时间有变" : "Codex reset time changed"
let confirmedTitle = zh ? "Codex 全站重置已确认" : "Codex site-wide reset confirmed"
let announcedTitle = zh ? "Codex 新的重置预告" : "New Codex reset announced"
check(
    AlertStyle.both.label == (zh ? "全站重置预告和确认" : "Announcements and confirmations"),
    "localized site-wide alert mode")
check(ReminderMode.reset.label == (zh ? "重置时" : "At reset"), "localized personal reminder mode")
let localMorning = Calendar(identifier: .gregorian).date(
    from: DateComponents(year: 2027, month: 1, day: 1, hour: 9, minute: 5))!
check(
    TimeText.format(localMorning, .dateTime) == (zh ? "1月1日 09:05" : "Jan 1 09:05"),
    "notification dates follow the language and retain local 24-hour time")
check(
    TimeText.dateTime(localMorning) == (zh ? "1月1日 周五 09:05" : "Fri, Jan 1 09:05"),
    "personal reminders use the localized weekday")
check(
    TimeText.format(localMorning, .history) == (zh ? "01/01 09:05" : "Jan 1 09:05"),
    "history timestamps use the compact local format")
check(
    TimeText.format(localMorning, .copySchedule) == (zh ? "2027年1月1日 周五 09:05" : "Fri, Jan 1, 2027 09:05"),
    "copied schedules include the year and local weekday")
for error in [UsageReader.Failure.missingCLI, .untrustedCLI, .connection, .timeout, .unavailable, .noWindows]
{
    let text = error.errorDescription ?? ""
    check(
        !text.isEmpty && (text.range(of: #"\p{Han}"#, options: .regularExpression) != nil) == zh,
        "localized CLI error \(error)")
}

let blank = try sample(0)
let first = try sample(120, signal: 60, end: 900, target: 600)
let changed = try sample(240, signal: 60, end: 1200)
let confirmed = try sample(360, last: 300, signal: 60, end: 1200)
let combined = try sample(480, last: 420, signal: 450, end: 1800)

// Validate timestamps independently of the machine timezone.
check(Forecast.timestamp("2026-12-31T16:00:00.000-08:00") == base, "ISO time crosses year with UTC offset")
check(Forecast.timestamp("2027-01-01T00:00:00.250Z") == at(0.25), "fractional seconds")
check(Forecast.timestamp("unknown") == nil, "invalid timestamp")
check((try? Forecast.decode(Data("{}".utf8), at: base)) == nil, "empty feed")
check((try? Forecast.decode(Data(), at: base)) == nil, "truncated feed")
check((try? sample(0, last: 1)) == nil, "future reset")
check((try? sample(0, last: 1, now: 2)) == nil, "reset after feed update")
check((try? sample(301, now: 0)) == nil, "clock skew over five minutes")
check(first.deadline == at(900), "end takes priority over target")
check(try sample(120, signal: 60, target: 600).deadline == at(600), "target fallback")
check(!first.hasSignal(at: at(59)) && first.hasSignal(at: at(60)), "signal starts at release time")
check(first.hasSignal(at: at(899)) && !first.hasSignal(at: at(900)), "deadline expires exactly on time")
check(!confirmed.hasSignal(at: at(360)), "old signal invalid after confirmed reset")
let undated = try sample(0, signal: 0)
check(
    undated.hasSignal(at: at(172799)) && !undated.hasSignal(at: at(172800)),
    "undated signal expires after 48 hours")

// The first read establishes a baseline even if it already contains an active signal.
var onboard = Tracking()
check(onboard.accept(first, mode: .both, now: at(120)) == nil, "first launch does not announce history")
check(onboard.forecast == first, "first launch retains baseline")
onboard = try restored(onboard)
check(onboard.accept(first, mode: .both, now: at(150)) == nil, "no replay after relaunch")
check(
    onboard.accept(changed, mode: .both, now: at(240))?.heading == changedTitle,
    "same signal with a new deadline")
check(onboard.accept(changed, mode: .both, now: at(270)) == nil, "changed deadline sent once")
let advance = try sample(280, signal: 60, end: 1200)
check(onboard.accept(advance, mode: .both, now: at(280)) == nil, "feed refresh alone produces no alert")
let notice = onboard.accept(confirmed, mode: .both, now: at(360))
check(notice?.heading == confirmedTitle, "confirmation supersedes earlier watch")
check(onboard.accept(confirmed, mode: .both, now: at(361)) == nil, "confirmed reset sent once")
check(
    onboard.accept(first, mode: .both, now: at(400)) == nil && onboard.forecast == confirmed,
    "stale feed cannot roll state back")
let regressed = try sample(400, last: 299)
check(
    onboard.accept(regressed, mode: .both, now: at(400)) == nil && onboard.forecast == confirmed,
    "last reset cannot decrease")
let both = onboard.accept(combined, mode: .both, now: at(480))
check(
    both?.heading == (zh ? "Codex 全站重置已确认，另有新预告" : "Codex reset confirmed · New forecast"),
    "new watch and confirmation in one notice")
onboard = try restored(onboard)
check(
    onboard.accept(combined, mode: .both, now: at(500)) == nil,
    "combined notice survives restart without replay")

for mode in [AlertStyle.both, .confirmed, .off] {
    var t = Tracking()
    check(t.accept(blank, mode: mode, now: base) == nil, "baseline \(mode)")
    let n = t.accept(first, mode: mode, now: at(120))
    check((n != nil) == (mode == .both), "watch delivery \(mode)")
    check(n == nil || n?.heading == announcedTitle, "a watch alone never confirms a reset")
    let c = t.accept(confirmed, mode: mode, now: at(360))
    check((c != nil) == (mode != .off), "confirmation delivery \(mode)")
    check(
        t.accept(confirmed, mode: .both, now: at(361)) == nil, "turning alerts on does not replay old notices"
    )
}

// Simulate offline errors. Retry timing uses synthetic seconds, never an actual sleep.
var offline = Tracking()
_ = offline.accept(blank, mode: .both, now: base)
offline.lastAttempt = base
check(offline.earliest(base) == at(61), "minimum query spacing")
offline.failure(URLError(.notConnectedToInternet), at: base)
check(offline.earliest(base) == at(65) && offline.forecast == blank, "preserve cached feed on failure")
offline = try restored(offline)
offline.failure(URLError(.timedOut), at: at(65))
check(offline.earliest(at(65)) == at(195), "retry backoff survives restart")
offline.failure(FeedError.retry(at(900)), at: at(195))
check(offline.earliest(at(195)) == at(900), "honor server retry-after")
let recovered = try sample(900, last: 600)
check(
    offline.accept(recovered, mode: .both, now: at(900))?.heading == confirmedTitle,
    "catch up on confirmation after outage")
check(offline.accept(recovered, mode: .both, now: at(901)) == nil, "recovery confirmation sent once")
check(FeedReader.retryTime("600", now: base) == at(600), "seconds retry-after")
check(FeedReader.retryTime("Fri, 01 Jan 2027 00:09:00 GMT", now: base) == at(540), "HTTP-date retry-after")
check(FeedReader.retryTime("bad", now: base) == at(300), "malformed retry-after fallback")
for _ in 1...8 { offline.failure(FeedError.invalid, at: at(901)) }
check(offline.earliest(at(901)) == at(1801), "backoff capped at fifteen minutes")

// Waking clears only the local delay, including a failure reported after wake.
do {
    var wake = Tracking()
    wake.lastAttempt = base
    wake.resetBackoff()
    check(wake.failureCount == 0 && wake.earliest(base) == at(61), "healthy wake preserves spacing")
    wake.failure(URLError(.timedOut), at: at(600))
    check(wake.earliest(at(600)) == at(665), "normal timeout starts a local delay")
    wake.resetBackoff()
    check(wake.earliest(at(600)) <= at(600), "timeout spanning sleep can retry on wake")
    check(wake.failureCount == 1, "wake does not report a failed request as successful")
    wake.lastAttempt = at(600)
    for _ in 1...5 { wake.failure(URLError(.notConnectedToInternet), at: at(601)) }
    wake = try restored(wake)
    check(wake.earliest(at(610)) == at(1501), "long local backoff survives relaunch")
    wake.resetBackoff()
    wake = try restored(wake)
    check(wake.earliest(at(610)) == at(661), "wake never bypasses the 61-second floor")
    check(wake.failureCount == 1, "wake reduces repeated failures to one")
    wake.lastAttempt = at(661)
    wake.failure(FeedError.retry(at(740)), at: at(662))
    check(wake.earliest(at(662)) == at(792), "normal retry waits for the longer local delay")
    wake = try restored(wake)
    wake.resetBackoff()
    check(wake.earliest(at(670)) == at(740), "wake retains a shorter server deadline")
    wake.lastAttempt = at(740)
    wake.failure(FeedError.retry(at(2000)), at: at(741))
    wake.resetBackoff()
    check(wake.earliest(at(750)) == at(2000), "wake retains a longer server deadline")
    wake.lastAttempt = at(2000)
    wake.succeeded()
    check(wake.failureCount == 0 && wake.earliest(at(2000)) == at(2061), "success clears errors only")

    // No localRetryAfter key was encoded by legacy versions.
    var legacy = Tracking()
    legacy.lastAttempt = base
    legacy.retryAfter = at(900)
    legacy.failureCount = 5
    legacy = try restored(legacy)
    legacy.resetBackoff()
    check(legacy.earliest(at(120)) == at(900), "honor ambiguous persisted deadlines from older builds")
}

check(QuotaRetry.delay(failures: 1, started: at(4), wake: base) == 15, "one early quota retry on wake")
check(QuotaRetry.delay(failures: 2, started: at(19), wake: base) == 120, "no fast retry loop")
check(QuotaRetry.delay(failures: 1, started: at(120), wake: base) == 60, "ordinary quota retry")
check(QuotaRetry.delay(failures: 5, started: at(900), wake: base) == 900, "quota retry cap")

// Personal quota input. Never call UsageReader.read() or launch the CLI.
let sampleUsage: [String: Any] = [
    "rateLimits": ["primary": ["usedPercent": 100]],
    "rateLimitsByLimitId": [
        "codex": [
            "primary": [
                "windowDurationMins": 10080, "usedPercent": 2, "resetsAt": Int(base.timeIntervalSince1970),
            ],
            "secondary": [
                "windowDurationMins": 300, "usedPercent": 99.5,
                "resetsAt": Int(at(-120).timeIntervalSince1970),
            ],
        ]
    ],
]
let windows = try UsageReader.windows(from: sampleUsage)
check(windows.count == 2 && windows.first?.remaining == 98, "codex bucket preferred over legacy")
check(windows[0].name == (zh ? "周额度" : "Weekly quota"), "localized weekly window")
check(windows[1].name == (zh ? "5 小时额度" : "5-hour quota"), "localized five-hour window")
check(windows.last?.resetsAt == at(-120) && windows.last?.remaining == 1, "Unix seconds and fractional usage")
let unknown = try UsageReader.windows(from: ["rateLimits": ["primary": ["usedPercent": 0]]])
check(
    unknown.first?.remaining == 100 && unknown.first?.resetsAt == nil,
    "legacy zero is known, timestamp may be missing")
check((try? UsageReader.windows(from: [:])) == nil, "absent usage never becomes zero")
check(
    (try? UsageReader.windows(from: ["rateLimits": ["primary": ["usedPercent": NSNull()]]])) == nil,
    "null usage never becomes zero")
check(
    UsageWindow(usedPercent: 110, windowDurationMins: nil, resetsAt: nil).remaining == 0, "clamp high usage")
check(
    UsageWindow(usedPercent: -1, windowDurationMins: nil, resetsAt: nil).remaining == 100,
    "clamp negative usage")
let reading = Reading(windows: unknown + windows, fetchedAt: at(-400))
check(reading.ordered().map(\.resetsAt) == [at(-120), base, nil], "order by earliest reset, unknown last")
check(Reminder.events(nil, .both).isEmpty, "no reading")
check(Reminder.events(Reading(windows: [], fetchedAt: base), .both).isEmpty, "no windows")
check(Reminder.events(reading, .off).isEmpty, "personal alerts off")
check(Reminder.events(reading, .reset).count == 2, "ignore missing reset")
check(Reminder.events(reading, .before).map(\.due) == [at(-1920), at(-1800)], "lead time crosses year")
let events = Reminder.events(reading, .both)
check(events.map(\.due) == [at(-1920), at(-1800), at(-120), base], "both reminders sorted by due date")
check(Reminder.ready(events, now: at(-1921), past: []).isEmpty, "no early notification")
let early = Reminder.ready(events, now: at(-1920), past: [])
check(early.count == 1 && early.first?.lead == 1800, "advance notice becomes due")
let due = Reminder.ready(events, now: at(-120), past: Set(early.map(\.id)))
check(due.map(\.lead) == [1800, 0], "no replay of old advance notice")
let woke = Reminder.ready(events, now: at(600), past: [])
check(woke.map(\.lead) == [0, 0], "wake after both resets suppresses expired advances")
check(Reminder.ready(events, now: at(600), past: Set(woke.map(\.id))).isEmpty, "wake deduplication")
check(
    Reminder.ready(events, now: at(17880), past: []).map(\.reset) == [base],
    "short window reminder expires after five hours")
check(
    Reminder.ready(events, now: at(86400), past: []).isEmpty, "sleep over one day suppresses stale reminders")
let sameTime = Reading(
    windows: [windows[0], UsageWindow(usedPercent: 5, windowDurationMins: 300, resetsAt: base)],
    fetchedAt: base)
let groups = Reminder.events(sameTime, .both)
check(
    groups.count == 2 && groups.allSatisfy { $0.windows.count == 2 },
    "shared reset grouped into one reminder per lead")
check(Set(groups.map(\.id)).count == 2, "advance and actual reset have distinct identifiers")
let sixHours = at(6 * 3600)
let delayedGroup = Reminder.ready(groups, now: sixHours, past: [])
check(
    delayedGroup.count == 1 && delayedGroup.first?.windows == [windows[0]],
    "weekly catch-up outlives a simultaneous five-hour window")
check(
    Reminder.ready(groups, now: sixHours, past: [groups[1].id]).isEmpty,
    "filtered catch-up keeps original deduplication ID")
check(Reminder.ready(groups, now: at(86400), past: []).isEmpty, "mixed catch-up expires at 24 hours")
let advanceNotice = groups[0].notice
let resetNotice = groups[1].notice
check(
    advanceNotice.heading == (zh ? "Codex 周额度、5 小时额度即将重置" : "Upcoming Codex quota reset"),
    "localized advance reminder")
check(
    resetNotice.heading == (zh ? "Codex 周额度、5 小时额度已到重置时间" : "Codex quota reset due"),
    "localized personal reminder distinguishes due time from confirmation")
check(
    windows.allSatisfy { (resetNotice.heading + resetNotice.message).contains($0.name) },
    "grouped notification identifies every affected quota")
check(advanceNotice.forDelivery(at: at(-1)) == advanceNotice, "held advance valid before reset")
check(advanceNotice.forDelivery(at: base) == nil, "held advance expires at reset")
check(resetNotice.forDelivery(at: at(17999)) == resetNotice, "held group retains both active windows")
let trimmed = resetNotice.forDelivery(at: at(18000))
check(
    trimmed.map { !($0.heading + $0.message).contains(windows[1].name) } == true,
    "localized catch-up notification excludes expired windows")
check(
    trimmed?.reminder?.windows == [windows[0]] && trimmed?.reminder?.id == groups[1].id,
    "held group expires short window only")
check(resetNotice.forDelivery(at: at(86400)) == nil, "held personal notification expires after one day")
check(resetNotice.message.contains(TimeText.zone(base)), "personal notice uses the offset at reset")
check(notice?.forDelivery(at: at(86400)) == notice, "public notice kept through sleep")
check(
    TimeText.compact(-1) == (zh ? "0秒" : "0s") && TimeText.compact(0.5) == (zh ? "1秒" : "1s"),
    "countdown clamps negative and rounds up")
check(TimeText.compact(86400) == (zh ? "1天00时00分" : "1d 00h 00m"), "day boundary")
for (seconds, english, chinese) in [
    (-1.0, "0s", "0秒"), (0.5, "1s", "1秒"), (59, "59s", "59秒"),
    (60, "1m", "1分"), (60.1, "2m", "2分"), (3600, "1h", "1时"),
    (12300, "3h 25m", "3时25分"), (86340, "23h 59m", "23时59分"),
    (86400, "1d", "1天"), (87119, "1d 12m", "1天12分"),
    (183900, "2d 3h", "2天3时"),
] {
    check(
        TimeText.forecastCountdown(seconds) == (zh ? chinese : english),
        "forecast countdown at \(seconds) seconds")
}

// Multi-reset plans, single-post announcements, and the public event archive.
let pub = at(-60)
let message = Announcement.read(
    ["tweet_id": "12345678900", "summary": "We will reset on Jan 1 at 4pm PST and Jan 2 at 3pm PST"], at: pub)
check(message.slots.count == 2, "single message with two distinct times")
check(message.slots.map(\.time) == [at(86400), at(169200)], "cross-year UTC conversion")
let firstPost = Announcement(
    posted: base, id: "23456789123",
    slots: [
        Slot(time: at(3600), deadline: true), Slot(time: at(90000), deadline: true),
        Slot(time: at(176400), deadline: true),
    ])
let nextPost = Announcement(
    posted: at(1), id: "34567891234",
    slots: [Slot(time: at(90000), deadline: true), Slot(time: at(262800), deadline: true)])
var planner = ScheduleBook()
check(planner.update(blank, now: base, mode: .both).isEmpty, "onboard plan is silent")
var multiFeed = try sample(3, signal: 0, end: 3600)
multiFeed.announcements = [firstPost, nextPost]
let added = planner.update(multiFeed, now: at(3), mode: .both)
check(
    added.count == 1 && added.first?.heading == (zh ? "Codex 新增 4 场重置预告" : "4 new Codex resets announced"),
    "one grouped notice for all new slots")
check(
    planner.pending(at(3)).map(\.time) == [at(3600), at(90000), at(176400), at(262800)],
    "chronological union and dedup")
planner = try JSONDecoder().decode(ScheduleBook.self, from: JSONEncoder().encode(planner))
check(
    planner.update(multiFeed, now: at(5), mode: .both).isEmpty,
    "restart and same preannouncement do not duplicate")
var firstConfirm = try sample(3430, last: 3400)
firstConfirm.announcements = []
check(
    planner.update(firstConfirm, now: at(3430), mode: .both).isEmpty,
    "confirmation does not issue another preview")
check(
    planner.pending(at(3430)).map(\.time) == [at(90000), at(176400), at(262800)],
    "earlier confirmation preserves subsequent resets")
var secondConfirm = try sample(90030, last: 90000)
secondConfirm.announcements = [firstPost]
_ = planner.update(secondConfirm, now: at(90030), mode: .both)
check(
    planner.pending(at(90030)).map(\.time) == [at(176400), at(262800)], "second confirmation leaves two dates"
)
var newTime = try sample(90060, last: 90000)
var edit = nextPost
edit.slots[1].time = at(264600)
newTime.announcements = [edit]
check(
    planner.update(newTime, now: at(90060), mode: .both).first?.heading == changedTitle,
    "rescheduling one event generates update")
check(planner.pending(at(90060)).map(\.time) == [at(176400), at(264600)], "old date removed")
check(planner.pending(at(300000)).isEmpty, "expired predictions drop out")
let publicRows: [[String: Any]] = [
    ["group": "reset", "id": "10000000000", "announced_at": iso(-200), "announcement_state": "announced"],
    [
        "group": "reset", "id": "10000000001", "announced_at": iso(-20), "announcement_state": "hinted",
        "official_window": ["end_at": iso(1000)],
    ],
    [
        "group": "reset", "id": "10000000002", "announced_at": iso(-18), "announcement_state": "hinted",
        "official_window": ["end_at": iso(2000)],
    ],
    ["group": "reset", "id": "10000000003", "announced_at": iso(-10), "announcement_state": "none"],
    ["group": "credits", "id": "10000000004", "announced_at": iso(-4), "announcement_state": "announced"],
]
let data = try JSONSerialization.data(withJSONObject: ["events": publicRows, "updated_at": iso(0)])
let fromAPI = try Forecast.timeline(data, at: base)
check(fromAPI.last == at(-200), "timeline counts only global confirmation")
var fromTimeline = ScheduleBook()
_ = fromTimeline.update(fromAPI, now: base, mode: .both)
check(
    fromTimeline.pending(base).map(\.time) == [at(1000), at(2000)], "two future posts discovered in one check"
)
let slotless = Announcement.read(["summary": "Daily for a few days"], at: base)
check(slotless.slots.isEmpty, "no dates generated from vague statements")

var untimedPlan = ScheduleBook()
_ = untimedPlan.update(blank, now: base, mode: .both)
let untimedNotice = untimedPlan.update(undated, now: base, mode: .both).first
check(
    untimedNotice?.heading == announcedTitle
        && untimedNotice?.message
            == (zh ? "具体时间待定，请查看公告原文。" : "Time to be announced. Check the original post."),
    "untimed alert does not promise an exact time")
check(untimedPlan.untimedUntil(at(1)) == at(172800), "untimed signal has a finite lifetime")
let laterHint = try sample(120, signal: 60)
_ = untimedPlan.update(laterHint, now: at(120), mode: .both)
check(untimedPlan.untimedUntil(at(172800)) == at(172860), "latest untimed signal determines expiry")
check(!untimedPlan.hasUntimed(at(172860)), "untimed signal expires at the boundary")
_ = untimedPlan.update(confirmed, now: at(360), mode: .both)
check(untimedPlan.untimedUntil(at(360)) == nil, "confirmation supersedes untimed previews")

do {
    // Dec 31 UTC: a reply clarified an ambiguous post. A newer "signal" was unrelated.
    let prior = -166269.0, posted = -66196.0, poll = -66120.0
    let replyID = "2138509638547222619", thread = "2138488687654748540"
    func tweet(_ id: String, _ time: Double, _ kind: String, _ text: String) -> [String: Any] {
        ["id": id, "at": iso(time), "kind": kind, "text": text, "conversation_id": thread,
            "url": "https://x.com/thsottiaux/status/" + id]
    }
    func parsePosts(
        _ tweets: [[String: Any]], after: Double = -166269, now: Double = -66120,
        handle: String = "thsottiaux", stale: Bool = false, age: Double = 0
    ) throws -> Announcement? {
        let data = try JSONSerialization.data(withJSONObject: [
            "profile": ["handle": handle], "tweets": tweets, "stale": stale, "fetched_at": iso(now - age),
        ] as [String: Any])
        return try PostFeed.latest(data, after: at(after), now: at(now))
    }
    var candidate = tweet(thread, -71192, "candidate", "I had already scheduled another one. See you tomorrow.")
    candidate["reset_verification_status"] = "expired"
    var reply = tweet(replyID, posted, "other", "Tomorrow = Reset")
    reply["tease_classification"] = ["status": "ok", "teasing": true, "day": "tomorrow"] as [String: Any]
    let unrelated = tweet("1234567890123", -66135, "signal", "See you tomorrow!")
    check(try parsePosts([candidate, unrelated]) == nil, "no reset inferred from ambiguous posts or tags")
    let hint = Announcement(posted: at(posted), id: replyID, slots: [])
    for rows in [[unrelated, reply, candidate], [candidate, reply, unrelated]] {
        check(try parsePosts(rows) == hint, "explicit reply survives newer unrelated signal in either order")
    }
    for text in ["Tomorrow = Reset?", "No reset tomorrow", "Reset tomorrow maybe", "Credits reset tomorrow"] {
        check(try parsePosts([tweet(replyID, posted, "signal", text)]) == nil, "ignore ambiguous text: \(text)")
    }
    var other = reply
    other["url"] = "https://x.com/other/status/" + replyID
    check(try parsePosts([other]) == nil, "foreign post URL rejected")
    check((try? parsePosts([reply], handle: "other")) == nil, "foreign profile rejected")
    check((try? parsePosts([reply], stale: true)) == nil, "stale feed rejected")
    check((try? parsePosts([reply], age: 901)) == nil, "outdated feed rejected")
    check(try parsePosts([reply], now: posted - 1) == nil, "future post ignored")
    check(try parsePosts([reply], after: posted) == nil, "post must follow last confirmation")
    check(try parsePosts([reply], now: posted + 172800) == nil, "expired post ignored by parser")

    let primary = try sample(poll, last: prior)
    var book = ScheduleBook()
    _ = book.update(primary, now: at(poll), mode: .both)
    for mode in AlertStyle.allCases {
        var copy = book
        let alert = copy.acceptPost(hint, now: at(poll), mode: mode)
        check((alert != nil) == (mode == .both), "post notification respects mode \(mode)")
        check(copy.activePost(at(poll)) == hint, "alert setting does not hide the post")
    }
    _ = book.acceptPost(hint, now: at(poll), mode: .both)
    book = try JSONDecoder().decode(ScheduleBook.self, from: JSONEncoder().encode(book))
    check(book.acceptPost(hint, now: base, mode: .both) == nil, "post not replayed after restart")
    check(book.last == at(prior) && book.pending(base).isEmpty, "post neither confirms nor sets a clock")
    check(book.untimedUntil(base) == at(posted + 172800), "expiry anchored to post time")
    check(!book.hasUntimed(at(posted + 172800)), "post expires exactly at 48 hours")
    _ = book.update(try sample(0, last: prior), now: base, mode: .both)
    check(book.activePost(base) == hint, "empty forecast preserves the hint")
    var upgraded = book
    let untimed = try sample(1, last: prior, signal: posted)
    check(upgraded.update(untimed, now: at(1), mode: .both).isEmpty, "official untimed upgrade stays silent")
    check(upgraded.postHint == nil && upgraded.hasUntimed(at(1)), "official untimed signal takes precedence")
    let timed = try sample(2, last: prior, signal: posted, end: 5000)
    check(upgraded.update(timed, now: at(2), mode: .both).count == 1, "new official time alerts once")
    check(upgraded.pending(at(2)).map(\.time) == [at(5000)], "official time replaces the hint")
    check(upgraded.acceptPost(hint, now: at(3), mode: .both) == nil, "post cannot override official time")
    upgraded = try JSONDecoder().decode(ScheduleBook.self, from: JSONEncoder().encode(upgraded))
    let repeated = upgraded.acceptPost(hint, now: at(5001), mode: .both)
    check(repeated == nil && upgraded.activePost(at(5001)) == nil, "no replay after official slot expiry")
    let expired = try sample(5, last: prior, signal: posted - 600, end: posted - 30)
    _ = book.update(expired, now: at(5), mode: .both)
    check(book.activePost(at(5)) == hint, "expired earlier forecast cannot clear a newer reply")
    _ = book.update(try sample(4200, last: 4141), now: at(4200), mode: .both)
    check(book.postHint == nil && !book.hasUntimed(at(4200)), "Jan 1 confirmation clears the post")
    check(book.acceptPost(hint, now: at(4201), mode: .both) == nil, "old reply cannot return after reset")

    var tracking = Tracking()
    var rotation = ScheduleBook()
    let current = try sample(0, last: prior)
    _ = rotation.update(current, now: base, mode: .both)
    _ = tracking.accept(current, mode: .both, now: base)
    check(rotation.endpoint(at: base, tracking: tracking) == .timeline, "timeline has priority")
    rotation.checkedTimeline = base
    check(rotation.endpoint(at: base, tracking: tracking) == .feed, "fresh primary allows a post check")
    check(rotation.endpoint(at: base, tracking: Tracking()) == .forecast, "missing primary blocks post check")
    tracking.failureCount = 1
    check(rotation.endpoint(at: base, tracking: tracking) == .forecast, "retry primary before posts")
    tracking.failureCount = 0
    rotation.checkedTimeline = at(200)
    check(rotation.endpoint(at: at(300), tracking: tracking) == .forecast, "stale primary blocks post check")
    rotation.checkedPosts = at(200)
    check(rotation.endpoint(at: at(210), tracking: tracking) == .forecast, "no consecutive post polls")
}

// Local wall clocks can have different offsets within one announcement.
let beforeDST = ISO8601DateFormatter().date(from: "2027-03-14T09:30:00Z")!
let afterDST = beforeDST.addingTimeInterval(3600)
let firstSlot = Slot(time: beforeDST, deadline: false)
let secondSlot = Slot(time: afterDST, deadline: true)
check(
    firstSlot.label == (zh ? "预告时间" : "Scheduled for")
        && secondSlot.label == (zh ? "预计最晚重置" : "Expected by"),
    "localized schedule labels distinguish an exact time from a deadline")
let estimatedTime = TimeText.format(afterDST, .compact)
check(
    secondSlot.text(compact: true) == (zh ? "\(estimatedTime) 前" : "By \(estimatedTime)")
        && firstSlot.text(compact: true) == TimeText.format(beforeDST, .compact),
    "localized deadline and exact times remain distinct")
var spring = ScheduleBook()
_ = spring.update(blank, now: base, mode: .both)
var springFeed = first
springFeed.announcements = [Announcement(posted: at(60), id: nil, slots: [firstSlot, secondSlot])]
let springText = spring.update(springFeed, now: at(120), mode: .both).first?.message ?? ""
check(
    springText.contains(firstSlot.text(compact: true) + " " + TimeText.zone(beforeDST)),
    "first preview uses its own UTC offset")
check(
    springText.contains(secondSlot.text(compact: true) + " " + TimeText.zone(afterDST)),
    "second preview uses its own UTC offset")
var seasonal = Tracking()
_ = seasonal.accept(blank, mode: .both, now: base)
let shift = beforeDST.timeIntervalSince(base)
let crossing = try sample(shift + 120, last: shift, signal: shift + 60, end: shift + 3600)
let crossingText = seasonal.accept(crossing, mode: .both, now: at(shift + 120))?.message ?? ""
for date in [beforeDST, afterDST] {
    check(
        crossingText.contains(TimeText.format(date, .dateTime) + " " + TimeText.zone(date)),
        "confirmation and deadline can use different UTC offsets")
}

// Keep private account data out of the file when the user hides their quota.
do {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
        at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: home) }
    let folder = home.appendingPathComponent(Snapshot.directory)
    let url = folder.appendingPathComponent(Snapshot.filename)
    let input = Snapshot(
        generated: base, last: at(-300), times: [.init(time: at(300), deadline: false)],
        account: [
            .init(remaining: 20, minutes: 300, reset: at(100)),
            .init(remaining: 70, minutes: 10080, reset: at(3600)),
        ], updated: base)
    let shown = input.forWidget(hidingQuota: false)
    check(
        shown.account.count == 1 && shown.account.first?.minutes == 10080, "share only the displayed window")
    try SummaryFile.write(shown, home: home)
    let attributes = try fm.attributesOfItem(atPath: url.path)
    let directory = try fm.attributesOfItem(atPath: folder.path)
    check(attributes[.posixPermissions] as? Int == 0o600, "owner-only summary")
    check(directory[.posixPermissions] as? Int == 0o700, "private directory")
    let hidden = input.forWidget(hidingQuota: true)
    try SummaryFile.write(hidden, home: home)
    let data = try Data(contentsOf: url)
    let decoded = Snapshot.decode(data, now: base)
    check(decoded == hidden && decoded?.account == [], "hidden quota removed on disk")
    check(decoded?.times == input.times, "privacy toggle retains forecasts")
    check(
        !String(decoding: data, as: UTF8.self).contains("remaining"), "no private quota keys in hidden mode")
    var invalid = hidden
    invalid.account = input.account
    check(Snapshot.decode(try invalid.encode(), now: base) == nil, "reject contradictory privacy flag")
    check(Snapshot.decode(Data(count: Snapshot.maxSize + 1), now: base) == nil, "reject oversized summary")
}

print("\(checks - failures)/\(checks) offline regression checks passed")
if failures > 0 { exit(1) }
