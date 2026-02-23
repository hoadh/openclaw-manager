# Code Review — OpenClaw Manager macOS App

**Date:** 2026-02-23
**Scope:** Full codebase — `/Users/alex/Code/openclaw-manager/OpenClawManager/`
**Lines reviewed:** ~900 across 25 Swift files
**Focus:** Bugs, memory leaks, thread safety, SwiftUI anti-patterns, security

---

## Overall Assessment

Solid MVP skeleton. Architecture is clean (Services / ViewModels / Views separation, actor-based RPC, Keychain for credentials). The critical issues below are mostly correctness bugs that would cause hangs, crashes, or silent failures at runtime. None are architectural; all are fixable in < 1 day.

---

## Critical Issues

### 1. Handshake stream is never terminated — causes hang on timeout
**File:** `Services/ConnectionManager.swift:124-136`

`performHandshake` creates a new `AsyncThrowingStream` via `webSocket.makeMessageStream()`. It loops until it sees `hello-ok`, then `return`s — but it never calls `continuation.finish()` or cancels the stream. More importantly, `makeMessageStream()` **replaces** `messageContinuation` on the `WebSocketClient`:

```swift
// WebSocketClient.swift:18-25
func makeMessageStream() -> AsyncThrowingStream<WSIncoming, Error> {
    AsyncThrowingStream { continuation in
        self.messageContinuation = continuation  // ← overwrites any existing continuation
        ...
    }
}
```

This means:
- The handshake stream and the `RPCClient`'s listener stream both call `makeMessageStream()`. The second call (in `RPCClient.startListening`) silently replaces the continuation stored on `WebSocketClient`.
- After handshake, the `receiveLoop` in `WebSocketClient` still holds the *first* continuation. All subsequent messages are yielded there. The RPCClient's stream (the second continuation) **receives nothing** because the receive loop still references the old continuation.
- The handshake for loop exits on `hello-ok` but the stream is never terminated. If the server sends more messages during handshake before `hello-ok`, they are consumed and lost.

**Fix options:**
- Use a single shared stream with multiple consumers (e.g. `AsyncStream` with a `PassthroughSubject` pattern), or
- Pass the WebSocket task directly to `RPCClient` and have only one consumer, with handshake handled by registering a one-shot event handler, or
- Simplest: make `WebSocketClient` use `AsyncChannel` (Swift Async Algorithms) with `broadcast`, or internally buffer and multicast via a `Pipe`.

The root design flaw: `WebSocketClient.messageContinuation` is a single slot — it supports only one active stream at a time. `performHandshake` and `RPCClient.startListening` both call `makeMessageStream()` creating two competing streams where only the last-created one receives data.

---

### 2. `RPCClient.call` has a race condition — continuation can be resumed twice
**File:** `Services/RPCClient.swift:42-45, 59-69`

```swift
func call(...) async throws -> JSONValue? {
    ...
    return try await withCheckedThrowingContinuation { continuation in
        Task { await self.registerRequest(id: id, continuation: continuation) }
        // ↑ Task dispatched asynchronously — the registration races with the response
    }
}
```

If the server responds *before* `registerRequest` completes (i.e. before the `Task` runs), `handleMessage` will find no matching `id` in `pendingRequests` and discard the response. The continuation then hangs until the 30-second timeout fires.

Additionally the timeout `Task` inside `registerRequest` is unstructured and not stored, so it cannot be cancelled when the request completes normally. After a successful response the orphaned `Task` sleeps for 30 s then checks `pendingRequests.removeValue(forKey: id)` — which returns `nil` (already removed), so no double-resume occurs. **However**, if the server never responds the continuation is resumed by the timeout, but then if a late response arrives (network jitter), `handleMessage` will call `continuation.resume` on an already-completed continuation → **crash** (checked continuation resumed more than once).

**Fix:** Use `withTaskCancellationHandler` and store pending requests before sending the network message. Store the timeout task reference so it can be cancelled on response.

---

### 3. `close()` blocks the main thread
**File:** `Services/SSHTunnelManager.swift:69-80`

```swift
func close() {
    ...
    process.terminate()
    process.waitUntilExit()   // ← synchronous block, no timeout
    ...
}
```

`waitUntilExit()` is a synchronous blocking call. `SSHTunnelManager` is an `@Observable` class used from `ConnectionManager` which is called from `AppViewModel.disconnect(hostID:)` via a plain unstructured `Task {}` that may execute on the main actor. If SSH is slow to exit this freezes the UI.

