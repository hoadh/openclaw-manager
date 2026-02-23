# Project Overview & PDR - OpenClaw Manager

**Product Development Requirements and project vision.**

---

## Project Summary

**OpenClaw Manager** is a native macOS desktop application for unified remote management of OpenClaw gateway instances deployed on VPS servers. Operators connect via secure tunnels (SSH, direct TLS, or Tailscale) to monitor, configure, and interact with gateway instances in real-time.

**Target:** System administrators, DevOps engineers, gateway operators
**Platform:** macOS 14+ (Sonoma)
**MVP Status:** Phases 1-6 complete, Phase 7 (distribution) pending

---

## Problem Statement

Managing OpenClaw gateways across multiple VPS servers requires:
- Multiple SSH connections or browser-based dashboards (fragmented UX)
- Manual credential management per gateway
- No unified monitoring or quick-access interface
- Cumbersome session/channel browsing
- Complex configuration edits via CLI or raw JSON

**Solution:** Centralized native macOS app with sidebar host browser, real-time dashboard, visual config editor, and session chat interface.

---

## Target Users

| User | Use Case | Pain Point |
|------|----------|-----------|
| **Gateway Operator** | Day-to-day monitoring, config tweaks | Juggling SSH + web UIs |
| **DevOps Engineer** | Batch host management, troubleshooting | No unified view of fleet |
| **Security Engineer** | Audit trails, credential management | Passwords scattered across systems |

---

## Functional Requirements

### F1: Host Management
- [x] Add new gateway connection (hostname, port, connection method)
- [x] Edit existing gateway connection (update credentials/settings)
- [x] Delete gateway connection
- [x] Persistent host list across app restarts
- [x] Per-host connection status indicator

### F2: Connection Methods
- [x] SSH Tunnel (user + SSH key path → local port forwarding)
- [x] Direct WebSocket + TLS (hostname + port + auth token)
- [x] Tailscale/VPN (private network IP + port)

### F3: Dashboard & Monitoring
- [x] Real-time gateway status (online/version/pid)
- [x] Connection state display (disconnected/connecting/connected/error)
- [x] Manual status refresh via RPC call
- [x] Event streaming for live updates

### F4: Configuration Editing
- [x] Visual config editor (form-based)
- [x] Raw JSON editor (side-by-side preview)
- [x] Save config changes via RPC
- [x] Validation feedback

### F5: Session & Channel Browsing
- [x] List active sessions
- [x] View channels within session
- [x] Browse chat history
- [ ] Send chat messages (Phase 6b)

### F6: Security & Credentials
- [x] Keychain-based credential storage (auth tokens, device tokens)
- [x] SSH key path configuration
- [x] No credential serialization to disk
- [x] Per-host credential isolation

---

## Non-Functional Requirements

| Category | Requirement | Target |
|----------|-------------|--------|
| **Performance** | Connection establish | < 2s (SSH) / < 1s (direct) |
| | RPC call latency | < 500ms (typical) |
| | UI responsiveness | Main thread never blocked |
| **Reliability** | Auto-reconnect attempts | 10 attempts, exponential backoff |
| | Session persistence | Survive network blips via keepalive |
| **Security** | Credential storage | macOS Keychain, locked when asleep |
| | Transport | TLS or SSH encryption |
| | Code signing | Developer ID + notarization |
| **Maintainability** | Zero external deps (MVP) | Native Swift + system frameworks |
| | Test coverage | Core models + services |
| **Usability** | Keyboard nav | All controls accessible |
| | Accessibility | 4.5:1 contrast, VoiceOver support |

---

## Technical Constraints

| Constraint | Rationale |
|-----------|-----------|
| macOS 14+ (Sonoma) | @Observable macro, NavigationSplitView maturity |
| Swift 5.9+ | Structured concurrency, type inference, modern stdlib |
| SwiftUI only | No AppKit (legacy), native modern UI framework |
| Zero external deps (MVP) | Simplify distribution, reduce attack surface |
| No app sandbox | SSH access, file I/O for SSH keys required |
| Developer ID signing | Required for unsigned distribution |

