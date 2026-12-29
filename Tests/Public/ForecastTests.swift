import Foundation

@main struct ForecastTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let now = ISO8601DateFormatter().date(from: "2026-12-29T03:43:00Z")!
        let forecast = Forecast.parse(data, now: now)!
        let expectedReset = ISO8601DateFormatter().date(from: "2026-12-28T23:32:02Z")!
        let expectedEnd = ISO8601DateFormatter().date(from: "2026-12-30T08:00:00Z")!.addingTimeInterval(
            -0.001)
        precondition(forecast.lastReset == expectedReset)
        precondition(abs(forecast.activeDeadline(at: now)!.timeIntervalSince(expectedEnd)) < 0.00001)
        precondition(forecast.activeDeadline(at: now.addingTimeInterval(3600)) == nil)
        precondition(forecast.activeDeadline(at: expectedEnd) == nil)
        let saved = try JSONEncoder().encode(forecast)
        let loaded = try JSONDecoder().decode(Forecast.self, from: saved)
        precondition(loaded == forecast)
        precondition(Forecast.parse(Data("{}".utf8), now: now) == nil)
        var dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        func parseCase() -> Forecast? {
            Forecast.parse(try! JSONSerialization.data(withJSONObject: dict), now: now)
        }
        dict["last_reset_at"] = "2026-12-29T02:00:00Z"
        precondition(parseCase()!.deadline == nil)
        dict["last_reset_at"] = "2026-12-30T02:00:00Z"
        precondition(parseCase() == nil)
        dict["last_reset_at"] = "2026-12-28T23:32:02Z"
        dict["mode"] = "normal"
        precondition(parseCase()!.deadline == nil)
        dict["official_signal"] = NSNull()
        precondition(parseCase()!.lastReset == expectedReset)
        print(
            "PASS: reset, announced window, stale/expired window, cache, future/invalid response, superseded and absent signal"
        )
    }
}
