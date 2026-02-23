# System Architecture - OpenClaw Manager

**Complete system design, component interactions, and security model.**

## High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                          macOS App                              │
├─────────────────────────────────────────────────────────────────┤
│                      SwiftUI Layer                              │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │ NavigationSplitView                                      │   │
│  │  ├─ Sidebar: HostList + SectionPicker                   │   │
│  │  └─ Detail: ContentRouter                               │   │
│  │     ├─ DashboardView    (gateway status + metrics)      │   │
│  │     ├─ ConfigEditorView (visual + JSON editor)          │   │
│  │     └─ SessionListView  (session browser + chat)        │   │
│  └──────────────────────────────────────────────────────────┘   │
├─────────────────────────────────────────────────────────────────┤
│               State Management Layer (@Observable)             │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │ AppViewModel (@MainActor)                                │   │
│  │  ├─ HostStore (persistence + connection pool)           │   │
│  │  ├─ selectedHostID, selectedSection                      │   │
│  │  └─ connectionManagers: [UUID: ConnectionManager]        │   │
│  └──────────────────────────────────────────────────────────┘   │
├─────────────────────────────────────────────────────────────────┤
│              Connection Management Layer                        │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │ ConnectionManager (@MainActor, per-host)                │   │
│  │  ├─ WebSocketClient (URLSessionWebSocketTask)           │   │
│  │  ├─ SSHTunnelManager (Process-based ssh -L)             │   │
│  │  ├─ RPCClient (actor, request routing)                  │   │
│  │  └─ KeychainService (credential lookup)                 │   │
│  │                                                          │   │
│  │ State Flow:                                             │   │
│  │  disconnected → connecting → connected                  │   │
│  │             ↓ (error/disconnect)                        │   │
│  │          reconnecting (exponential backoff)             │   │
│  └──────────────────────────────────────────────────────────┘   │
├─────────────────────────────────────────────────────────────────┤
│                    Security Layer                               │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │ Keychain (macOS Security.framework)                      │   │
│  │  ├─ Auth tokens (per host ID)                           │   │
│  │  └─ Device tokens (per host ID)                         │   │
│  │                                                          │   │
│  │ SSH Key Management                                       │   │
│  │  └─ Read from ~/.ssh/ paths (user-provided paths)       │   │
│  │                                                          │   │
│  │ Storage                                                  │   │
│  │  ├─ Hosts JSON: ~/Lib/Application Support/OCM/hosts.json│   │
│  │  └─ Device ID: UserDefaults "deviceId"                  │   │
│  └──────────────────────────────────────────────────────────┘   │
├─────────────────────────────────────────────────────────────────┤
│                  Transport Layer                                │
│  Three connection methods:                                      │
│                                                                 │
│  1. SSH Tunnel                                                  │
│     client → ssh -L (local port) → gateway                      │
│                                                                 │
│  2. Direct WebSocket + TLS                                      │
│     client → wss://hostname:port → gateway                      │
│                                                                 │
│  3. Tailscale/VPN                                               │
│     client → ws://tailscale-ip:port → gateway                   │
│  └──────────────────────────────────────────────────────────────┘
└─────────────────────────────────────────────────────────────────┘
                              ↓
                    ┌─────────────────────┐
                    │ OpenClaw Gateway    │
                    │ on VPS Server       │
                    └─────────────────────┘
```

## Component Descriptions

### AppViewModel (@Observable, @MainActor)
**Root state container for entire app.**

```
Responsibilities:
  • Host selection (selectedHostID)
  • Section navigation (selectedSection: dashboard/config/sessions)
  • Host store access (delegates to HostStore)
  • Connection orchestration (delegates to ConnectionManager via HostStore)
  • UI alerts/errors (errorMessage, showingAddHost, editingHost)

