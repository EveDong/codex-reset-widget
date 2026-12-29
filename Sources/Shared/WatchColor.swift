/// Shared sRGB values for the widget, optional desktop card and notification banner.
struct WatchColor {
    let day: Int
    let night: Int

    static let primary = WatchColor(day: 0x142A35, night: 0xEFF8FC)
    static let subtle = WatchColor(day: 0x526975, night: 0xA9BFC8)
    static let quota = WatchColor(day: 0x007562, night: 0x68E9C8)
    static let edge = WatchColor(day: 0x18B7A3, night: 0x27C1B8)
    static let forecast = WatchColor(day: 0xA24A08, night: 0xFFBF76)
    static let low = WatchColor(day: 0xB52E40, night: 0xFF8D98)
    static let base = WatchColor(day: 0xF9FCFD, night: 0x121E2B)
    static let middle = WatchColor(day: 0xF2F9F9, night: 0x142631)
    static let top = WatchColor(day: 0xE2F6F0, night: 0x113936)
}
