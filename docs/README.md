# OpenClaw Manager - macOS Desktop App

**A native macOS application for remotely managing OpenClaw gateway instances on VPS servers.**

## Overview

OpenClaw Manager is a SwiftUI-based desktop application that provides unified remote management and monitoring of OpenClaw gateways. Connect to gateways via SSH tunnels, direct WebSocket+TLS, or Tailscale/VPN networks. Built with zero external dependencies for minimal attack surface and maximum portability.

- **Platform:** macOS 14+ (Sonoma)
- **Language:** Swift 5.9+
- **UI Framework:** SwiftUI (NavigationSplitView 2-column layout)
- **Distribution:** Native DMG with Developer ID signing and notarization

## Features

| Category | Features |
|----------|----------|
| **Connectivity** | SSH tunnel forwarding · Direct WebSocket+TLS · Tailscale/VPN support |
| **Host Management** | Add/edit/delete gateways · Connection method configuration · Per-gateway credentials |
| **Dashboard** | Real-time gateway status · Process metrics · Event stream visualization |
| **Configuration** | Visual config editor · Raw JSON editing · Live preview · Save/cancel workflow |
| **Sessions** | Browse active sessions · View channel metadata · Chat history access |
| **Security** | Keychain credential storage · SSH key path configuration · Device token management |

## Tech Stack

| Layer | Technology | Details |
|-------|-----------|---------|
| **Language** | Swift 5.9+ | Modern concurrency, type safety |
| **UI** | SwiftUI | NavigationSplitView, @Observable, no storyboards |
| **Networking** | URLSessionWebSocketTask | Native async/await, no external deps |
| **SSH** | Process (`/usr/bin/ssh`) | System SSH, uses ~/.ssh/ config/keys |
| **Storage** | Keychain + JSON | Credentials secure, host configs persistent |
| **Concurrency** | async/await | Structured concurrency, MainActor isolation |

## Project Structure

```
OpenClawManager/
├── App/
│   └── OpenClawManagerApp.swift          # Entry point, window setup
├── ViewModels/
│   └── AppViewModel.swift                 # @Observable root state, host selection
├── Views/
│   ├── Shared/                            # Reusable components
│   │   ├── ContentRouterView              # Detail router (dashboard/config/sessions)
│   │   ├── AddHostSheet                   # Host CRUD sheet
│   │   └── StatusBadge                    # Connection state indicator
│   ├── Sidebar/
│   │   └── SidebarView                    # Host list + section picker
│   ├── Dashboard/
│   │   └── DashboardView                  # Gateway status + metrics
│   ├── Config/
│   │   └── ConfigEditorView               # Visual + JSON config editing
│   └── Sessions/
│       └── SessionListView                # Session browser + detail
├── Models/
│   ├── Host.swift                         # Gateway connection config
│   ├── ConnectionMethod.swift             # SSH/Direct/Tailscale enum
│   ├── ConnectionState.swift              # Connection lifecycle states
│   ├── GatewayStatus.swift                # Status payload from gateway
│   ├── WSMessage.swift                    # WebSocket protocol types
│   ├── Session.swift                      # Session metadata
│   ├── Channel.swift                      # Channel metadata
│   ├── Message.swift                      # Chat message payload
│   └── OpenClawConfig.swift               # Gateway config structure
├── Services/
│   ├── AppViewModel                       # Root observable state
│   ├── HostStore.swift                    # Host CRUD + persistence
│   ├── ConnectionManager.swift            # Orchestrates connect methods
│   ├── WebSocketClient.swift              # WS protocol handling
│   ├── SSHTunnelManager.swift             # SSH tunnel lifecycle
│   ├── RPCClient.swift                    # RPC request/response routing
│   └── KeychainService.swift              # Secure credential storage
└── Utilities/
    └── Constants.swift                    # App configuration, timeouts
```

## Development Setup

### Prerequisites
- Xcode 15+
- macOS 14 SDK
- SSH client (included in macOS)

### Build & Run
```bash
cd /Users/alex/Code/openclaw-manager
swift build                                 # Debug build
swift run OpenClawManager                   # Run app

# Or use Xcode
open Package.swift                          # Opens Xcode project
# Cmd+R to run
```

### Project Configuration
```swift
// Package.swift
platforms: [.macOS(.v14)]                  # Min deployment target
targets: ["OpenClawManager", "OpenClawManagerTests"]
// No external dependencies
```

## Architecture Overview

### Connection Flow

