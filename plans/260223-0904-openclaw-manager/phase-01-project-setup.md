---
title: "Phase 1 - Project Setup"
status: pending
priority: P1
effort: 4h
---

# Phase 1: Project Setup

> **Context:** [plan.md](./plan.md) | **Next:** [Phase 2 - Connection Layer](./phase-02-connection-layer.md)

## Overview

Bootstrap the Xcode project with SPM, establish folder structure, create the app entry point with NavigationSplitView shell, and define core model types.

## Key Insights

- macOS 14+ required for @Observable and mature NavigationSplitView
- SPM-only project (no CocoaPods/Carthage)
- Non-sandboxed for SSH/filesystem access
- Single-window app with 2-column NavigationSplitView

## Requirements

- Xcode project compiles and runs on macOS 14+
- NavigationSplitView shows sidebar placeholder + detail placeholder
- Folder structure matches architecture from plan.md
- Core model stubs defined with Codable conformance
- App icon placeholder set

## Architecture & Code Structure

```
OpenClawManager/
├── Package.swift
├── OpenClawManager/
│   ├── App/
│   │   └── OpenClawManagerApp.swift          # @main entry, WindowGroup + NavigationSplitView
│   ├── Models/
│   │   ├── Host.swift                        # Host connection config
│   │   ├── ConnectionMethod.swift            # enum: ssh, direct, tailscale
│   │   ├── ConnectionState.swift             # enum: disconnected, connecting, connected, error
│   │   ├── GatewayStatus.swift               # Gateway health/metrics
│   │   ├── Session.swift                     # Chat session model
│   │   ├── Channel.swift                     # Messaging channel model
│   │   ├── Message.swift                     # Chat message model
│   │   ├── OpenClawConfig.swift              # Gateway configuration model
│   │   └── WSMessage.swift                   # WebSocket protocol message types
│   ├── Views/
│   │   ├── Sidebar/
│   │   │   └── SidebarView.swift             # Host list + navigation
│   │   ├── Dashboard/
│   │   │   └── DashboardView.swift           # Placeholder
│   │   ├── Config/
│   │   │   └── ConfigEditorView.swift        # Placeholder
│   │   ├── Sessions/
│   │   │   └── SessionListView.swift         # Placeholder
│   │   └── Shared/
│   │       ├── ContentRouterView.swift       # Routes detail based on sidebar selection
│   │       └── StatusBadge.swift             # Reusable connection status indicator
│   ├── ViewModels/
│   │   └── AppViewModel.swift                # Root @Observable, holds selected host + navigation state
│   ├── Services/
│   │   └── (empty, populated in Phase 2)
│   └── Utilities/
│       └── Constants.swift                   # App-wide constants (default port, app name, etc.)
└── OpenClawManagerTests/
    └── ModelTests.swift                      # Basic model encode/decode tests
```

## Implementation Steps

### Step 1: Create SPM executable package

**File: `Package.swift`**
```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OpenClawManager",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "OpenClawManager",
            path: "OpenClawManager"
        ),
        .testTarget(
            name: "OpenClawManagerTests",
            dependencies: ["OpenClawManager"],
            path: "OpenClawManagerTests"
        )
    ]
)
```

Note: For a proper macOS app with windowing, an Xcode project (`.xcodeproj`) is needed. SPM alone cannot produce a `.app` bundle with Info.plist, entitlements, and code signing. Create the Xcode project via `File > New > Project > macOS > App` with SwiftUI lifecycle, then organize sources into the folder structure above.

### Step 2: App entry point

**File: `OpenClawManagerApp.swift`**
```swift
import SwiftUI

@main
struct OpenClawManagerApp: App {
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appViewModel)
        }
        .defaultSize(width: 1000, height: 700)
    }
}

struct ContentView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        @Bindable var vm = appViewModel
        NavigationSplitView {
            SidebarView()
        } detail: {
            ContentRouterView()
        }
    }
}
```

### Step 3: Root ViewModel

**File: `AppViewModel.swift`**
```swift
import Foundation
import Observation

@Observable
final class AppViewModel {
    var hosts: [Host] = []
    var selectedHostID: Host.ID?
    var selectedSection: SidebarSection = .dashboard

    var selectedHost: Host? {
        hosts.first { $0.id == selectedHostID }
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
```

### Step 4: Core models

**File: `Host.swift`**
```swift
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
    var authToken: String?       // stored in Keychain, not serialized
    var deviceToken: String?     // persisted after pairing

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 18789,
        connectionMethod: ConnectionMethod = .sshTunnel,
        sshUser: String? = nil,
        sshPort: Int? = 22,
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
```

**File: `ConnectionMethod.swift`**
```swift
enum ConnectionMethod: String, Codable, CaseIterable, Identifiable {
    case sshTunnel = "SSH Tunnel"
    case directWebSocket = "Direct WebSocket (TLS)"
    case tailscale = "Tailscale / VPN"

    var id: String { rawValue }
}
```

