---
title: "Phase 4 - Dashboard & Monitoring"
status: pending
priority: P1
effort: 8h
---

# Phase 4: Dashboard & Monitoring

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 3](./phase-03-host-management.md) | **Next:** [Phase 5](./phase-05-configuration-editor.md)

## Overview

Build the real-time dashboard showing gateway status, active sessions count, connected channels, message throughput, and node information. All data sourced from WebSocket RPC calls and live event streams.

## Key Insights

- Initial data fetched via RPC (`gateway.status`, `sessions.list`, `channels.list`, `nodes.list`)
- Live updates via events (`gateway.status.changed`, `session.created/updated/deleted`, `channel.*`, `node.*`)
- Throughput chart: rolling window of message events (last 5 minutes), rendered with Swift Charts
- Swift Charts is built into macOS 14+ (no dependency needed)
- Dashboard auto-refreshes on host connection; clears on disconnect

## Requirements

- Display gateway online/offline status with uptime
- Show active sessions count, connected channels count
- List connected channels with provider type and status
- Show message throughput as a live-updating line chart (5-min rolling window)
- Display connected nodes with capabilities
- All metrics update in real-time via WebSocket events
- Graceful empty states when disconnected

## Architecture & Code Structure

```
Views/
├── Dashboard/
│   ├── DashboardView.swift            # Main dashboard layout (grid of cards)
│   ├── GatewayStatusCard.swift        # Online/offline badge, uptime, version
│   ├── MetricCard.swift               # Reusable stat card (number + label)
│   ├── ChannelListCard.swift          # Connected channels table
│   ├── ThroughputChartCard.swift      # Swift Charts line chart
│   └── NodeListCard.swift             # Connected nodes table

ViewModels/
└── DashboardViewModel.swift           # @Observable, fetches data + processes events
```

## Implementation Steps

### Step 1: DashboardViewModel

**File: `ViewModels/DashboardViewModel.swift`**

```swift
import Foundation

@Observable
final class DashboardViewModel {
    var gatewayStatus: GatewayStatus?
    var sessions: [Session] = []
    var channels: [Channel] = []
    var nodes: [NodeInfo] = []
    var throughputSamples: [ThroughputSample] = []
    var isLoading = true
    var error: String?

    private var eventTask: Task<Void, Never>?
    private weak var connectionManager: ConnectionManager?

    var activeSessionCount: Int { sessions.filter(\.isActive).count }
    var connectedChannelCount: Int { channels.filter(\.isConnected).count }

    func attach(to connectionManager: ConnectionManager) {
        self.connectionManager = connectionManager
        eventTask?.cancel()
        eventTask = Task { await listenForEvents() }
    }

    func fetchInitialData() async {
        guard let rpc = connectionManager?.rpcClient else { return }
        isLoading = true
        do {
            async let status = rpc.call(method: "gateway.status")
            async let sessionList = rpc.call(method: "sessions.list")
            async let channelList = rpc.call(method: "channels.list")
            async let nodeList = rpc.call(method: "nodes.list")
            // Decode each response into typed models
            gatewayStatus = try decode(await status)
            sessions = try decode(await sessionList)
            channels = try decode(await channelList)
            nodes = try decode(await nodeList)
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
        }
    }

    func detach() {
        eventTask?.cancel()
        eventTask = nil
    }

    // Private
    private func listenForEvents() async { ... }
    private func handleEvent(_ event: String, payload: AnyCodable) { ... }
    private func appendThroughputSample() { ... }
    private func trimOldSamples() { ... }
}
```

**Event handling:**
- `gateway.status.changed` -> update `gatewayStatus`
- `session.created` -> append to `sessions`
- `session.updated` -> update matching session
- `session.deleted` -> remove from `sessions`
- `channel.created/updated/deleted` -> same pattern for `channels`
- `node.discovered/lost` -> same pattern for `nodes`
- Track message events for throughput sampling

### Step 2: ThroughputSample model

```swift
struct ThroughputSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let messageCount: Int
}
```

Rolling window: keep samples for last 5 minutes, bucket by 10-second intervals. On each message event, increment current bucket. Timer fires every 10s to create new bucket and trim old ones.

### Step 3: DashboardView (main layout)

**File: `Views/Dashboard/DashboardView.swift`**

```swift
import SwiftUI

struct DashboardView: View {
    @Environment(AppViewModel.self) private var appViewModel
    @State private var dashboardVM = DashboardViewModel()

    var body: some View {
        ScrollView {
            if dashboardVM.isLoading {
                ProgressView("Loading dashboard...")
            } else if let error = dashboardVM.error {
                ContentUnavailableView("Error", systemImage: "exclamationmark.triangle",
                    description: Text(error))
            } else {
                LazyVGrid(columns: [
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible())
                ], spacing: 16) {
                    GatewayStatusCard(status: dashboardVM.gatewayStatus)
                    MetricCard(title: "Active Sessions",
                               value: "\(dashboardVM.activeSessionCount)",
                               icon: "bubble.left.and.bubble.right")
                    MetricCard(title: "Channels",
                               value: "\(dashboardVM.connectedChannelCount)",
                               icon: "antenna.radiowaves.left.and.right")
                }

                ThroughputChartCard(samples: dashboardVM.throughputSamples)
                    .frame(height: 200)

                HStack(alignment: .top, spacing: 16) {
                    ChannelListCard(channels: dashboardVM.channels)
                    NodeListCard(nodes: dashboardVM.nodes)
                }
            }
        }
        .padding()
        .navigationTitle("Dashboard")
        .task {
            if let manager = appViewModel.currentConnectionManager() {
                dashboardVM.attach(to: manager)
                await dashboardVM.fetchInitialData()
            }
        }
        .onDisappear {
            dashboardVM.detach()
        }
    }
}
```