Lifespan: Singleton, created in App entry point
```

### HostStore (@Observable, @MainActor)
**Manages host CRUD, persistence, and connection manager pool.**

```
Responsibilities:
  • Load/save hosts from ~/Lib/Application Support/OpenClawManager/hosts.json
  • Host CRUD (add/update/delete)
  • Lazy connection manager creation
  • Disconnect cleanup

Lifespan: Singleton, owned by AppViewModel
Pool: Dictionary[UUID: ConnectionManager] (one per host)
```

### ConnectionManager (@Observable, @MainActor)
**Orchestrates connection flow and manages per-host state.**

```
Flow:
  1. User calls HostStore.connectHost(hostID)
  2. HostStore gets ConnectionManager from pool
  3. ConnectionManager.connect(to: host)
     a. Establish transport (SSH tunnel, direct WS, or Tailscale)
     b. WebSocket connect to resolved URL
     c. Perform handshake (send connect message, wait hello-ok)
     d. Create RPCClient and start listening
     e. Fetch initial gateway status
     f. Set connectionState = .connected
  4. Listen to events, update gatewayStatus on gateway.status.changed

Lifespan: Per-host, pool cleanup on app shutdown
State: ConnectionState (enum), GatewayStatus (struct)
```

### WebSocketClient (@Observable, @MainActor)
**Low-level WebSocket protocol handling.**

```
Features:
  • URLSessionWebSocketTask backend (native, no deps)
  • Callback-based message dispatch (supports multiple listeners)
  • Automatic ping/pong every 30s
  • One-shot event wait for handshake
  • Error recovery via connectionState

Key Methods:
  • connect(to: URL)
  • send(_ message: Encodable)
  • waitForEvent(named:) → one-shot continuation
  • addMessageHandler() → callback registration
  • disconnect()

Lifespan: Per-connection, owned by ConnectionManager
```

### SSHTunnelManager (@Observable, @MainActor)
**SSH tunnel lifecycle management.**

```
Process Flow:
  1. find available local port via socket binding
  2. spawn /usr/bin/ssh -L 127.0.0.1:localport:remotehost:remoteport
  3. set up error/output pipes
  4. wait for tunnel ready (port open polling, 10s timeout)
  5. return local port to caller

Cleanup:
  • terminate process gracefully
  • wait up to 5s, then SIGINT
  • reset state

Configuration:
  • StrictHostKeyChecking=accept-new (accept new known_hosts)
  • BatchMode=yes (no interactive prompts)
  • ServerAliveInterval=30, ServerAliveCountMax=3 (keep-alive)

Lifespan: Temporary, reusable for multiple connections
```

### RPCClient (actor)
**Thread-safe RPC request/response routing.**

```
Request-Response:
  1. User calls call(method:, params:)
  2. Generate UUID as request id
  3. Register CheckedContinuation in pendingRequests[id]
  4. Send WSRequestMessage via WebSocket
  5. Start 30s timeout task
  6. Wait on continuation
  7. WebSocket dispatcher routes WSResponse to handleMessage()
  8. Match response.id to pending request
  9. Resume continuation with payload
  10. Return result to caller

Events:
  • Register handlers via onEvent()
  • On WSEvent received, call all handlers
  • Handlers invoked sequentially

Lifespan: Per-connection, created after handshake, destroyed on disconnect
Thread-Safe: Actor-based (async/await isolation)
```

### KeychainService (struct)
**Secure credential storage via macOS Keychain.**

```
Storage Strategy:
  • Service: "com.openclaw.manager"
  • Account: "{hostID}-authToken" or "{hostID}-deviceToken"
  • Accessibility: kSecAttrAccessibleWhenUnlocked
  • No expiration (user manages via app delete)

Methods:
  • saveAuthToken(_, forHostID:)
  • loadAuthToken(forHostID:) → String?
  • saveDeviceToken(_, forHostID:)
  • loadDeviceToken(forHostID:) → String?
  • deleteAll(forHostID:)

