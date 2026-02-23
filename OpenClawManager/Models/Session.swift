import Foundation

struct Session: Identifiable, Codable, Equatable {
    let id: String
    var channelName: String
    var userName: String
    var agentName: String?
    var status: SessionStatus
    var lastMessage: String?
    var startedAt: Date
    var updatedAt: Date

    enum SessionStatus: String, Codable, Equatable {
        case active
        case ended
    }
}
