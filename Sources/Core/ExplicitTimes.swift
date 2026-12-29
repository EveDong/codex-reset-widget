import Foundation

/// Conservative list grammar for a single public reset announcement.
/// A missing clock or zone is inherited only from an explicit suffix shared by the list.
enum ExplicitTimes {
    private struct Item {
        let day: String
        var clock: String
        var zone: String
    }

    private static let months = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]
    private static let month =
        #"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?"#
    private static let itemPattern: NSRegularExpression = {
        let day =
            #"(?:today|(?:the )?day after tomorrow|tomorrow|\d{4}-\d{2}-\d{2}|"# + month
            + #" \d{1,2}(?:st|nd|rd|th)?(?:,? \d{4})?)"#
        let clock = #"(?:noon|\d{1,2}(?::\d{2})? ?[ap]\.?m\.?|\d{1,2}:\d{2}(?::\d{2}(?:\.\d{1,9})?)?)"#
        let zone =
            #"(?:(?:utc|gmt)?[+-]\d{1,2}(?::?\d{2})?|utc|gmt|z|p[sd]?t|e[sd]?t|mt|mdt|ct|cdt|jst|cet|cest|pacific time|eastern time)"#
        let timed = #"(\#(clock))(?: ?\(?(\#(zone))\)?)?"#
        let preposition = #"(?:(?:at|by|before|no later than) )?"#
        let pattern =
            #"(?<!\w)(?:(\#(day))(?:(?:t|,? \#(preposition))\#(timed))?|\#(preposition)\#(timed))(?!\w)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    static func parse(_ text: String, published: Date) -> [Date] {
        guard text.utf8.count <= 8192 else { return [] }
        let normalized = text.lowercased().replacingOccurrences(
            of: #"\s+"#, with: " ", options: .regularExpression)
        // "Dec 30 and 31 at ..." has one explicitly shared month.
        let s = normalized.replacingOccurrences(
            of:
                #"\b(\#(month)) (\d{1,2}(?:st|nd|rd|th)?) (?:and|&) (\d{1,2}(?:st|nd|rd|th)?)(?= (?:at|by|before|no later than) )"#,
            with: "$1 $2 and $1 $3", options: .regularExpression)
        // A time range, negative statement or alternative is not a list of events.
        guard
            s.range(
                of:
                    #"\b(?:between|from|through|until|window|range|start|end|either|or|not|never|maybe|possibly|roughly|around|approximately|instead|might|won['’]t|cancelled|canceled|tentative|tentatively|probably|no longer)\b"#,
                options: .regularExpression) == nil
        else { return [] }
        let matches = itemPattern.matches(in: s, range: NSRange(s.startIndex..., in: s))
        guard matches.count >= 2 else { return [] }
        let str = s as NSString
        var items = [Item]()
        var lastEnd = 0
        for match in matches {
            func part(_ group: Int) -> String {
                let range = match.range(at: group)
                return range.location == NSNotFound ? "" : str.substring(with: range)
            }
            let gap = str.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            if !items.isEmpty {
                guard
                    gap.range(
                        of:
                            #"^ *(?:[,;] *(?:(?:and|then) )?|(?:and|&|then) )(?:then )?(?:again )?(?:on )? *$"#,
                        options: .regularExpression) != nil
                else { return [] }
            }
            lastEnd = NSMaxRange(match.range)
            if part(1).isEmpty {
                // "Tomorrow at 9am and 4pm PT" shares the explicitly named day.
                guard let prior = items.last, !prior.clock.isEmpty else { return [] }
                items.append(Item(day: prior.day, clock: part(4), zone: part(5)))
            } else {
                items.append(Item(day: part(1), clock: part(2), zone: part(3)))
            }
        }
        guard let last = items.last, !last.clock.isEmpty, !last.zone.isEmpty else { return [] }
        let sharedClock = items.dropLast().allSatisfy { $0.clock.isEmpty }
        let sharedZone = items.dropLast().allSatisfy { $0.zone.isEmpty }
        var dates = Set<Date>()
        for var item in items {
            if sharedClock { item.clock = last.clock }
            if sharedZone { item.zone = last.zone }
            guard let date = resolve(item, published: published), date > published else { return [] }
            dates.insert(date)
        }
        return dates.count >= 2 ? dates.sorted() : []
    }

    private static func timeZone(_ name: String) -> TimeZone? {
        let regions = [
            "pt": "America/Los_Angeles", "pacific time": "America/Los_Angeles",
            "et": "America/New_York", "eastern time": "America/New_York",
            "mt": "America/Denver", "ct": "America/Chicago",
        ]
        if let city = regions[name] { return TimeZone(identifier: city) }
        let fixed = [
            "utc": 0, "gmt": 0, "z": 0, "pst": -8, "pdt": -7, "est": -5,
            "edt": -4, "mdt": -6, "cdt": -5, "jst": 9, "cet": 1, "cest": 2,
        ]
        if let hours = fixed[name] { return TimeZone(secondsFromGMT: hours * 3600) }
        guard let sign = name.firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        let n = name[name.index(after: sign)...].filter(\.isNumber)
        guard let h = Int(n.count > 2 ? String(n.dropLast(2)) : n),
            let m = Int(n.count > 2 ? String(n.suffix(2)) : "0"),
            m < 60, h * 60 + m <= 14 * 60
        else { return nil }
        return TimeZone(secondsFromGMT: (name[sign] == "-" ? -60 : 60) * (h * 60 + m))
    }

    private static func resolve(_ item: Item, published: Date) -> Date? {
        guard let zone = timeZone(item.zone), !item.clock.isEmpty else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let units: Set<Calendar.Component> = [.year, .month, .day]
        let anchor = calendar.dateComponents(units, from: published)
        var day: DateComponents
        if item.day.hasSuffix("tomorrow") || item.day == "today" {
            let delta = item.day == "today" ? 0 : (item.day == "tomorrow" ? 1 : 2)
            guard let relative = calendar.date(byAdding: .day, value: delta, to: published) else {
                return nil
            }
            day = calendar.dateComponents(units, from: relative)
        } else if item.day.contains("-") {
            let parts = item.day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            day = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        } else {
            guard let monthIndex = months.firstIndex(of: String(item.day.prefix(3))),
                let anchorYear = anchor.year, let anchorMonth = anchor.month
            else { return nil }
            let numbers = item.day.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard let d = numbers.first else { return nil }
            let month = monthIndex + 1
            // An omitted year denotes an upcoming month, including Dec -> Jan.
            let year = numbers.count > 1 ? numbers[1] : anchorYear + (month < anchorMonth ? 1 : 0)
            day = DateComponents(year: year, month: month, day: d)
        }
        let time = item.clock == "noon" ? "12:00" : item.clock
        let fields = time.split(whereSeparator: { !$0.isNumber })
        guard let rawHour = fields.first.flatMap({ Int($0) }) else { return nil }
        let am = time.contains("a")
        let pm = time.contains("p")
        if (am || pm) && !(1...12).contains(rawHour) { return nil }
        day.hour = am || pm ? rawHour % 12 + (pm ? 12 : 0) : rawHour
        day.minute = fields.count > 1 ? Int(fields[1]) : 0
        day.second = fields.count > 2 ? Int(fields[2]) : 0
        // Reject invalid dates and nonexistent or repeated local wall times during DST changes.
        guard day.isValidDate(in: calendar), let date = calendar.date(from: day),
            let later = calendar.nextDate(
                after: date.addingTimeInterval(-1), matching: day,
                matchingPolicy: .strict, repeatedTimePolicy: .last),
            later == date
        else { return nil }
        let fraction = fields.count > 3 ? (Double("0." + fields[3]) ?? 0) : 0
        return date.addingTimeInterval(fraction)
    }
}