**File: `ConnectionState.swift`**
```swift
enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting(attempt: Int)
    case error(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting..."
        case .connected: "Connected"
        case .reconnecting(let n): "Reconnecting (\(n))..."
        case .error(let msg): "Error: \(msg)"
        }
    }
}
```

**File: `WSMessage.swift`**
```swift
import Foundation

/// Outgoing messages
enum WSOutgoing: Encodable {
    case connect(auth: String, device: DeviceInfo, role: String, scopes: [String])
    case request(id: String, method: String, params: [String: AnyCodable]?)

    // Encode to OpenClaw wire format
}

/// Incoming messages
enum WSIncoming: Decodable {
    case response(id: String, ok: Bool, payload: AnyCodable?, error: String?)
    case event(event: String, payload: AnyCodable?, seq: Int?, stateVersion: Int?)
}

struct DeviceInfo: Codable {
    let deviceId: String
    let name: String
    let platform: String
}

/// Type-erased Codable wrapper for dynamic JSON
struct AnyCodable: Codable, Equatable, Hashable {
    let value: Any
    // Implementation: wrap JSONSerialization for encode/decode
}
```

**File: `GatewayStatus.swift`**
```swift
import Foundation

struct GatewayStatus: Codable {
    var isOnline: Bool
    var activeSessions: Int
    var connectedChannels: Int
    var uptime: TimeInterval?
    var version: String?
}
```

**File: `Session.swift`, `Channel.swift`, `Message.swift`** -- basic Identifiable + Codable structs with relevant fields (id, name, timestamps, status).

### Step 5: Placeholder views

**File: `SidebarView.swift`**
```swift
import SwiftUI

struct SidebarView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        @Bindable var vm = appViewModel
        List(selection: $vm.selectedHostID) {
            Section("Hosts") {
                if vm.hosts.isEmpty {
                    Text("No hosts configured")
                        .foregroundStyle(.secondary)
                }
                ForEach(vm.hosts) { host in
                    Label(host.name, systemImage: "server.rack")
                        .tag(host.id)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        .toolbar {
            ToolbarItem {
                Button(action: { /* add host */ }) {
                    Label("Add Host", systemImage: "plus")
                }
            }
        }
    }
}
```

**File: `ContentRouterView.swift`**
```swift
import SwiftUI

struct ContentRouterView: View {
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        if appViewModel.selectedHost != nil {
            switch appViewModel.selectedSection {
            case .dashboard:
                DashboardView()
            case .configuration:
                ConfigEditorView()
            case .sessions:
                SessionListView()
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
```

### Step 6: Constants

**File: `Constants.swift`**
```swift
enum AppConstants {
    static let defaultPort = 18789
    static let defaultSSHPort = 22
    static let appName = "OpenClaw Manager"
    static let keychainServiceName = "com.openclaw.manager"
    static let hostStorageFilename = "hosts.json"
}
```

### Step 7: Unit test stubs

**File: `ModelTests.swift`** -- test Host, GatewayStatus, Session encode/decode roundtrip.

## Todo Checklist

- [ ] Create Xcode project (macOS App, SwiftUI lifecycle, macOS 14+)
- [ ] Organize folder structure per architecture diagram
- [ ] Implement `OpenClawManagerApp.swift` with WindowGroup + NavigationSplitView
- [ ] Implement `AppViewModel` with @Observable
- [ ] Implement `SidebarSection` enum
- [ ] Define `Host`, `ConnectionMethod`, `ConnectionState` models
- [ ] Define `WSMessage` wire protocol types
- [ ] Define `GatewayStatus`, `Session`, `Channel`, `Message` model stubs
- [ ] Implement `AnyCodable` type-erased wrapper
- [ ] Create `SidebarView` with host list placeholder
- [ ] Create `ContentRouterView` routing to section placeholders
- [ ] Create `DashboardView`, `ConfigEditorView`, `SessionListView` placeholders
- [ ] Create `StatusBadge` reusable component
- [ ] Create `Constants.swift`
- [ ] Add model encode/decode roundtrip tests
- [ ] Verify app builds and launches with NavigationSplitView shell
- [ ] Disable App Sandbox in entitlements

## Success Criteria

- App compiles on macOS 14+ with zero warnings
- Launches to 2-column NavigationSplitView with sidebar + "No Host Selected" detail
- All models pass Codable roundtrip tests
- No external dependencies

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| SPM-only can't produce .app bundle | Medium | Use Xcode project; SPM for dependency management only |
| AnyCodable complexity for dynamic JSON | Low | Start simple, expand as API surface is explored |

## Security Considerations

- Disable App Sandbox entitlement (non-App Store distribution)
- Ensure `authToken` field excluded from Codable serialization (Keychain-only)
- Add `CodingKeys` to Host to omit sensitive fields from JSON persistence

## Next Steps

Phase 2 builds the connection layer: WebSocket client, SSH tunnel manager, Keychain service.
