import Foundation

struct Channel: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var provider: String
    var status: ChannelStatus
    var sessionCount: Int
    var messagesPerHour: Int

    enum ChannelStatus: String, Codable, Equatable {
        case active
        case error
        case starting
        case stopped
    }
}
