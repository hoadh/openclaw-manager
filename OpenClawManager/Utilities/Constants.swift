import Foundation

enum AppConstants {
    static let defaultPort = 18789
    static let defaultSSHPort = 22
    static let appName = "OpenClaw Manager"
    static let keychainServiceName = "com.openclaw.manager"
    static let hostStorageFilename = "hosts.json"
    static let reconnectMaxAttempts = 10
    static let reconnectMaxDelay: TimeInterval = 32
    static let rpcTimeout: TimeInterval = 30
    static let sshTunnelTimeout: TimeInterval = 10
    static let pingInterval: TimeInterval = 30

    static var appSupportDirectory: URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("OpenClawManager", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
