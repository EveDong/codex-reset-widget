import Foundation

struct Snapshot: Codable, Equatable {
    struct Slot: Codable, Equatable {
        let time: Date
        let deadline: Bool
    }
    struct Quota: Codable, Equatable {
        let remaining: Int
        let minutes: Int?
        let reset: Date?

        init(remaining: Int, minutes: Int?, reset: Date?) {
            self.remaining = remaining
            self.minutes = minutes
            self.reset = reset
        }

        // v1.3 stored a localized label. Only decode that field for old summaries.
        private enum LegacyKey: String, CodingKey { case name }
        init(from decoder: Decoder) throws {
            let data = try decoder.container(keyedBy: CodingKeys.self)
            remaining = try data.decode(Int.self, forKey: .remaining)
            reset = try data.decodeIfPresent(Date.self, forKey: .reset)
            if let value = try data.decodeIfPresent(Int.self, forKey: .minutes) {
                minutes = value
            } else {
                let legacy = try decoder.container(keyedBy: LegacyKey.self)
                minutes = Self.legacyDuration(try legacy.decodeIfPresent(String.self, forKey: .name))
            }
        }

        private static func legacyDuration(_ name: String?) -> Int? {
            guard let name else { return nil }
            if name == "周额度" || name.contains("每周") { return 10080 }
            if name == "每日额度" { return 1440 }
            let parts = name.split(separator: " ")
            guard parts.count == 2, let n = Int(parts[0]), n > 0, n <= Int.max / 1440 else { return nil }
            switch parts[1] {
            case "天额度": return n * 1440
            case "小时额度": return n * 60
            case "分钟额度": return n
            default: return nil
            }
        }
    }
    var generated: Date
    var last: Date?
    var times: [Slot]
    var account: [Quota]
    var updated: Date?
    var hidesQuota: Bool? = nil
    /// Expiry of the latest announcement without a usable time. Older summaries omit this.
    var untimedUntil: Date? = nil

    /// The extension only needs the one window displayed on the card.
    func forWidget(hidingQuota: Bool) -> Snapshot {
        var copy = self
        copy.hidesQuota = hidingQuota
        copy.account = hidingQuota ? [] : preferred.map { [$0] } ?? []
        return copy
    }

    var preferred: Quota? {
        account.first { $0.minutes == 10080 } ?? account.first
    }
    var staleAt: Date { (updated ?? generated).addingTimeInterval(3600) }
    var quotaStaleAt: Date { generated.addingTimeInterval(3600) }

    func pending(at now: Date) -> [Slot] {
        var minutes = Set<Double>()
        return times.filter { $0.time > now }.sorted { $0.time < $1.time }
            .filter { minutes.insert(floor($0.time.timeIntervalSince1970 / 60)).inserted }
    }

    static func decode(_ data: Data?, now: Date) -> Snapshot? {
        guard let data, data.count <= Self.maxSize else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let value = try? decoder.decode(Snapshot.self, from: data),
            value.generated <= now.addingTimeInterval(300),
            value.last.map({ $0 <= now }) ?? true,
            value.updated.map({ $0 <= now.addingTimeInterval(300) }) ?? true,
            value.hidesQuota != true || value.account.isEmpty,
            value.account.allSatisfy({ (0...100).contains($0.remaining) })
        else { return nil }
        return value
    }

    static let directory = "Library/Application Support/ResetWatch"
    static let filename = "widget.json"
    static let maxSize = 524_288

    func encode() throws -> Data {
        let coder = JSONEncoder()
        coder.dateEncodingStrategy = .secondsSince1970
        return try coder.encode(self)
    }
}