Security:
  • Credentials never serialized to disk
  • Locked when screen sleeps
  • Unique account per host

Lifespan: Utility, created on-demand
```

## Connection Flow in Detail

### SSH Tunnel Method

```
┌─────────────────────────────────────────────────────────┐
│ User connects via SSH Tunnel                            │
└─────────────────────────────────────────────────────────┘
         ↓
1. SSHTunnelManager.open(
     user: "root",
     host: "server.example.com",
     sshPort: 22,
     remotePort: 18789,
     keyPath: "~/.ssh/id_rsa"
   )
         ↓
2. Find available local port (e.g., 55123)
         ↓
3. Spawn Process:
   ssh -N -L 127.0.0.1:55123:127.0.0.1:18789 \
       -p 22 -o ServerAliveInterval=30 \
       -o ServerAliveCountMax=3 -o BatchMode=yes \
       -o StrictHostKeyChecking=accept-new \
       -i ~/.ssh/id_rsa root@server.example.com
         ↓
4. Wait for tunnel ready (poll port, max 10s)
         ↓
5. Return local port 55123
         ↓
6. WebSocketClient.connect(to: ws://127.0.0.1:55123)
         ↓
7. ... handshake + RPC ...
```

### Direct WebSocket Method

```
1. WebSocketClient.connect(
     to: wss://server.example.com:18789
   )
2. URLSessionWebSocketTask handles TLS
3. ... handshake + RPC ...
```

### Tailscale/VPN Method

```
1. Assume Tailscale installed and running
2. Resolve tailscale host IP (e.g., 100.123.45.67)
3. WebSocketClient.connect(
     to: ws://100.123.45.67:18789
   )
4. ... handshake + RPC ...
```

## Message Protocol

### Outgoing Messages

**Connect (Handshake):**
```json
{
  "type": "connect",
  "params": {
    "auth": {
      "token": "optional-auth-token",
      "deviceToken": "optional-device-token"
    },
    "device": {
      "deviceId": "uuid",
      "name": "hostname",
      "platform": "macos"
    },
    "role": "operator",
    "scopes": ["operator.read", "operator.write"]
  }
}
```

**RPC Request:**
```json
{
  "type": "req",
  "id": "uuid",
  "method": "gateway.status",
  "params": { ... }
}
```

### Incoming Messages

**RPC Response:**
```json
{
  "type": "res",
  "id": "uuid",
  "ok": true,
  "payload": {
    "ok": true,
    "version": "1.0.0",
    "pid": 12345
  },
  "error": null
}
```

**Event:**
```json
{
  "type": "event",
  "event": "gateway.status.changed",
  "payload": {
    "ok": true,
    "version": "1.0.0",
    "pid": 12345
  },
  "seq": 1,
  "stateVersion": 42
}
```

## Data Flow

### Read (Dashboard)
```
DashboardView
  └─ @Environment AppViewModel
     └─ ConnectionManager.gatewayStatus
        ↑ Updated on:
        ├─ ConnectionManager.fetchGatewayStatus() [initial poll]
        ├─ RPCClient event handler [gateway.status.changed]
        └─ User manual refresh [RPC call]
```

### Write (Config Editor)
```
ConfigEditorView
  └─ User edits config
     └─ Save button → RPCClient.call(method: "config.set", params: newConfig)
        └─ Gateway persists config
        └─ Event broadcast [config.changed]
        └─ RPCClient handlers update local state
```

### State Propagation
```
WebSocket receives message
  └─ WebSocketClient dispatcher
     └─ RPCClient.handleMessage()
        ├─ Response case: match ID, resume continuation
        ├─ Event case: invoke all event handlers
        └─ Handlers run on MainActor (Task { @MainActor })
           └─ Update @Observable state
              └─ SwiftUI re-render

Result: Sub-100ms UI update for events
```

## Security Architecture

### Credential Protection

```
User enters auth token
  ├─ NOT stored in JSON (hosts.json)
  └─ Stored in Keychain with:
     ├─ Service: "com.openclaw.manager"
     ├─ Account: "{hostID}-authToken"
     ├─ Accessible: whenUnlocked
     └─ Locked when screen sleeps

SSH Keys
  ├─ User provides path (e.g., ~/.ssh/id_rsa)
  ├─ NOT stored in Keychain (user-managed)
  ├─ Path stored in Host struct (no secrets)
  └─ SSH process uses system SSH agent or direct file access

Device Token
  ├─ Ephemeral token for this device
  ├─ Stored in Keychain per-host
  ├─ Provided by gateway on first connect
  ├─ Used for replay protection
  └─ Can be refreshed on reconnect
```

### Connection Security

```
SSH Tunnel
  └─ Endpoint: Public SSH server
  └─ Encryption: SSH protocol (standard)
  └─ Auth: Key-based (no password)

Direct WebSocket + TLS
  └─ Endpoint: Public wss:// port
  └─ Encryption: TLS 1.2+
  └─ Cert: Self-signed or CA (user chooses)
  └─ Auth: Token-based (via handshake)

Tailscale/VPN
  └─ Endpoint: Private tailnet IP
  └─ Encryption: WireGuard (Tailscale)
  └─ Auth: Tailscale device auth + token
```

### Application Security

| Layer | Protection |
|-------|-----------|
| **App Sandbox** | Disabled (needs SSH/filesystem access) |
| **Code Signing** | Developer ID signing required for distribution |
| **Notarization** | macOS Gatekeeper validation |
| **Memory** | Swift memory safety, no unsafe pointer usage except socket ops |
| **IPC** | No external process communication |

## State Management Lifecycle

```
App Launch
  └─ OpenClawManagerApp @main
     └─ Create AppViewModel (@Observable)
        └─ Create HostStore
           └─ Load hosts from JSON
           └─ Initialize empty connections pool
        └─ Set default selectedSection = .dashboard
        └─ ContentView rendered

Host Selection
  └─ User clicks host in sidebar
     └─ AppViewModel.selectedHostID = hostID
     └─ SwiftUI re-renders detail
     └─ selectedHost computed property filters to Host

Connection
  └─ User clicks "Connect"
     └─ AppViewModel.connect(hostID)
        └─ HostStore.connectHost(hostID)
           └─ Get or create ConnectionManager
           └─ ConnectionManager.connect(to: host)
              └─ Establish transport
              └─ WebSocket connect
              └─ Handshake
              └─ RPCClient start
              └─ Set connectionState = .connected
              └─ UI reflects @Observable state

Event Streaming
  └─ Gateway sends event
     └─ WebSocket receives
     └─ RPCClient event handler
     └─ Update @Observable ConnectionManager.gatewayStatus
     └─ SwiftUI detects change
     └─ Re-render views that reference gatewayStatus

Disconnect
  └─ User clicks "Disconnect"
     └─ AppViewModel.disconnect(hostID)
        └─ ConnectionManager.disconnect()
           └─ Stop RPC listener
           └─ WebSocket disconnect
           └─ SSH tunnel close
           └─ Set connectionState = .disconnected
           └─ UI grays out, shows "Disconnected"
```

## Performance Considerations

| Aspect | Strategy |
|--------|----------|
| **Main Thread** | All state updates on @MainActor to prevent UI lag |
| **Async I/O** | All network ops async/await, never block main thread |
| **Message Dispatch** | Callback-based, O(n) handlers but typically 2-3 listeners |
| **Memory** | Connection pool reuses ConnectionManager per host (no re-create) |
| **Latency** | RPC timeout 30s, SSH tunnel setup 10s, typical E2E 1-2s |
| **Bandwidth** | Minimal; ping/pong only, event payloads JSON (KB-sized) |

---

**Last Updated:** 2026-02-23 | **Version:** 1.0
