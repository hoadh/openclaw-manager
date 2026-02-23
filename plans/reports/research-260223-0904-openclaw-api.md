# OpenClaw WebSocket API Research Report

**Date**: 2026-02-23 | **Status**: Complete

## Executive Summary

OpenClaw Gateway exposes a unified WebSocket API serving CLI, web UI, macOS app, iOS/Android nodes, and headless agents. All clients connect to `127.0.0.1:18789` (configurable bind), negotiate protocol version, authenticate with device tokens, and exchange JSON messages over text frames.

---

## 1. WebSocket Wire Protocol

### Message Types

**Three frame types:**

| Type | Structure | Direction | Purpose |
|------|-----------|-----------|---------|
| `connect` | `{type:"connect", params:{auth, device, role, scopes}}` | Client→Server | Initial handshake |
| `req` | `{type:"req", id, method, params}` | Client→Server | RPC call |
| `res` | `{type:"res", id, ok, payload\|error}` | Server→Client | RPC response |
| `event` | `{type:"event", event, payload, seq?, stateVersion?}` | Server→Client | State push/broadcast |

### Handshake Flow

1. Client sends `connect` with device identity, auth token/password, role (`operator`/`node`), and requested scopes
2. Server validates credentials; rejects if OPENCLAW_GATEWAY_TOKEN/password mismatch
3. Server responds with protocol version + device token (persisted for future sessions)
4. Bidirectional request/response/event exchange begins

### Protocol Versioning

Clients send `minProtocol` + `maxProtocol`; server rejects version mismatches. Enables backward-compatible upgrades.

---

## 2. RPC Methods

Available across all authenticated scopes:

- `gateway.status` – Health/readiness
- `config.apply` – Patch system config atomically
- `config.patch` – Incremental config updates
- `channels.list`, `channels.create`, `channels.delete` – Channel lifecycle
- `sessions.list`, `sessions.get`, `sessions.delete` – Session management
- `chat.send` – Send message (requires idempotency key for retry safety)
- `agent.invoke` – Run agent (requires idempotency key)
- `nodes.list`, `nodes.get` – Node registry/capabilities
- `models.list` – Available LLM models
- `approvals.list`, `approvals.accept`, `approvals.deny` – Workflow gates

*Full method list in codebase TypeBox schemas.*

---

## 3. Authentication & Device Pairing

### Token-Based Auth (Recommended)

- **Setup**: `gateway.auth.mode: "token"` + generate via `openclaw doctor --generate-gateway-token`
- **Flow**: Client sends token in `connect.params.auth.token`
- **Validation**: Server rejects if mismatch; default is fail-closed
- **Device Token**: After successful pairing, server issues device-scoped token in `hello-ok.auth.deviceToken` (persisted by client for future connects)

### Alternative Auth Modes

- **Password auth**: `gateway.auth.mode: "password"` via `OPENCLAW_GATEWAY_PASSWORD` env var
- **Trusted proxy**: For reverse proxies passing identity headers (`tailscale-user-login`)
- **Local auto-approval**: Loopback/same-tailnet connections auto-approve without explicit pairing

### Environment Variables

- `OPENCLAW_GATEWAY_TOKEN` – Enforced for all WS connections when set
- `OPENCLAW_GATEWAY_PASSWORD` – Alternative to token auth

---

## 4. Server-Push Events

Events broadcast state changes with optional sequencing:

| Event | Trigger | Payload |
|-------|---------|---------|
| `hello-ok` | Connection established | Protocol version, device token |
| `gateway.status.changed` | Health state change | Status object |
| `session.created`, `session.updated`, `session.deleted` | Session lifecycle | Session data |
| `channel.created`, `channel.updated`, `channel.deleted` | Channel lifecycle | Channel data |
| `node.discovered`, `node.lost` | Node registry change | Node identity + capabilities |
| `approval.pending` | Workflow gate triggered | Approval request details |
| `agent.progress`, `agent.completed` | Agent execution | Progress/result payload |