---

## Scope & Phases

| Phase | Title | Effort | Status | Deliverables |
|-------|-------|--------|--------|--------------|
| 1 | Project Setup | 4h | ✓ Done | Package.swift, Xcode project, app entry point |
| 2 | Connection Layer | 10h | ✓ Done | WebSocket, SSH tunnel, RPC client, handshake |
| 3 | Host Management | 6h | ✓ Done | Host CRUD, HostStore, sidebar list, add/edit/delete sheets |
| 4 | Dashboard & Monitoring | 8h | ✓ Done | Dashboard view, real-time status, RPC calls, event streaming |
| 5 | Configuration Editor | 8h | ✓ Done | Visual config form, JSON editor, save workflow |
| 6 | Session & Chat | 8h | ✓ Done | Session list, channel browser, chat history |
| 7 | Polish & Distribution | 4h | ⏳ Pending | Code signing, notarization, DMG packaging, release notes |

**Total Effort:** 48 hours planned (45 hours completed as of 2026-02-23)

---

## MVP Feature Set (Phases 1-6)

### Included
- Host management (CRUD)
- Connection method selection (SSH/Direct/Tailscale)
- Persistent host storage + Keychain
- Real-time connection state
- Dashboard with gateway status
- Configuration editor (visual + JSON)
- Session/channel browser
- Event streaming + auto-reconnect
- Error handling + user alerts

### Not Included (Phase 7+)
- DMG distribution + code signing
- Notarization workflow
- Batch operations (multi-host actions)
- Advanced filtering/search
- Session recording/playback
- Custom themes

---

## Success Metrics

| Metric | Definition | Target |
|--------|-----------|--------|
| **Usability** | New user can connect to gateway in < 2 min | ✓ Achievable |
| **Reliability** | Connection survives 30min+ without manual intervention | ✓ Auto-reconnect |
| **Performance** | Dashboard updates within 100ms of server change | ✓ Event-driven |
| **Security** | All credentials encrypted at rest | ✓ Keychain |
| **Stability** | Zero crashes after 1 hour continuous use | ✓ Testing |

---

## Current Status (2026-02-23)

### Completed (Phases 1-6)

✓ **Phase 1: Project Setup**
- Swift package configured (5.9+, macOS 14)
- SwiftUI app entry point with window setup (1100x750)
- NavigationSplitView 2-column layout implemented

✓ **Phase 2: Connection Layer**
- WebSocketClient (URLSessionWebSocketTask, callback-based handlers)
- SSHTunnelManager (ssh -L process, auto port selection)
- ConnectionManager (orchestrates transport → handshake → RPC)
- RPCClient (actor-based, request-response matching, event dispatch)
- KeychainService (auth/device token storage)

✓ **Phase 3: Host Management**
- Host model (struct, Codable)
- HostStore with CRUD + persistence
- AddHostSheet (modal form)
- SidebarView (host list, section picker)
- Connection state indicators

✓ **Phase 4: Dashboard & Monitoring**
- DashboardView (gateway status display)
- GatewayStatus model
- fetchGatewayStatus() RPC method
- Event listener (gateway.status.changed)

✓ **Phase 5: Configuration Editor**
- ConfigEditorView (visual form + JSON toggle)
- OpenClawConfig model
- Save/cancel workflow

✓ **Phase 6: Session & Chat**
- SessionListView (session browser)
- Session, Channel, Message models
- Chat UI (bubbles, text input)

### Pending (Phase 7)

⏳ **Phase 7: Polish & Distribution**
- Developer ID code signing setup
- Notarization workflow integration
- DMG packaging
- Release notes + version management
- QA testing on multiple macOS versions

---

## Known Limitations

