import Foundation

let formatter = ISO8601DateFormatter()
var failures = 0
var checks = 0
@MainActor func verify(
    _ text: String, _ expected: [String] = [], published: String = "2026-12-29T12:00:00Z", line: Int = #line
) {
    checks += 1
    let values = ExplicitTimes.parse(text, published: formatter.date(from: published)!)
    let results = values.map { formatter.string(from: $0) }
    if results != expected {
        failures += 1
        print("FAIL \(line): \(text) -> \(results) expected \(expected)")
    }
}
let nextTwo = ["2026-12-30T00:00:00Z", "2026-12-31T00:00:00Z"]
verify(
    "We will reset today at 4pm PST and tomorrow at 2pm PST",
    ["2026-12-30T00:00:00Z", "2026-12-30T22:00:00Z"])
verify("Resets on Dec 30 at 4pm PT and Dec 31 at 3pm PT", ["2026-12-31T00:00:00Z", "2026-12-31T23:00:00Z"])
verify("Today and tomorrow by 4pm PST", nextTwo)
verify("Today and tomorrow before 4pm PST", nextTwo)
verify("Today and tomorrow no later than 4pm PST", nextTwo)
verify("Dec 30 and Dec 31 at 4pm PST", ["2026-12-31T00:00:00Z", "2027-01-01T00:00:00Z"])
verify("2026-12-29T20:00:00Z and 2026-12-30T20:00:00Z", ["2026-12-29T20:00:00Z", "2026-12-30T20:00:00Z"])
verify("tomorrow and the day after tomorrow at 4pm PST", ["2026-12-31T00:00:00Z", "2027-01-01T00:00:00Z"])
verify("Dec 31 and Jan 1 at 4 PM Pacific time", ["2027-01-01T00:00:00Z", "2027-01-02T00:00:00Z"])
verify(
    "December 31, 2026 at 4:15 PT and January 1, 2027 at 4:16 PM PT",
    ["2026-12-31T12:15:00Z", "2027-01-02T00:16:00Z"])
verify("Today at 4 pm and tomorrow at 4 pm PT", nextTwo)
verify("Dec. 29th, Dec. 30th, and Dec. 31st at 4:00 p.m. (PST)", nextTwo + ["2027-01-01T00:00:00Z"])
verify("Today at 16:00 UTC and tomorrow at 04:00 UTC+8", ["2026-12-29T16:00:00Z", "2026-12-29T20:00:00Z"])
verify("Today and tomorrow at 4pm PT.", nextTwo, published: "2026-12-29T23:45:00Z")
verify(
    "Today and tomorrow at 6pm PT.", ["2026-12-30T02:00:00Z", "2026-12-31T02:00:00Z"],
    published: "2026-12-30T00:30:00Z")
verify(
    "Today and tomorrow at 4pm PT.", ["2026-07-02T23:00:00Z", "2026-07-03T23:00:00Z"],
    published: "2026-07-02T12:30:00Z")
verify(
    "Today and tomorrow at 4pm PT.", ["2027-03-14T00:00:00Z", "2027-03-14T23:00:00Z"],
    published: "2027-03-13T18:00:00Z")
verify("2026-12-29T20:00:00-04:00 and 2026-12-31T08:00:00+08:00", nextTwo)
verify("today at 4pm PST, tomorrow at 7pm EST", nextTwo)
verify(
    "tomorrow at 12am UTC, then the day after tomorrow at noon UTC",
    ["2026-12-30T00:00:00Z", "2026-12-31T12:00:00Z"])
verify("2026-12-29T16:00:00-08:00 and 2026-12-30T00:00:00Z")
verify("Tomorrow 2:30 PT and the day after tomorrow at 2:30 PT", published: "2027-03-13T18:00:00Z")
verify("Tomorrow 1:30 PT and the day after tomorrow at 1:30 PT", published: "2027-11-06T18:00:00Z")
verify("Tomorrow at 4pm PT")
verify("We will reset again tomorrow")
verify("Today and tomorrow morning")
verify("Today at 4pm and tomorrow at 2pm")
verify("Today at 4pm PST and tomorrow")
verify("Today and tomorrow by 4pm")
verify("Today at 4pm PST or tomorrow at 2pm PST")
verify("Between today at 4pm PST and tomorrow at 2pm PST")
verify("From Dec 30 at 2pm PT to Dec 31 at 2pm PT")
verify("2026-12-29T20:00:00Z – 2026-12-30T20:00:00Z")
verify("2026-12-29T20:00:00Z through 2026-12-30T20:00:00Z")
verify("Today at 4pm PST and tomorrow at 25:00 UTC")
verify("Dec 32 and Jan 1 at 4pm PST")
verify("today and tomorrow at 4pm XYZ")
verify("Today at 4pm PST and tomorrow at 5pm CST")
verify("Today and tomorrow at 4pm UTC+15")
verify("today at 4pm PST and tomorrow at 4pm PST", published: "2026-12-30T02:00:00Z")
verify("Today at 9am and 4pm PT", ["2026-12-29T17:00:00Z", "2026-12-30T00:00:00Z"])
verify("Today at 4pm PST and then again at 7pm PST", ["2026-12-30T00:00:00Z", "2026-12-30T03:00:00Z"])
verify("Dec 30 and 31 at 4pm PST", ["2026-12-31T00:00:00Z", "2027-01-01T00:00:00Z"])
verify("December 30th & 31st by 4pm PT", ["2026-12-31T00:00:00Z", "2027-01-01T00:00:00Z"])
verify("Today at 9am – 4pm PT")
verify("9am and 4pm PT")
verify("We may reset today or tomorrow at 4pm PT")
verify("Today at 4pm PT and tomorrow at 2pm PT are no longer planned.")
verify(
    "Today at 4pm PT, tomorrow at 2pm PT, and the day after tomorrow at noon PT",
    ["2026-12-30T00:00:00Z", "2026-12-30T22:00:00Z", "2026-12-31T20:00:00Z"])
verify("Today at 4pm PT and tomorrow after lunch")
verify("Tomorrow and the day after tomorrow at 9am")
verify("")
print("\(checks - failures)/\(checks) explicit time checks passed")
if failures > 0 { exit(1) }
