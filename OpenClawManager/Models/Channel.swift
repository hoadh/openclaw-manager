import Foundation

struct Channel: Identifiable, Equatable {
    let id: String
    var name: String
    var enabled: Bool
    var running: Bool
    var configured: Bool

    var statusText: String {
        if !configured { return "Not Configured" }
        if !enabled { return "Disabled" }
        return running ? "Running" : "Stopped"
    }

    var statusColor: String {
        if !configured || !enabled { return "gray" }
        return running ? "green" : "red"
    }
}
