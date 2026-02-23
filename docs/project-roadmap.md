# Project Roadmap - OpenClaw Manager

**Development phases, timeline, and future enhancements.**

---

## Phase Status Summary

| Phase | Title | Effort | Status | Completion | Notes |
|-------|-------|--------|--------|-----------|-------|
| 1 | Project Setup | 4h | ✓ Complete | 2026-02-23 | Xcode, app entry point, window config |
| 2 | Connection Layer | 10h | ✓ Complete | 2026-02-23 | WebSocket, SSH tunnel, RPC, handshake |
| 3 | Host Management | 6h | ✓ Complete | 2026-02-23 | Host CRUD, sidebar, persistence |
| 4 | Dashboard & Monitoring | 8h | ✓ Complete | 2026-02-23 | Status display, real-time updates |
| 5 | Configuration Editor | 8h | ✓ Complete | 2026-02-23 | Visual + JSON editors, save workflow |
| 6 | Session & Chat | 8h | ✓ Complete | 2026-02-23 | Session browser, channels, chat UI |
| 7 | Polish & Distribution | 4h | ⏳ In Progress | 2026-03-02 (est.) | Code signing, notarization, DMG, QA |
| 8 | Batch Operations | TBD | ⏹ Pending | TBD | Multi-host connect, disconnect, manage |
| 9 | Advanced Features | TBD | ⏹ Pending | TBD | Recording, custom themes, search |

**Total MVP (1-7): 48h planned, 45h completed**

---

## Current Phase: Phase 7 (Polish & Distribution)

### Overview
Finalize MVP for public distribution with code signing, Apple notarization, and user-facing packaging.

### Deliverables
- [x] Code review & final cleanup
- [ ] Developer ID certificate acquisition
- [ ] Build & code signing setup
- [ ] Notarization workflow integration
- [ ] DMG creation & testing
- [ ] Release notes v1.0.0
- [ ] User quick-start documentation

### Timeline
- **Start:** 2026-02-23
- **Target Completion:** 2026-03-02 (4h effort)
- **Release Date:** 2026-03-05 (est.)

### QA Checklist
- [ ] Test on macOS 14.0 (base target)
- [ ] Test on macOS 15 (latest)
- [ ] SSH tunnel with multiple key types
- [ ] Direct WebSocket + TLS verification
- [ ] Tailscale integration
- [ ] Keychain credential persistence across restart
- [ ] Auto-reconnect after network loss
- [ ] DMG install on clean machine
- [ ] First-run experience
- [ ] Security audit (no credential leaks)

### Blockers
- None known at phase start

---

## Phase 8+: Backlog (Future Enhancements)

### Phase 8A: Batch Operations (Est. 12-16h)

**Goal:** Enable operators to manage multiple hosts in parallel.

**Features:**
- Multi-select host checkboxes in sidebar
- Batch connect/disconnect button
- Batch status view (host matrix: state per host)
- Parallel connection management
- Progress indicator (X/N hosts connected)

**Implementation:**
- Extend AppViewModel to support selectedHostIDs (Set)
- Create BatchConnectionView
- Implement ConnectionManager.connectMultiple()
- Handle partial failures gracefully

**Acceptance Criteria:**
- Connect 5 hosts in < 5s total
- Disconnect all in < 1s
- Show live progress without UI freeze

---

### Phase 8B: SSH Key Passphrase Support (Est. 6-8h)

**Goal:** Support encrypted SSH keys with user-provided passphrases.

