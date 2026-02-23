# Codebase Summary - OpenClaw Manager

**Quick reference for all source files, models, services, and views.**

## Directory Structure

```
OpenClawManager/
├── App/                          # Entry point
├── ViewModels/                   # @Observable state classes
├── Views/                        # SwiftUI view hierarchy
│   ├── Shared/                   # Cross-section components
│   ├── Sidebar/                  # Host list + navigation
│   ├── Dashboard/                # Gateway status view
│   ├── Config/                   # Configuration editing
│   └── Sessions/                 # Session browser
├── Models/                       # Data structures
├── Services/                     # Business logic + connectivity
└── Utilities/                    # Constants, helpers
```

## Core Files Overview

### App Entry Point

| File | Purpose |
|------|---------|
| **OpenClawManagerApp.swift** | @main entry, creates AppViewModel, sets window size (1100x750), renders NavigationSplitView |

### ViewModels

| File | Type | Role |
|------|------|------|
| **AppViewModel.swift** | @Observable, @MainActor | Root state: selectedHostID, selectedSection, hosts list, error messages. Methods: connect(), disconnect(), connectionState() |

### Views

| Directory | File | Purpose |
|-----------|------|---------|
| **Shared** | ContentRouterView | Routes detail content (DashboardView/ConfigEditorView/SessionListView) based on selectedSection |
| | AddHostSheet | Modal form for host CRUD (name, hostname, port, connectionMethod, SSH credentials) |
| | StatusBadge | Connection state indicator (circle.fill + color + label) |
| **Sidebar** | SidebarView | Host list + section picker (Dashboard/Configuration/Sessions) |
| **Dashboard** | DashboardView | Displays gateway status (online/version/pid), fetches via RPC |
| **Config** | ConfigEditorView | Visual config editor + JSON raw view toggle |
| **Sessions** | SessionListView | Browse sessions, select to view channels + chat |

### Models

| File | Type | Codable | Purpose |
|------|------|---------|---------|
| **Host.swift** | struct | ✓ | Gateway connection config (name, hostname, port, connectionMethod, SSH credentials) |
| **ConnectionMethod.swift** | enum | ✓ | SSH Tunnel / Direct WebSocket / Tailscale |
| **ConnectionState.swift** | enum | - | Disconnected/Connecting/Connected/Reconnecting/Error states |
| **GatewayStatus.swift** | struct | ✓ | Gateway metadata (isOnline, version, pid, memoryMB, startedAt) |
| **WSMessage.swift** | mixed | ✓ | WebSocket protocol: WSConnectMessage, WSRequestMessage, WSResponse, WSEvent, DeviceInfo, JSONValue (type-erased JSON), parsing/encoding |
| **Session.swift** | struct | ✓ | Session metadata (id, name, isActive) |
| **Channel.swift** | struct | ✓ | Channel metadata (id, name, type, topic) |
| **Message.swift** | struct | ✓ | Chat message (id, timestamp, sender, text, isIncoming) |
| **OpenClawConfig.swift** | struct | ✓ | Gateway configuration structure (mirrors OpenClaw config schema) |

### Services

| File | Type | Purpose |
|------|------|---------|
| **HostStore.swift** | @Observable, @MainActor | Host CRUD (add/update/delete), persistence via JSON, connection manager pool |
| **ConnectionManager.swift** | @Observable, @MainActor | Orchestrates connection flow: establishes transport, performs handshake, manages RPC client |
| **WebSocketClient.swift** | @Observable, @MainActor | URLSessionWebSocketTask wrapper, callback-based message dispatch, ping/pong loop |
| **SSHTunnelManager.swift** | @Observable, @MainActor | Spawns ssh -L process, auto-selects local port, waits for tunnel ready |
| **RPCClient.swift** | actor | Request-response matching via UUID, timeout handling, event handler registry |
| **KeychainService.swift** | struct | Save/load/delete auth tokens and device tokens from macOS Keychain |

### Utilities

| File | Purpose |
|------|---------|
| **Constants.swift** | App configuration: defaultPort (18789), defaultSSHPort (22), timeouts (RPC 30s, SSH 10s, ping 30s), reconnect params (10 attempts, 32s max backoff) |

## Data Models Deep Dive