```
User selects host → AppViewModel.connect()
  ↓
HostStore.connectHost(hostID)
  ↓
ConnectionManager.connect(to: host)
  ├─→ establishTransport(for: host)  [SSH/Direct/Tailscale]
  │    └─→ SSHTunnelManager.open()  [if SSH tunnel]
  ├─→ WebSocketClient.connect()      [establish WS]
  ├─→ performHandshake()             [send auth, wait hello-ok]
  ├─→ RPCClient setup                [start listening for RPC)
  ├─→ fetchGatewayStatus()           [initial status poll]
  └─→ connectionState = .connected
```

### State Management

- **AppViewModel** - @Observable root, host selection, current section
- **ConnectionManager** - Per-host connection state, gateway status
- **WebSocketClient** - Message dispatch via callback handlers
- **RPCClient** - Pending request tracking, timeout management
- **HostStore** - Host persistence (JSON), connection manager pool

### Message Protocol

**Outgoing:**
- `connect` - OpenClaw handshake with auth
- `req` (RPC) - Method call with ID for response matching

**Incoming:**
- `res` (RPC response) - Matches request ID
- `event` - Broadcast events (e.g., `gateway.status.changed`)

## Key Implementation Details

### SSH Tunnel (SSHTunnelManager)
- Spawns `ssh -L 127.0.0.1:localport:remotehost:remoteport`
- Auto-selects available local port via socket binding
- Supports key-based auth via `~/.ssh/` paths
- Connection wait loop with 10s timeout, 250ms polling

### WebSocket Client (WebSocketClient)
- URLSessionWebSocketTask-based, no dependencies
- Callback-based handler dispatch (not streams) for multi-listener support
- Ping/pong every 30s for keep-alive
- One-shot event wait for handshake, continuous handler for RPC

### RPC Client (RPCClient)
- Actor-based for thread safety
- Request ID → CheckedContinuation mapping
- Per-call 30s timeout with cancellation
- Event handler registry for broadcast events

### Keychain (KeychainService)
- Auth tokens, device tokens stored per-host ID
- `kSecAttrAccessibleWhenUnlocked` for security
- Save overwrites existing items before adding

## Data Persistence

**Hosts:** `~/Library/Application Support/OpenClawManager/hosts.json`
- Serialized Host array via JSONEncoder
- Credentials (tokens) excluded, stored in Keychain only
- Auto-loaded on app startup

**Device ID:** `UserDefaults` key `"deviceId"`
- Generated once per install, persists for replay protection

## Error Handling

| Error | Source | Recovery |
|-------|--------|----------|
| `WSError.connectionFailed` | WS connect/handshake | Display alert, enable retry |
| `SSHTunnelError.timeout` | SSH tunnel setup | Suggest SSH key issues |
| `KeychainError.loadFailed` | Keychain read | Allow re-auth flow |
| `WSError.timeout` | RPC request timeout | Retry with exponential backoff |

Auto-reconnect with exponential backoff (max 32s) up to 10 attempts on disconnect.

## Testing

```bash
swift test                                  # Run all tests
swift test --filter ModelTests              # Specific test suite
```

See `OpenClawManagerTests/ModelTests.swift` for model serialization tests.

## Building for Distribution

1. Update version in Package.swift
2. Build release archive
3. Code sign with Developer ID certificate
4. Submit for notarization
5. Staple ticket, package as DMG

See `docs/project-roadmap.md` (Phase 7) for full details.

## Quick Reference

| Task | Command/File |
|------|--------------|
| Add a host | `AddHostSheet.swift` |
| Connect to host | `ConnectionManager.connect()` |
| Make RPC call | `RPCClient.call(method:, params:)` |
| Handle event | `RPCClient.onEvent()` |
| Store credential | `KeychainService.save*()` |
| Update UI state | Modify `@Observable AppViewModel` |
| Route detail view | `ContentRouterView` (selectedSection) |

## Documentation Map

- **[`codebase-summary.md`](./codebase-summary.md)** - File-by-file overview, data types
- **[`system-architecture.md`](./system-architecture.md)** - Component interactions, security model
- **[`code-standards.md`](./code-standards.md)** - Swift conventions, patterns, organization
- **[`project-overview-pdr.md`](./project-overview-pdr.md)** - PDR, requirements, success metrics
- **[`project-roadmap.md`](./project-roadmap.md)** - Development phases, timeline, known limitations
- **[`tech-stack.md`](./tech-stack.md)** - Detailed tech choices and rationale
- **[`design-guidelines.md`](./design-guidelines.md)** - UI patterns, colors, layout rules

---

**Last Updated:** 2026-02-23 | **Status:** MVP Phase 1-6 Complete | **Target:** macOS 14+