**Features:**
- SSH key passphrase prompt on connect
- Cached passphrase per session (don't re-prompt)
- SSH agent integration (optional)
- Keychain passphrase storage option

**Implementation:**
- Modify SSHTunnelManager to handle ssh-add flow
- Interactive prompt via SwiftUI sheet
- PID-based passphrase caching

**Acceptance Criteria:**
- Connect with encrypted key (no prior ssh-add)
- Passphrase cached for session
- Keychain option saves for future restarts

---

### Phase 9: Session Recording & Playback (Est. 16-20h)

**Goal:** Record and replay gateway event streams for debugging and audit.

**Features:**
- Record button on dashboard (REC indicator)
- Event log export (JSON format)
- Playback viewer (timeline scrubber)
- Metrics graph (event count, latency)
- Session archive (per-date)

**Implementation:**
- Event capture middleware in RPCClient
- Local SQLite DB for recordings
- Playback engine (event replay via time-sync)
- Export to JSON/CSV

**Acceptance Criteria:**
- Record 1M+ events without performance degradation
- Replay maintains timing accuracy
- Export file < 100MB for typical 1-hour session

---

### Phase 10: Advanced UI & Theming (Est. 8-12h)

**Goal:** Customizable appearance and advanced filtering.

**Features:**
- Dark/light theme toggle
- Custom accent colors
- Host search/filter bar
- Favorite hosts (star icon)
- Tags for host grouping
- Connection timeout settings

**Implementation:**
- Create AppTheme observable
- Add preference window
- Filter logic in HostStore
- Tag model extension

**Acceptance Criteria:**
- Theme persists across restarts
- Search finds hosts by name/hostname in < 100ms
- Tags enable 10+ hosts/tag organization

---

### Phase 11: Multi-Connection Dashboard (Est. 20-24h)

**Goal:** Monitor multiple gateways simultaneously in one view.

**Features:**
- Tabbed or split-view multi-host dashboard
- Metrics aggregation (CPU, memory, uptime)
- Alert thresholds (e.g., notify if CPU > 80%)
- Comparative status matrix
- Cross-host event timeline

**Implementation:**
- Extend DashboardView to handle multiple active connections
- Create MetricsAggregator service
- Alert manager observable
- Refactor ConnectionManager pooling

**Acceptance Criteria:**
- Show 5 hosts on one screen (60" 4K display)
- Dashboard updates < 50ms per metric
- Alerts fire within 1s of threshold breach

---

### Phase 12: Mobile Companion App (Est. 40-60h, separate project)

**Goal:** iOS/iPadOS companion for remote monitoring and quick actions.

**Features:**
- Read-only gateway status
- Quick-action buttons (restart, diagnostics)
- Push notifications for alerts
- QR code pairing with macOS app

**Implementation:**
- SwiftUI + Swift Concurrency (iOS 15+)
- WireGuard/VPN tunnel for security
- CloudKit sync (optional)

**Acceptance Criteria:**
- Connect to macOS app via network
- Display live metrics
- Execute quick actions with 1s latency

---

### Phase 13: API & Headless Mode (Est. 12-16h)

**Goal:** Expose management API for automation and scripting.

**Features:**
- RESTful API on localhost:port
- OAuth2 authentication
- Webhook support for events
- CLI tool (`openclaw-cli` wrapper)

**Implementation:**
- Vapor web framework (or lightweight server)
- JSON-RPC to REST adapter
- macOS LaunchAgent for background daemon mode

**Acceptance Criteria:**
- API responds in < 100ms
- CLI connects to daemon reliably
- Webhook delivery > 99% success rate

---

## Known Limitations & Workarounds

| Limitation | Impact | Current Workaround | Phase Fix |
|-----------|--------|-------------------|-----------|
| No batch operations | Slow multi-host management | Manual per-host connect | Phase 8A |
| SSH key must be unencrypted | Security (no passphrase) | Use passphrase-less key | Phase 8B |
| Single active connection | Can't monitor >1 host live | Switch between hosts | Phase 11 |
| No session recording | No audit trail | Manual note-taking | Phase 9 |
| No custom themes | Limited UI customization | Use system dark mode | Phase 10 |
| No mobile access | Desktop-only | SSH to gateway manually | Phase 12 |
| No automation API | Scripts must SSH | Manual CLI commands | Phase 13 |

---

## Technical Debt

| Item | Severity | Effort | Notes |
|------|----------|--------|-------|
| Unit test coverage | LOW | 4h | Add tests for RPCClient, HostStore |
| Error logging | MEDIUM | 2h | Add trace logging (debug builds only) |
| UI performance profiling | LOW | 2h | Profile view renders on large host lists |
| Documentation | LOW | 2h | Add more code inline comments |
| Accessibility audit | MEDIUM | 3h | Full VoiceOver + keyboard nav test |

---

## Release Plan

### v1.0.0 (MVP - 2026-03-05 est.)
- Phases 1-7 complete
- Core connectivity (SSH/Direct/Tailscale)
- Host management
- Dashboard, config editor, sessions
- Signed & notarized DMG
- User documentation

### v1.1.0 (Batch Ops - Q2 2026 est.)
- Phase 8A: Batch connect/disconnect
- Multi-select sidebar
- Progress indicators
- Improved error handling for partial failures

### v1.2.0 (SSH Enhancement - Q2 2026 est.)
- Phase 8B: SSH key passphrase support
- Keychain integration
- SSH agent fallback

### v2.0.0 (Major UI Refresh - Q3 2026 est.)
- Phase 9: Session recording & playback
- Phase 10: Custom themes
- Phase 11: Multi-connection dashboard
- Redesigned sidebar + detail layout

### v3.0.0 (Ecosystem - Q4 2026 est.)
- Phase 12: Mobile companion app
- Phase 13: API & headless mode
- Full platform coverage

---

## Resource Allocation

**Development Team:** 1-2 Swift engineers
**QA:** 0.5 FTE (part-time testing)
**Product:** 0.5 FTE (planning, prioritization)

**Capacity:** ~40h/week for 1 engineer, or 80h/week for 2 (shared duties)

---

## Success Metrics by Phase

| Phase | Metric | Target |
|-------|--------|--------|
| 7 | Crash-free hours | > 24h continuous use |
| 7 | Connection reliability | 99%+ success rate |
| 8A | Batch connect latency | < 5s for 10 hosts |
| 9 | Record capacity | 1M+ events/session |
| 10 | Search latency | < 100ms for 100 hosts |
| 11 | Multi-dashboard FPS | > 30fps at 5 hosts |
| 12 | Mobile sync latency | < 2s updates |
| 13 | API response time | < 100ms p95 |

---

## Dependency Monitoring

### External Framework Updates
- Swift language updates (5.9 → 5.10+)
- macOS SDK updates (14 → 15, 16+)
- Xcode updates (15 → 16+)

### Compatibility
- **Min Deployment:** macOS 14 (frozen at v1.0.0)
- **Next Bump:** macOS 15 in v2.0.0
- **Optional:** macOS 16+ features in v3.0.0

### Breaking Changes
- v1.x: Host JSON format stable
- v2.0.0: May require host config migration
- v3.0.0: May drop macOS 14 support

---

## Communication & Updates

### User Communication
- Release notes on website
- In-app update check (v1.2.0+)
- Email newsletter for major releases

### Developer Communication
- GitHub releases
- Changelog per version
- API/SDK documentation updates

### Bug Reporting
- GitHub Issues (priority triage)
- Email support for security issues
- In-app crash reporter (v2.0.0+)

---

## Archive & Historical Notes

### Decisions Made
- **Swift 5.9:** Chosen for @Observable macro (Feb 2026)
- **NavigationSplitView:** 2-column selected over 3-column (Feb 2026)
- **Zero deps:** Process-based SSH over SwiftNIO (Feb 2026)

### Lessons Learned
- (To be filled during execution)

### Retrospectives
- Phase 7 post-mortem (post-release)
- Phase 8A lessons (Q2 2026)
- Annual review (Q4 2026)

---

**Last Updated:** 2026-02-23 | **Next Phase:** Phase 7 (Polish & Distribution) | **Owner:** Development Team
