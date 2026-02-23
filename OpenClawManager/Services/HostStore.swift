import Foundation

@MainActor
@Observable
final class HostStore {
    var hosts: [Host] = []
    private var connections: [UUID: ConnectionManager] = [:]

    private let storageURL: URL

    init() {
        self.storageURL = AppConstants.appSupportDirectory
            .appendingPathComponent(AppConstants.hostStorageFilename)
        loadHosts()
    }

    // MARK: - CRUD

    func addHost(_ host: Host) {
        hosts.append(host)
        saveHosts()
    }

    func updateHost(_ host: Host) {
        if let idx = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[idx] = host
            saveHosts()
        }
    }

    func deleteHost(_ host: Host) async {
        await disconnectHost(host.id)
        KeychainService().deleteAll(forHostID: host.id)
        hosts.removeAll { $0.id == host.id }
        saveHosts()
    }

    // MARK: - Connections

    func connectionManager(for hostID: UUID) -> ConnectionManager {
        if let existing = connections[hostID] { return existing }
        let manager = ConnectionManager()
        connections[hostID] = manager
        return manager
    }

    func connectHost(_ hostID: UUID) async throws {
        guard let host = hosts.first(where: { $0.id == hostID }) else { return }
        let manager = connectionManager(for: hostID)
        try await manager.connect(to: host)
    }

    func disconnectHost(_ hostID: UUID) async {
        await connections[hostID]?.disconnect()
        connections.removeValue(forKey: hostID)
    }

    func disconnectAll() async {
        for (_, manager) in connections {
            await manager.disconnect()
        }
        connections.removeAll()
    }

    func connectionState(for hostID: UUID) -> ConnectionState {
        connections[hostID]?.connectionState ?? .disconnected
    }

    // MARK: - Persistence

    private func loadHosts() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            hosts = try JSONDecoder().decode([Host].self, from: data)
        } catch {
            print("Failed to load hosts: \(error)")
        }
    }

    private func saveHosts() {
        do {
            let data = try JSONEncoder().encode(hosts)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print("Failed to save hosts: \(error)")
        }
    }
}
