import Foundation

struct Host: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var hostname: String
    var port: Int
    var connectionMethod: ConnectionMethod
    var sshUser: String?
    var sshPort: Int?
    var sshKeyPath: String?
    // Note: authToken and deviceToken stored in Keychain only (not serialized)

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = AppConstants.defaultPort,
        connectionMethod: ConnectionMethod = .sshTunnel,
        sshUser: String? = nil,
        sshPort: Int? = AppConstants.defaultSSHPort,
        sshKeyPath: String? = nil
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.connectionMethod = connectionMethod
        self.sshUser = sshUser
        self.sshPort = sshPort
        self.sshKeyPath = sshKeyPath
    }
}
