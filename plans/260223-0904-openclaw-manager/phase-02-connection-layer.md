---
title: "Phase 2 - Connection Layer"
status: pending
priority: P1
effort: 10h
---

# Phase 2: Connection Layer

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 1](./phase-01-project-setup.md) | **Next:** [Phase 3](./phase-03-host-management.md)

## Overview

Build the core networking stack: WebSocket client with async message streams, SSH tunnel manager using Process, connection orchestration across all three methods, Keychain credential storage, and auto-reconnect logic.

## Key Insights

- URLSessionWebSocketTask is async/await compatible; wrap receive loop as AsyncThrowingStream
- Process-based SSH is simplest for MVP; uses system SSH config, agent, known_hosts
- Keychain via Security.framework -- wrap in a clean service class
- Connection lifecycle: connect method setup (SSH tunnel / direct / tailscale) -> WebSocket handshake -> OpenClaw `connect` message -> `hello-ok` event -> ready
- Auto-reconnect with exponential backoff (1s -> 32s cap)

## Requirements

- WebSocket client connects, sends/receives JSON, exposes async event stream
- SSH tunnel spawns `ssh -L`, monitors process health, tears down on disconnect
- Direct WS and Tailscale/VPN connect without tunnel
- Keychain stores/retrieves auth tokens and device tokens per host
- Auto-reconnect on connection loss with backoff
- Connection state observable by UI via @Observable

## Architecture & Code Structure

```
Services/
├── WebSocketClient.swift          # URLSessionWebSocketTask wrapper, async streams
├── SSHTunnelManager.swift         # Process-based ssh -L lifecycle
├── ConnectionManager.swift        # Orchestrates connection method + WS + auth handshake
├── KeychainService.swift          # Security.framework CRUD for tokens
├── RPCClient.swift                # Typed RPC request/response over WebSocket
└── HostConnectionStore.swift      # Per-host connection state container

Models/
├── WSMessage.swift                # (from Phase 1, expanded with full encode/decode)
└── RPCError.swift                 # Typed RPC error
```

## Implementation Steps

### Step 1: WebSocketClient

**File: `Services/WebSocketClient.swift`**

```swift
import Foundation

@Observable
final class WebSocketClient: @unchecked Sendable {
    private(set) var state: ConnectionState = .disconnected
    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession
    private var messageContinuation: AsyncThrowingStream<WSIncoming, Error>.Continuation?

    var messages: AsyncThrowingStream<WSIncoming, Error> {
        AsyncThrowingStream { continuation in
            self.messageContinuation = continuation
        }
    }

    init(session: URLSession = .shared) {
        self.session = session
    }

    func connect(to url: URL) async throws { ... }
    func send(_ message: WSOutgoing) async throws { ... }
    func disconnect() { ... }

    // Private
    private func receiveLoop() async { ... }
    private func decodeMessage(_ data: Data) throws -> WSIncoming { ... }
}
```

**Key behaviors:**
- `connect(to:)` creates URLSessionWebSocketTask, resumes, starts receive loop
- `receiveLoop()` calls `webSocketTask.receive()` in a while loop, yields to continuation
- `send(_:)` encodes WSOutgoing to JSON string, sends as .string frame
- `disconnect()` cancels task with .goingAway, finishes continuation
- State transitions: disconnected -> connecting -> connected (on first receive) -> disconnected (on close)

### Step 2: SSHTunnelManager

**File: `Services/SSHTunnelManager.swift`**

```swift
import Foundation

@Observable
final class SSHTunnelManager {
    private(set) var isRunning = false
    private(set) var localPort: Int = 0
    private var process: Process?
    private var errorPipe: Pipe?

    /// Opens SSH tunnel. Returns local port when tunnel is ready.
    func open(
        user: String,
        host: String,
        sshPort: Int = 22,
        remoteHost: String = "127.0.0.1",
        remotePort: Int = 18789,
        keyPath: String? = nil
    ) async throws -> Int { ... }

    func close() { ... }

    // Private
    private func findAvailablePort() -> Int { ... }
    private func waitForTunnelReady(port: Int) async throws { ... }
}
```