| Limitation | Impact | Workaround | Future |
|-----------|--------|-----------|--------|
| No batch host operations | Slow for multi-host management | Select host one-by-one | Batch connect/disconnect (Phase 8) |
| SSH key must be unencrypted | Security: passphrases not supported | Use passphrase-less keys | SSH key passphrase support (Phase 8) |
| No custom themes | Limited UI customization | Use system dark mode | Theme engine (Phase 9+) |
| No session recording | No audit trail | Manual log export | Recording/playback (Phase 8) |
| Single active connection | Can't monitor multiple hosts simultaneously | Switch between hosts | Multi-connection UI (Phase 8) |

---

## Dependencies (Zero External)

**Build Time:**
- Swift 5.9 stdlib

**Runtime:**
- Foundation (URLSession, Process, Codable)
- Security (Keychain)
- SwiftUI (UI framework)
- Darwin (sockets for port selection)

**No external package manager dependencies (CocoaPods, SPM packages, etc.)**

---

## Architecture Highlights

### Modular Design
- Services decouple UI from connectivity logic
- @Observable pattern allows UI reactivity without boilerplate
- Actor-based RPC client ensures thread safety

### Security First
- Credentials in Keychain, never serialized
- SSH key paths user-provided, not stored
- TLS or SSH encryption for all transports

### Performance
- Async/await throughout, MainActor isolation
- Event-driven updates (no polling UI)
- Connection pool reuse per-host

---

## Rollout Plan

### Internal Testing (Phase 6 end)
- Functional verification on macOS 14, 15
- SSH tunnel edge cases
- Keychain fallback scenarios

### QA Phase (Phase 7)
- Notarization workflow testing
- DMG installation + first-run
- Security review (credential handling)
- Performance baseline (connection latency)

### Release (Phase 7 end)
- DMG distribution to download site
- Release notes + version history
- User documentation + quick start

---

## Maintenance & Support

### Post-Release (Phase 8+)
- Bug fix releases (as needed)
- macOS compatibility updates (new SDK releases)
- Feature releases (batch ops, themes, recording)

### Versioning
- Semantic versioning: MAJOR.MINOR.PATCH
- MVP launch: v1.0.0
- Next minor: v1.1.0 (batch ops)
- Next major: v2.0.0 (multi-connection UI)

---

## Development Workflow

### Branching Strategy
- `main` → production-ready code
- Feature branches for development
- Pull requests for code review

### Code Review Checklist
- [ ] Follows code standards (see code-standards.md)
- [ ] No hardcoded secrets
- [ ] Error handling complete
- [ ] Unit tests added (if applicable)
- [ ] Documentation updated

### Release Checklist
- [ ] Version bumped in Package.swift
- [ ] Release notes prepared
- [ ] Code signing certificate valid
- [ ] Notarization approved
- [ ] DMG created and tested
- [ ] Git tag created

---

## Questions & Decisions Log

| Date | Question | Decision | Rationale |
|------|----------|----------|-----------|
| 2026-02-23 | SSH or SwiftNIO for Phase 2? | ssh -L (Process) | Simpler, uses system SSH config/keys |
| 2026-02-23 | @Observable or ObservableObject? | @Observable | Less boilerplate, macOS 14+ available |
| 2026-02-23 | 3-column or 2-column split? | 2-column | Host list + detail sufficient for MVP |
| 2026-02-23 | External deps or native? | Native only | Smaller attack surface, easier notarization |

---

## References

- **[README.md](./README.md)** - Quick start and feature overview
- **[system-architecture.md](./system-architecture.md)** - Detailed component design
- **[codebase-summary.md](./codebase-summary.md)** - File-by-file reference
- **[code-standards.md](./code-standards.md)** - Development conventions
- **[project-roadmap.md](./project-roadmap.md)** - Timeline and phases

---

**Last Updated:** 2026-02-23 | **Next Review:** Phase 7 completion (2026-03-02 est.) | **Owner:** Development Team
