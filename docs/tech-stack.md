# Tech Stack - OpenClaw Manager

**Date:** 2026-02-23 | **Target:** macOS 14+ (Sonoma) | **Distribution:** Direct DMG

## Core

| Layer | Choice | Rationale |
|-------|--------|-----------|
| Language | Swift 5.9+ | Native macOS, modern concurrency |
| UI Framework | SwiftUI | Apple-native, declarative, NavigationSplitView |
| Package Manager | Swift Package Manager | Standard for Swift projects |
| Min Deployment | macOS 14.0 | @Observable, NavigationSplitView maturity |

## Architecture

| Pattern | Choice | Notes |
|---------|--------|-------|
| State | @Observable macro | Replaces ObservableObject boilerplate |
| Navigation | NavigationSplitView | Sidebar + detail, 3-column layout |
| Networking | async/await + Structured Concurrency | Native Swift concurrency |
| Data Flow | Repository → @Observable ViewModel → View | Minimal layers |

## Networking & Connectivity

| Purpose | Library | Notes |
|---------|---------|-------|
| WebSocket | URLSessionWebSocketTask | Native, async/await compatible |
| SSH Tunnels | Process (`/usr/bin/ssh`) | Simplest, uses system SSH, reliable |
| SSH (future) | SwiftNIO SSH | Pure Swift upgrade path |
| JSON | Codable (native) | Built-in, type-safe |
| HTTP (if needed) | URLSession | Native, no dependencies |

## Security & Storage

| Purpose | Choice | Notes |
|---------|--------|-------|
| Credentials | macOS Keychain (Security.framework) | Secure storage for tokens, SSH keys |
| SSH Keys | Read from ~/.ssh/ | System key management |
| App Signing | Developer ID + Notarization | Required for direct DMG distribution |
| Sandbox | Disabled | Non-App Store, needs SSH/filesystem access |

## Connection Methods

1. **SSH Tunnel** - App spawns `ssh -L` process, connects WS through tunnel
2. **Direct WebSocket + TLS** - Direct wss:// connection to exposed port
3. **Tailscale/VPN** - Connect via private network IP (assumes Tailscale installed)

## Dependencies (Minimal)

- **Zero external dependencies** at MVP - use native Apple frameworks
- Add packages only when native solutions prove insufficient