`ConnectionManager.disconnect()` calls `tunnelManager.close()` — and `disconnect()` itself is `async`, but `close()` is sync, so the entire task is blocked.

**Fix:** Make `close()` async and use `Process` termination with a timeout + force-kill:
```swift
func close() async {
    process?.terminate()
    // await with timeout, then SIGKILL if still running
}
```

---

## High Priority

### 4. `@Observable` classes mutated from background threads — undefined behaviour
**File:** `Services/WebSocketClient.swift:96-98`, `SSHTunnelManager.swift:53-56`

`WebSocketClient` is `@Observable` but marked `@unchecked Sendable`. Its `state` property is mutated from the receive task (background thread):

```swift
// WebSocketClient.swift — receiveTask (background)
self.state = .error(error.localizedDescription)
self.messageContinuation?.finish(throwing: error)
```

And the ping completion handler:
```swift
self.webSocketTask?.sendPing { error in
    // ← callback on arbitrary thread
    self?.state = .error("Ping failed: ...")
}
```

`SSHTunnelManager` similarly mutates `isRunning` from the termination handler's `Task { @MainActor in ... }` — that part is fine, but `isRunning = true` on line 60 is set on whatever thread `open()` runs on.

`@Observable` is *not* thread-safe. Mutations must happen on `@MainActor` or be protected by a lock. The `@unchecked Sendable` on `WebSocketClient` suppresses the compiler warning but doesn't fix the problem.

**Fix:** Annotate `WebSocketClient` (and `ConnectionManager`, `SSHTunnelManager`) with `@MainActor`, or route all state mutations through `await MainActor.run { }`.

---

### 5. `Host.deviceToken` stored in plain JSON, not Keychain
**File:** `Models/Host.swift:12`, `Services/HostStore.swift:80-87`

`Host.deviceToken` is serialised directly into `hosts.json` in Application Support. Device tokens are authentication credentials and should live in Keychain alongside `authToken`. The hosts.json file has no encryption and is world-readable by other processes with the same user.

(The code in `performHandshake` already saves the device token to Keychain, but the `Host` struct still carries the field and `HostStore` persists it to disk.)

**Fix:** Remove `deviceToken` from `Host`. Always read/write it exclusively via `KeychainService`.

---

### 6. SSH StrictHostKeyChecking=accept-new is a TOFU footgun
**File:** `Services/SSHTunnelManager.swift:35`

```swift
"-o", "StrictHostKeyChecking=accept-new",
```

`accept-new` silently accepts any host the first time but rejects changed keys. For a management tool connecting to production VPS servers this is a meaningful MITM risk on first connect. Should at minimum warn the user when a new host key is accepted, and ideally expose `known_hosts` management in the UI.

---

### 7. Fake "Test Connection" always succeeds
**File:** `Views/Shared/AddHostSheet.swift:161-172`

```swift
private func testConnection() {
    ...
    Task {
        try? await Task.sleep(for: .seconds(1))
        await MainActor.run {
            isTesting = false
            testResult = .success  // ← always success, no real test
        }
    }
}
```

This is a placeholder that silently succeeds. Users will add misconfigured hosts believing they tested successfully. At MVP this should at minimum be disabled or labelled "Coming soon" to avoid misleading users.

---

## Medium Priority

### 8. `makeMessageStream()` strong-captures `self` in `onTermination`
**File:** `Services/WebSocketClient.swift:21-24`

```swift
continuation.onTermination = { @Sendable _ in
    self.messageContinuation = nil   // ← strong capture of self
}
```

`self` is captured strongly here. Combined with the stream holding onto the continuation, this creates a retain cycle: `WebSocketClient → continuation → onTermination closure → WebSocketClient`. Should use `[weak self]`.

---

### 9. Unstructured `Task {}` in `AppViewModel` — errors silently lost
**File:** `ViewModels/AppViewModel.swift:27-36`

```swift
func connect(hostID: UUID) {
    Task {
        do {
            try await hostStore.connectHost(hostID)
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription   // ← no [weak self]
            }
        }
    }
}
```

The `Task` is unstructured and not stored. If the view is dismissed before connection completes, `self` (AppViewModel) is kept alive by the task. This is acceptable for a singleton ViewModel but worth noting. No `[weak self]` in the `MainActor.run` closure means `AppViewModel` is strongly captured.

---

