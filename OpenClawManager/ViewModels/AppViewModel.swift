import Foundation
import Observation

@MainActor
@Observable
final class AppViewModel {
    let hostStore = HostStore()

    var selectedHostID: UUID?
    var selectedSection: SidebarSection = .dashboard
    var showingAddHost = false
    var editingHost: Host?
    var errorMessage: String?

    var selectedHost: Host? {
        hostStore.hosts.first { $0.id == selectedHostID }
    }

    func connectionManager(for hostID: UUID) -> ConnectionManager {
        hostStore.connectionManager(for: hostID)
    }

    func connectionState(for hostID: UUID) -> ConnectionState {
        hostStore.connectionState(for: hostID)
    }

    func connect(hostID: UUID) {
        Task {
            do {
                try await hostStore.connectHost(hostID)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func disconnect(hostID: UUID) {
        Task {
            await hostStore.disconnectHost(hostID)
        }
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case configuration = "Configuration"
    case sessions = "Sessions"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.33percent"
        case .configuration: "gearshape"
        case .sessions: "bubble.left.and.bubble.right"
        }
    }
}