### Step 4: GatewayStatusCard

**File: `Views/Dashboard/GatewayStatusCard.swift`**

```swift
import SwiftUI

struct GatewayStatusCard: View {
    let status: GatewayStatus?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Circle()
                        .fill(status?.isOnline == true ? .green : .red)
                        .frame(width: 12, height: 12)
                    Text(status?.isOnline == true ? "Online" : "Offline")
                        .font(.headline)
                }
                if let uptime = status?.uptime {
                    Label(formatUptime(uptime), systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let version = status?.version {
                    Label(version, systemImage: "tag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Gateway", systemImage: "server.rack")
        }
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        return "\(hours)h \(minutes)m"
    }
}
```

### Step 5: MetricCard (reusable)

**File: `Views/Dashboard/MetricCard.swift`**

```swift
import SwiftUI

struct MetricCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                Text(value)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
```

### Step 6: ThroughputChartCard

**File: `Views/Dashboard/ThroughputChartCard.swift`**

```swift
import SwiftUI
import Charts

struct ThroughputChartCard: View {
    let samples: [ThroughputSample]

    var body: some View {
        GroupBox {
            if samples.isEmpty {
                Text("No message activity")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Chart(samples) { sample in
                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Messages", sample.messageCount)
                    )
                    .interpolationMethod(.catmullRom)
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Messages", sample.messageCount)
                    )
                    .foregroundStyle(.blue.opacity(0.1))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .minute)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.minute().second())
                    }
                }
            }
        } label: {
            Label("Message Throughput (5 min)", systemImage: "chart.line.uptrend.xyaxis")
        }
    }
}
```

### Step 7: ChannelListCard and NodeListCard

Table views showing:
- **Channels:** Provider icon, name, status (connected/disconnected), message count
- **Nodes:** Name, platform, capabilities list, online status

Use SwiftUI `Table` for macOS-native column layout.

```swift
struct ChannelListCard: View {
    let channels: [Channel]

    var body: some View {
        GroupBox {
            if channels.isEmpty {
                Text("No channels").foregroundStyle(.secondary)
            } else {
                Table(channels) {
                    TableColumn("Provider") { Text($0.provider) }
                    TableColumn("Name") { Text($0.name) }
                    TableColumn("Status") { StatusBadge(isOnline: $0.isConnected) }
                }
            }
        } label: {
            Label("Channels", systemImage: "antenna.radiowaves.left.and.right")
        }
    }
}
```

### Step 8: NodeInfo model

```swift
struct NodeInfo: Identifiable, Codable {
    let id: String
    var name: String
    var platform: String
    var capabilities: [String]
    var isOnline: Bool
}
```

## Todo Checklist

- [ ] Implement `DashboardViewModel` with RPC data fetching
- [ ] Implement concurrent initial data fetch (async let)
- [ ] Implement event listener for live updates
- [ ] Implement throughput sampling (10s buckets, 5min window)
- [ ] Build `DashboardView` grid layout
- [ ] Build `GatewayStatusCard` with online/offline indicator
- [ ] Build `MetricCard` reusable component
- [ ] Build `ThroughputChartCard` with Swift Charts
- [ ] Build `ChannelListCard` with Table
- [ ] Build `NodeListCard` with Table
- [ ] Add `NodeInfo` model
- [ ] Add `ThroughputSample` model
- [ ] Wire DashboardView to ConnectionManager on appear
- [ ] Handle disconnected state (empty/unavailable view)
- [ ] Test: mock WebSocket feeds events, verify UI updates

## Success Criteria

- Dashboard loads initial data on host connection
- Metrics update live as events arrive
- Throughput chart renders rolling 5-minute window
- Channel and node tables populate correctly
- Disconnected host shows empty state (not stale data)
- No memory leaks from event listener tasks

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| High-frequency events overwhelm UI | Medium | Throttle UI updates to 10Hz max using `debounce` or timer-based batching |
| Chart performance with many samples | Low | Cap at 30 samples (5min / 10s buckets) |
| Race condition on detach during fetch | Low | Cancel tasks on detach; guard against nil connectionManager |

## Security Considerations

- Dashboard displays gateway token status but never shows the token value
- Node capabilities shown for visibility but not editable from dashboard
- No sensitive data displayed in chart or metric cards

## Next Steps

Phase 5 builds the configuration editor for remote openclaw.json management.