Optional `seq` + `stateVersion` fields enable client-side conflict resolution.

---

## 5. Session & Channel Management

### Sessions

- `sessions.list(filters)` – Query by scope/status/channel
- `sessions.get(id)` – Retrieve full session state
- `sessions.delete(id)` – Terminate session
- Session contains: ID, channel, participants, message history, agent state

### Channels

- `channels.list()` – Enumerate provider connections (WhatsApp, Telegram, etc.)
- `channels.create(provider, config)` – Provision new channel
- `channels.delete(id)` – Remove channel + sessions
- Channel contains: provider type, auth state, rate limits, capabilities

---

## 6. Client Interaction Model (Dashboard/CLI/Apps)

All clients follow identical handshake + request/response pattern:

1. **CLI** (`openclaw health`, `openclaw send`): Connect with `operator` role, execute method, await response
2. **macOS/Web UI**: Connect with `operator.read` + `operator.write` scopes, stream events for live UI updates
3. **iOS/Android Nodes**: Connect with `node` role, push capability claims (camera, microphone, screen), receive forwarded events
4. **Headless Agents**: Connect with `agent` role, declare LLM endpoints, listen for `agent.invoke` calls

All enforce scope-based RBAC server-side.

---

## 7. Transport & Binding

- **Default endpoint**: `ws://127.0.0.1:18789`
- **Configurable bind**: `gateway.bind` (LAN/tailnet exposure)
- **Remote access**: SSH tunnel (`ssh -N -L 18789:127.0.0.1:18789 user@host`), Tailscale Serve, or VPN
- **TLS support**: Optional certificate pinning via Bonjour TXT records (unauthenticated—UX only)

---

## 8. Discovery Mechanisms

1. **Bonjour/mDNS** (`_openclaw-gw._tcp`) – LAN convenience; metadata includes hostname, ports, optional fingerprints
2. **Tailnet MagicDNS** – Cross-network via Tailscale stable IPs
3. **Manual/SSH** – Universal fallback

---

## 9. Node Capabilities & Hardware Access

Nodes declare claims at handshake:

```json
{
  "capabilities": ["camera", "microphone", "screen", "gps"],
  "commands": ["take_screenshot", "record_audio"]
}
```

Server enforces allowlists server-side; unclaimed hardware access is rejected.

---

## 10. Idempotency & Retry Safety

Methods modifying state (`send`, `agent.invoke`) require idempotency keys. Enables safe retry without duplicates.

---

## Key Implementation Notes

- **Fail-closed security**: No auth configured → connection refused
- **Device token persistence**: Clients must store + reuse for performance
- **Scope enforcement**: RBAC applied server-side on all methods
- **Credential rotation**: Requires Gateway restart + client config update
- **Stateless auth**: Token validation doesn't depend on prior state

---

## Sources

- [Gateway Protocol - OpenClaw](https://docs.openclaw.ai/gateway/protocol)
- [Gateway Security - OpenClaw](https://docs.openclaw.ai/gateway/security)
- [Gateway Architecture - OpenClaw](https://docs.openclaw.ai/concepts/architecture)
- [Discovery and Transports - OpenClaw](https://docs.openclaw.ai/gateway/discovery)
- [Remote Access - OpenClaw](https://docs.openclaw.ai/gateway/remote)

---

## Unresolved Questions

1. **Full RPC method catalog**: Exact signatures/parameters for all methods beyond basic CRUD (requires schema reference)
2. **Event sequencing semantics**: Precise guarantees for `seq`/`stateVersion` conflict resolution
3. **Rate limiting**: Method-specific quotas or connection-level throttling
4. **Persistence layer**: How sessions/approvals are durably stored
5. **Bridge protocol interaction**: How Gateway connects to external messaging platforms (WhatsApp, Telegram)
6. **Agent capability negotiation**: Full agent registration + capability discovery flow