### Host
```swift
struct Host {
  id: UUID                        // Unique identifier
  name: String                    // Display name
  hostname: String               // IP or domain
  port: Int                       // Gateway port (default 18789)
  connectionMethod: ConnectionMethod
  sshUser: String?               // SSH login user
  sshPort: Int?                  // SSH server port (default 22)
  sshKeyPath: String?            // Path to SSH key file (~/.ssh/id_rsa)
}
```
**Note:** authToken and deviceToken stored in Keychain only (not serialized).

### ConnectionState
```swift
enum ConnectionState {
  case disconnected              // Initial state
  case connecting                // Establishing transport + handshake
  case connected                 // Ready for RPC
  case reconnecting(attempt: Int)
  case error(String)             // Connection failed

  var isConnected: Bool { ... }  // Computed convenience
  var label: String { ... }      // UI display text
  var color: Color { ... }       // UI indicator color
}
```

### WSMessage Protocol

**Outgoing:**
- `type = "connect"` - Handshake message with auth + device info
- `type = "req"` - RPC request (id, method, params)

**Incoming:**
- `type = "res"` - RPC response (id, ok, payload, error)
- `type = "event"` - Broadcast event (event name, payload, seq, stateVersion)

### JSONValue (Type-Erased JSON)
```swift
enum JSONValue: Equatable, Hashable {
  case string(String)
  case number(Double)
  case bool(Bool)
  case null
  case array([JSONValue])
  case object([String: JSONValue])

  // Convenience accessors
  var stringValue: String? { ... }
  var intValue: Int? { ... }
  var boolValue: Bool? { ... }
  var objectValue: [String: JSONValue]? { ... }
  var arrayValue: [JSONValue]? { ... }
}
```

Supports Encodable/Decodable for JSON serialization, conversion to/from Foundation types.

## Key Flows

### Connection Establishment
1. User selects host in sidebar
2. AppViewModel.connect(hostID) called
3. HostStore.connectHost(hostID) → ConnectionManager.connect(to: host)
4. ConnectionManager:
   - Calls establishTransport() → returns WebSocket URL (may spawn SSH tunnel)
   - Calls webSocket.connect() → establishes connection
   - Calls performHandshake() → sends connect message, waits for hello-ok event
   - Creates RPCClient and starts listening
   - Calls fetchGatewayStatus() to get initial status
   - Sets connectionState = .connected
5. Gateway status updates flow in via event handlers

### RPC Call Flow
1. View calls rpcClient.call(method: "gateway.status")
2. RPCClient generates UUID, registers CheckedContinuation
3. RPCClient sends WSRequestMessage with id
4. Gateway responds with WSResponse (id matches)
5. WebSocketClient dispatcher routes response to RPCClient
6. RPCClient matches id, resumes continuation with payload
7. Caller receives JSONValue result

### Host Persistence
1. HostStore loads on init from ~/Library/Application Support/OpenClawManager/hosts.json
2. On addHost/updateHost/deleteHost: updates hosts array, calls saveHosts()
3. saveHosts() encodes [Host] array to JSON, writes atomically

## Error Types

| Type | Cases | Usage |
|------|-------|-------|
| **WSError** | connectionFailed, handshakeFailed, timeout, disconnected, encodingFailed | WebSocket/RPC failures |
| **SSHTunnelError** | portBindFailed, processExited, timeout | SSH tunnel setup failures |
| **KeychainError** | saveFailed, loadFailed, deleteFailed | Keychain operations |

## Constants Reference

| Constant | Value | Purpose |
|----------|-------|---------|
| defaultPort | 18789 | OpenClaw gateway port |
| defaultSSHPort | 22 | SSH server port |
| rpcTimeout | 30s | Max wait for RPC response |
| sshTunnelTimeout | 10s | Max wait for SSH tunnel to open |
| pingInterval | 30s | WebSocket ping frequency |
| reconnectMaxAttempts | 10 | Auto-reconnect attempt limit |
| reconnectMaxDelay | 32s | Max exponential backoff delay |

## Testing

| File | Target | Purpose |
|------|--------|---------|
| **ModelTests.swift** | OpenClawManagerTests | Codable serialization for models, JSONValue type erasure |

---

**Last Updated:** 2026-02-23 | **Version:** 1.0