### 10. `scheduleReconnect` races with itself
**File:** `Services/ConnectionManager.swift:168-196`

`scheduleReconnect()` is not `async` and can be called from any context. It cancels the old reconnect task and starts a new one, but if called concurrently (e.g. from two simultaneous disconnect events), both calls read and write `reconnectTask` without synchronisation. `ConnectionManager` is `@Observable` (class), not an actor.

---

### 11. `findAvailablePort` has a TOCTOU race
**File:** `Services/SSHTunnelManager.swift:91-118`

Port is found by binding, then closing the socket, then passing the port to SSH. Between `Darwin.close(socket)` and `ssh -L 127.0.0.1:<port>:...` running, another process can claim the port. Low probability but non-zero, especially on busy dev machines.

**Fix:** Don't close the socket until SSH has started; pass the fd via `ExistingPortForwarding` or accept the small race as acceptable for MVP.

---

## Low Priority

### 12. `hosts.json` directory creation has silent failure
**File:** `Utilities/Constants.swift:19`

```swift
try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
```

Silently swallows errors. If the directory can't be created (permissions, disk full), the app will silently fail to persist hosts. Should log or surface this.

---

### 13. `SidebarView` has duplicate "Add Host" affordances
**File:** `Views/Sidebar/SidebarView.swift:43-57`

Toolbar button and `safeAreaInset` bottom button both trigger `showingAddHost`. The bottom button duplicates the toolbar item without adding value on macOS. Remove one.

---

### 14. `SessionDetailView.sendMessage()` is a no-op stub
**File:** `Views/Sessions/SessionListView.swift:190-193`

```swift
private func sendMessage() {
    guard !newMessage.isEmpty else { return }
    newMessage = ""   // ← clears field but doesn't send anything
}
```

Message is cleared but never sent. Fine for MVP placeholder, but could confuse testers.

---

## Positive Observations

- Keychain usage is correct: delete-then-add pattern avoids duplicate item errors; `kSecAttrAccessibleWhenUnlocked` is the right accessibility level.
- `RPCClient` as a Swift `actor` is the right choice for protecting pending request state.
- `SSHTunnelManager.waitForTunnelReady` polls for port availability rather than using a fixed sleep — good approach.
- `JSONValue` custom Codable implementation correctly handles bool/number ambiguity via `CFBooleanGetTypeID`.
- `WebSocketClient` uses `@unchecked Sendable` intentionally rather than blindly — at least thread safety was considered (even if not fully implemented).
- `BatchMode=yes` in SSH args prevents interactive password prompts from hanging the process — good defensive choice.
- Host data stored in Application Support (not Documents), correct for this use case.

---

## Recommended Actions (priority order)

1. **[Critical]** Fix `WebSocketClient` to support multiple consumers, or restructure so handshake and ongoing RPC listener do not both call `makeMessageStream()`. This is the most likely cause of the app appearing to connect but then being unresponsive to RPC calls.
2. **[Critical]** Fix `RPCClient.call` race: register continuation *before* sending the network message; store and cancel the timeout task when response arrives.
3. **[Critical]** Make `SSHTunnelManager.close()` async (or at minimum dispatch to a background queue) to prevent main thread blocking.
4. **[High]** Add `@MainActor` to `WebSocketClient` and `ConnectionManager`, or protect all `@Observable` property mutations with `MainActor`.
5. **[High]** Remove `deviceToken` from `Host` model and `hosts.json` — Keychain only.
6. **[High]** Replace fake `testConnection()` with a real connectivity probe or disable the button with a "not yet implemented" tooltip.
7. **[Medium]** Add `[weak self]` to `WebSocketClient.makeMessageStream` `onTermination` closure.
8. **[Medium]** Make `ConnectionManager` an actor or add `@MainActor` annotation to eliminate reconnect race.

---

## Metrics

- Files reviewed: 25
- Lines analyzed: ~900
- Critical issues: 3
- High priority: 4
- Medium priority: 4
- Low priority: 3
- No plan file provided — no plan update performed.

---

## Unresolved Questions

- Is `WebSocketClient` intentionally designed as single-consumer? If so, the handshake should be refactored to not consume from the stream.
- Is `Host.deviceToken` intentionally persisted to disk (perhaps as a non-secret session hint)? If so, clarify in a comment.
- What triggers `scheduleReconnect()`? Not called in the reviewed code — is it called externally and intended to be called from multiple places concurrently?
