import SwiftUI

struct DashboardView: View {
    let host: Host
    @Environment(AppViewModel.self) private var appViewModel

    private var manager: ConnectionManager {
        appViewModel.connectionManager(for: host.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    Text("Dashboard")
                        .font(.title)
                        .fontWeight(.bold)
                    Text("— \(host.name)")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    connectionButton
                }

                // Gateway Status Card
                gatewayStatusCard

                // Metrics Grid
                metricsGrid

                // Channels Table
                channelsSection
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Components

    @ViewBuilder
    private var connectionButton: some View {
        let state = appViewModel.connectionState(for: host.id)
        HStack(spacing: 8) {
            ConnectionStatusBadge(state: state)
            if state.isConnected {
                Button("Disconnect") { appViewModel.disconnect(hostID: host.id) }
            } else {
                Button("Connect") { appViewModel.connect(hostID: host.id) }
            }
        }
    }

    @ViewBuilder
    private var gatewayStatusCard: some View {
        let status = manager.gatewayStatus
        HStack {
            Image(systemName: status?.isOnline == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.title)
                .foregroundStyle(status?.isOnline == true ? .green : .red)
            VStack(alignment: .leading) {
                Text("Gateway Status")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(status?.isOnline == true ? "Healthy" : "Offline")
                    .font(.title3)
                    .fontWeight(.semibold)
            }
            Spacer()
            if let version = status?.version {
                StatusBadge(status: "v\(version)", color: .blue)
            }
        }
        .padding()
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
    }

    @ViewBuilder
    private var metricsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
            MetricCard(title: "Active Sessions", value: "—", icon: "person.2")
            MetricCard(title: "Messages Today", value: "—", icon: "message")
            MetricCard(title: "Uptime", value: manager.gatewayStatus?.uptimeFormatted ?? "—", icon: "clock")
            MetricCard(title: "Active Channels", value: "—", icon: "antenna.radiowaves.left.and.right")
        }
    }

    @ViewBuilder
    private var channelsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Channels")
                .font(.headline)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            if appViewModel.connectionState(for: host.id).isConnected {
                Text("Connected — channel data will appear here")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                Text("Connect to view channel data")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title)
                .fontWeight(.bold)
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
    }
}
