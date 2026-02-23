import Foundation

struct GatewayStatus: Codable, Equatable {
    var isOnline: Bool
    var version: String?
    var pid: Int?
    var memoryMB: Double?
    var startedAt: Date?

    var uptimeFormatted: String? {
        guard let startedAt else { return nil }
        let interval = Date().timeIntervalSince(startedAt)
        let days = Int(interval) / 86400
        let hours = (Int(interval) % 86400) / 3600
        if days > 0 { return "\(days)d \(hours)h" }
        let minutes = (Int(interval) % 3600) / 60
        return "\(hours)h \(minutes)m"
    }
}
