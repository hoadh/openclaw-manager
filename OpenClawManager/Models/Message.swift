import Foundation

struct ChatMessage: Identifiable, Codable, Equatable {
    let id: String
    var sender: String
    var content: String
    var timestamp: Date
    var isFromAgent: Bool
}
