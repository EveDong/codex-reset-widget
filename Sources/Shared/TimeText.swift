import Foundation

enum TimeText {

    static func format(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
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
