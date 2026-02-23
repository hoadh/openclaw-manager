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
            if let host = status?.host {
                Text(host)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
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
        let channels = manager.channels
        let activeCount = channels.filter(\.running).count
        let totalCount = channels.count

        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
            MetricCard(
                title: "Channels",
                value: "\(activeCount)/\(totalCount)",
                icon: "antenna.radiowaves.left.and.right"
            )
            MetricCard(
                title: "Health",
                value: manager.gatewayStatus?.healthOk == true ? "OK" : "—",
                icon: "heart.fill"
            )
            MetricCard(
                title: "Server",
                value: manager.gatewayStatus?.version ?? "—",
                icon: "server.rack"
            )
        }
    }

    @ViewBuilder
    private var channelsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Channels")
                .font(.headline)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            if manager.channels.isEmpty {
                if appViewModel.connectionState(for: host.id).isConnected {
                    Text("Waiting for health data...")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    Text("Connect to view channel data")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
            } else {
                ForEach(manager.channels) { channel in
                    HStack {
                        Image(systemName: channel.running ? "circle.fill" : "circle")
                            .font(.caption)
                            .foregroundStyle(channel.running ? .green : .gray)
                        Text(channel.name)
                            .fontWeight(.medium)
                        Spacer()
                        StatusBadge(
                            status: channel.statusText,
                            color: channel.running ? .green : .gray
                        )
                    }
                    .padding(12)
                    .background(.background)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                }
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
