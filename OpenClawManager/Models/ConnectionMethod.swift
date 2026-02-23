import Foundation

enum ConnectionMethod: String, Codable, CaseIterable, Identifiable {
    case sshTunnel = "SSH Tunnel"
    case directWebSocket = "Direct WebSocket"
    case tailscale = "Tailscale / VPN"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .sshTunnel: "lock.shield"
        case .directWebSocket: "link"
        case .tailscale: "network"
        }
    }
}
