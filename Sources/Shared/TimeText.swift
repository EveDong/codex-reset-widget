import Foundation

enum TimeText {
    enum Style {
        case time, day, weekday, shortWeekday, dayWithWeekday
        case dateTime, precise, compact, withWeekday, compactWeekday
        case history, schedule, copySchedule

        func pattern(in language: WatchLanguage) -> String {
            switch self {
            case .time: return "HH:mm"
            case .day: return language.text("MMM d", "M月d日")
            case .weekday: return "EEEE"
            case .shortWeekday: return "EEE"
            case .dayWithWeekday: return language.text("EEE, MMM d", "M月d日 EEE")
            case .dateTime: return language.text("MMM d HH:mm", "M月d日 HH:mm")
            case .precise: return language.text("MMM d HH:mm:ss", "M月d日 HH:mm:ss")
            case .compact: return language.text("MMM d HH:mm", "M/d HH:mm")
            case .withWeekday: return language.text("EEE, MMM d HH:mm", "M月d日 EEE HH:mm")
            case .compactWeekday: return language.text("EEE, MMM d HH:mm", "M/d EEE HH:mm")
            case .history: return language.text("MMM d HH:mm", "MM/dd HH:mm")
            case .schedule: return language.text("EEE, MMM d, yyyy  HH:mm:ss", "yyyy/M/d  EEE  HH:mm:ss")
            case .copySchedule: return language.text("EEE, MMM d, yyyy HH:mm", "yyyy年M月d日 EEE HH:mm")
            }
        }
    }

    static func format(_ date: Date, _ style: Style, language: WatchLanguage = .current) -> String {
        let f = DateFormatter()
        f.locale = language.locale
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = style.pattern(in: language)
        return f.string(from: date)
    }

    static func zone(_ when: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let offset = timeZone.secondsFromGMT(for: when) / 60
        if offset == 0 { return "UTC" }
        let tail = abs(offset) % 60
        return "UTC" + (offset < 0 ? "−" : "+") + String(abs(offset) / 60)
            + (tail == 0 ? "" : String(format: ":%02d", tail))
    }
}