**Key behaviors:**
- `open(...)` finds free local port, spawns `Process` with:
  ```
  /usr/bin/ssh -N -L 127.0.0.1:{localPort}:{remoteHost}:{remotePort}
                -p {sshPort} -o ServerAliveInterval=30
                -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes
                -o StrictHostKeyChecking=accept-new
                [-i {keyPath}] {user}@{host}
  ```
- `waitForTunnelReady(port:)` polls TCP connection to `127.0.0.1:{localPort}` until success or timeout (10s)
- `findAvailablePort()` binds ephemeral socket, reads assigned port, closes socket
- `close()` sends SIGTERM to process, waits for termination
- Monitor process via `process.terminationHandler` to detect unexpected exits
- Pipe stderr for error reporting

### Step 3: ConnectionManager

**File: `Services/ConnectionManager.swift`**

```swift
import Foundation

@Observable
final class ConnectionManager {
    private(set) var connectionState: ConnectionState = .disconnected
    private(set) var gatewayStatus: GatewayStatus?

    let webSocket: WebSocketClient
    let tunnelManager: SSHTunnelManager
    let keychain: KeychainService

    private var host: Host?
    private var reconnectTask: Task<Void, Never>?
    private var eventListenerTask: Task<Void, Never>?

    init() {
        self.webSocket = WebSocketClient()
        self.tunnelManager = SSHTunnelManager()
        self.keychain = KeychainService()
    }

    func connect(to host: Host) async throws { ... }
    func disconnect() async { ... }

    // Private
    private func establishTransport(for host: Host) async throws -> URL { ... }
    private func performHandshake(authToken: String, deviceToken: String?) async throws { ... }
    private func listenForEvents() async { ... }
    private func scheduleReconnect() { ... }
}
```

**Connection flow (`connect`):**
1. Set `connectionState = .connecting`
2. Call `establishTransport(for:)`:
   - `.sshTunnel`: open tunnel, return `ws://127.0.0.1:{localPort}`
   - `.directWebSocket`: return `wss://{host.hostname}:{host.port}`
   - `.tailscale`: return `ws://{host.hostname}:{host.port}`
3. Call `webSocket.connect(to: url)`
4. Retrieve `authToken` from Keychain, `deviceToken` from host config
5. Call `performHandshake(authToken:deviceToken:)` -- sends `connect` message, awaits `hello-ok` event
6. Store returned `deviceToken` if new
7. Set `connectionState = .connected`
8. Start `listenForEvents()` task

**Reconnect logic:**
- On connection loss, enter `reconnecting(attempt: N)` state
- Exponential backoff: `min(pow(2, attempt), 32)` seconds
- Max attempts: 10, then `.error("Connection lost")`
- Cancel reconnect on explicit `disconnect()`

### Step 4: KeychainService

**File: `Services/KeychainService.swift`**

```swift
import Foundation
import Security

struct KeychainService {
    private let service = AppConstants.keychainServiceName

    func save(key: String, value: String, account: String) throws { ... }
    func load(key: String, account: String) throws -> String? { ... }
    func delete(key: String, account: String) throws { ... }
    func saveAuthToken(_ token: String, forHostID: UUID) throws { ... }
    func loadAuthToken(forHostID: UUID) throws -> String? { ... }
    func saveDeviceToken(_ token: String, forHostID: UUID) throws { ... }
    func loadDeviceToken(forHostID: UUID) throws -> String? { ... }
}
```

**Key behaviors:**
- Uses `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate`, `SecItemDelete`
- Service name: `com.openclaw.manager`
- Account format: `{hostID}-authToken`, `{hostID}-deviceToken`
- All values stored as kSecClassGenericPassword
- Errors mapped to typed `KeychainError` enum

### Step 5: RPCClient

**File: `Services/RPCClient.swift`**

```swift
import Foundation

actor RPCClient {
    private let webSocket: WebSocketClient
    private var pendingRequests: [String: CheckedContinuation<AnyCodable, Error>] = [:]
    private var listenerTask: Task<Void, Never>?

    init(webSocket: WebSocketClient) {
        self.webSocket = webSocket
    }

    func call(method: String, params: [String: AnyCodable]? = nil) async throws -> AnyCodable { ... }
    func startListening() { ... }

    // Private
    private func generateID() -> String { UUID().uuidString }
}
```

