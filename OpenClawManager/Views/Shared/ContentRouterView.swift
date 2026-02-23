import SwiftUI

struct ContentRouterView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        if let host = appViewModel.selectedHost {
            switch appViewModel.selectedSection {
            case .dashboard:
                DashboardView(host: host)
            case .configuration:
                ConfigEditorView(host: host)
            case .sessions:
                SessionListView(host: host)
            }
        } else {
            ContentUnavailableView(
                "No Host Selected",
                systemImage: "server.rack",
                description: Text("Select a host from the sidebar or add a new one.")
            )
        }
    }
}
