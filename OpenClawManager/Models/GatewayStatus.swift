import Foundation

struct GatewayStatus: Equatable {
    var isOnline: Bool
    var version: String?
    var host: String?
    var connId: String?
    var healthOk: Bool?
    var healthTs: Date?

    var uptimeFormatted: String? {
        guard let healthTs else { return nil }
        let interval = Date().timeIntervalSince(healthTs)
        let days = Int(interval) / 86400
        let hours = (Int(interval) % 86400) / 3600
        if days > 0 { return "\(days)d \(hours)h" }
        let minutes = (Int(interval) % 3600) / 60
        return "\(hours)h \(minutes)m"
    }
}
