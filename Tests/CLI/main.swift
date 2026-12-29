import Foundation

// Normal fixtures need time to start on a busy builder. Keep the hang test strict.
func test(_ name: String, timeout: TimeInterval = 5) throws -> [UsageWindow] {
    try UsageReader.query(
        executable: URL(fileURLWithPath: "Tests/CLI/Fixtures/protocol-" + name).standardizedFileURL,
        timeout: timeout)
}
func expect(_ expected: UsageReader.Failure, _ operation: () throws -> [UsageWindow]) {
    do {
        _ = try operation()
        fatalError("No error")
    } catch { precondition(error as? UsageReader.Failure == expected) }
}
let w = try test("ok")
precondition(
    w == [
        UsageWindow(
            usedPercent: 1.5, windowDurationMins: 300, resetsAt: Date(timeIntervalSince1970: 1_234_567_890)),
        UsageWindow(usedPercent: 50, windowDurationMins: 10080, resetsAt: nil),
    ])
let old = try UsageReader.windows(from: [
    "rateLimits": ["primary": ["usedPercent": 0], "secondary": NSNull()]
])
precondition(old == [UsageWindow(usedPercent: 0, windowDurationMins: nil, resetsAt: nil)])
expect(.noWindows) { try UsageReader.windows(from: ["rateLimits": ["primary": ["usedPercent": NSNull()]]]) }
expect(.unavailable) { try test("error") }
expect(.connection) {
    try UsageReader.query(executable: URL(fileURLWithPath: "/usr/bin/false"), timeout: 5)
}
let begin = Date()
expect(.timeout) { try test("hang", timeout: 0.5) }
precondition(Date().timeIntervalSince(begin) < 4)
print("OK")