**Key behaviors:**
- `call(method:params:)` sends `req` message, creates CheckedContinuation, stores in `pendingRequests[id]`
- Listens to WebSocket messages stream; on `res` with matching `id`, resumes continuation
- Timeout: 30s per request via `withTimeout` wrapper
- Events forwarded to separate event handler (not consumed by RPC)

### Step 6: HostConnectionStore

**File: `Services/HostConnectionStore.swift`**

```swift
import Foundation

@Observable
final class HostConnectionStore {
    private var connections: [UUID: ConnectionManager] = [:]

    func manager(for hostID: UUID) -> ConnectionManager {
        if let existing = connections[hostID] { return existing }
        let manager = ConnectionManager()
        connections[hostID] = manager
        return manager
    }

    func disconnect(hostID: UUID) async {
        await connections[hostID]?.disconnect()
        connections.removeValue(forKey: hostID)
    }

    func disconnectAll() async {
        for (_, manager) in connections {
            await manager.disconnect()
        }
        connections.removeAll()
    }
}
```

### Step 7: WSMessage encoding/decoding (expand from Phase 1)

Full JSON encode/decode for all wire protocol message types:
- Outgoing: `connect`, `req` -- custom `encode(to:)` producing flat JSON
- Incoming: `res`, `event` -- custom `init(from:)` dispatching on `type` field
- `AnyCodable` implementation using `JSONSerialization` for dynamic values

## Todo Checklist

- [ ] Implement `WebSocketClient` with URLSessionWebSocketTask
- [ ] Implement AsyncThrowingStream message wrapper
- [ ] Implement `SSHTunnelManager` with Process lifecycle
- [ ] Implement ephemeral port finder (bind + read + close)
- [ ] Implement tunnel readiness probe (TCP connect poll)
- [ ] Implement `ConnectionManager` orchestrating transport + handshake
- [ ] Implement OpenClaw `connect` handshake (send connect, await hello-ok)
- [ ] Implement auto-reconnect with exponential backoff
- [ ] Implement `KeychainService` CRUD wrapper
- [ ] Implement `RPCClient` actor with request/response correlation
- [ ] Implement `HostConnectionStore` for multi-host connection management
- [ ] Expand `WSMessage` encode/decode for full wire protocol
- [ ] Implement `AnyCodable` with JSONSerialization
- [ ] Add unit tests: WSMessage encode/decode, Keychain CRUD, reconnect backoff logic
- [ ] Integration test: connect to mock WebSocket server

## Success Criteria

- WebSocket connects, sends `connect`, receives `hello-ok`
- SSH tunnel spawns, local port forwards traffic, tears down cleanly
- Keychain stores and retrieves tokens without leaking to logs
- Auto-reconnect fires on connection loss with correct backoff timing
- RPC request/response correlation works with concurrent calls
- Multiple hosts can connect simultaneously via HostConnectionStore

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| SSH process hangs on key passphrase prompt | High | Use `-o BatchMode=yes` to fail instead of prompt; document SSH agent requirement |
| URLSessionWebSocketTask drops frames silently | Medium | Implement ping/pong heartbeat every 30s |
| Tunnel port collision | Low | Ephemeral port binding eliminates collision |
| Keychain access denied | Medium | Handle errSecAuthFailed gracefully; prompt user |

## Security Considerations

- Never log auth tokens or device tokens (even at debug level)
- SSH tunnel binds to `127.0.0.1` only (not `0.0.0.0`)
- `-o StrictHostKeyChecking=accept-new` for first-connect TOFU; subsequent connections validate known_hosts
- `-o BatchMode=yes` prevents interactive prompts that could hang the app
- Clear WebSocket message buffers on disconnect
- Keychain items use `kSecAttrAccessibleWhenUnlocked` access control

## Next Steps

Phase 3 adds host CRUD UI, persisting host configs to disk, and connecting the sidebar to ConnectionManager.
