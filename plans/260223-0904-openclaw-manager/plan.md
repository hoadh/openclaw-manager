---
title: "OpenClaw Manager macOS App"
description: "SwiftUI desktop app for remotely managing OpenClaw gateway instances on VPS servers"
status: pending
priority: P1
effort: 48h
branch: main
tags: [macos, swiftui, websocket, ssh, desktop-app]
created: 2026-02-23
---

# OpenClaw Manager - Implementation Plan

macOS native desktop app (SwiftUI, Swift 5.9+, macOS 14+) for remotely managing OpenClaw gateway instances. Connects via SSH tunnel, direct WebSocket+TLS, or Tailscale/VPN. Zero external dependencies at MVP.

## Architecture

NavigationSplitView 2-column layout: sidebar lists hosts, detail shows context-dependent content (dashboard, config editor, sessions). Each host owns a `WebSocketClient` managed by a `ConnectionManager`. SSH tunnels spawned via `Process`. Credentials in Keychain. State via `@Observable`. All networking async/await.

```
App Entry (OpenClawManagerApp)
├── NavigationSplitView
│   ├── Sidebar: HostListView (host CRUD + status indicators)
│   └── Detail: ContentRouter
│       ├── DashboardView (gateway status, metrics)
│       ├── ConfigEditorView (visual + JSON config editing)
│       └── SessionListView → SessionDetailView (chat history)
├── Services
│   ├── WebSocketClient (URLSessionWebSocketTask, async streams)
│   ├── SSHTunnelManager (Process-based ssh -L)
│   ├── ConnectionManager (orchestrates connect methods)
│   └── KeychainService (Security.framework wrapper)
└── Models (Host, GatewayStatus, Session, Channel, Config, etc.)
```

## Phases

| # | Phase | Effort | Status | File |
|---|-------|--------|--------|------|
| 1 | Project Setup | 4h | Pending | [phase-01-project-setup.md](./phase-01-project-setup.md) |
| 2 | Connection Layer | 10h | Pending | [phase-02-connection-layer.md](./phase-02-connection-layer.md) |
| 3 | Host Management | 6h | Pending | [phase-03-host-management.md](./phase-03-host-management.md) |
| 4 | Dashboard & Monitoring | 8h | Pending | [phase-04-dashboard-monitoring.md](./phase-04-dashboard-monitoring.md) |
| 5 | Configuration Editor | 8h | Pending | [phase-05-configuration-editor.md](./phase-05-configuration-editor.md) |
| 6 | Session & Chat | 8h | Pending | [phase-06-session-chat.md](./phase-06-session-chat.md) |
| 7 | Polish & Distribution | 4h | Pending | [phase-07-polish-distribution.md](./phase-07-polish-distribution.md) |

## Key Decisions

- **Process-based SSH** over SwiftNIO SSH: simpler, uses system SSH config/keys, adequate for MVP
- **@Observable** over ObservableObject: less boilerplate, macOS 14+ requirement met
- **NavigationSplitView 2-column** over 3-column: simpler, host list + detail sufficient
- **JSON file storage** for host configs over UserDefaults: easier to debug, supports complex nested data
- **Zero deps at MVP**: URLSessionWebSocketTask, Security.framework, Process -- all native
