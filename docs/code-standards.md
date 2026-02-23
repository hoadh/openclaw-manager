# Code Standards - OpenClaw Manager

**Swift conventions, SwiftUI patterns, naming rules, and file organization for the project.**

## Swift Language Conventions

### Version & Features
- **Swift Version:** 5.9+
- **Deployment Target:** macOS 14+ (Sonoma)
- **Modern Features:** async/await, structured concurrency, @Observable macro, type inference

### Code Style

| Aspect | Rule | Example |
|--------|------|---------|
| **Indentation** | 4 spaces (never tabs) | `func connect() { ... }` |
| **Line Length** | 100 chars soft limit, 120 hard | Break long chains or params |
| **Braces** | Egyptian (opening on same line) | `if x { }` not `if x\n{` |
| **Semicolons** | Never (Swift is expression-based) | `return value` not `return value;` |
| **Trailing Commas** | Enabled in multi-line collections | `[1,\n 2,\n 3,\n]` |

### Access Control

| Level | Usage |
|-------|-------|
| `public` | Never used (single-target app) |
| `internal` (default) | Within module, most types |
| `fileprivate` | Helpers scoped to single file |
| `private` | Properties/methods within struct/class |

```swift
struct Host {
  // Internal (default) - struct is public
  let id: UUID
  var name: String

  // Private - internal impl
  private func validate() { }
}
```

### Type Annotations

**Explicit where helpful, omit when obvious:**
```swift
// Good: type obvious
let hosts = [Host]()           // Bad: let hosts: [Host] = []

// Good: inference needed
let result: JSONValue = .string("test")
let status: ConnectionState = .connected

// Good: closure params
{ (event: WSEvent) in ... }
```

### Naming Conventions

| Category | Style | Examples |
|----------|-------|----------|
| **Types** | PascalCase | `Host`, `ConnectionManager`, `WebSocketClient` |
| **Variables** | camelCase | `selectedHostID`, `connectionState`, `messageHandlers` |
| **Constants** | camelCase (runtime) or SCREAMING_SNAKE (compile-time) | `AppConstants.defaultPort` |
| **Functions** | camelCase, verb-first | `connect()`, `fetchGatewayStatus()`, `addMessageHandler()` |
| **Enums** | PascalCase (type), camelCase (cases) | `enum ConnectionMethod { case sshTunnel }` |
| **Booleans** | Prefix `is` or `has` or verb | `isConnected`, `hasError`, `canConnect()` |
| **Private Helpers** | `_` prefix rarely (only if shadowing param) | `_findAvailablePort()` |

**Boolean naming:**
```swift
// Good
var isConnected: Bool
var hasError: Bool
func canConnect() -> Bool

// Bad
var connected: Bool
var error: Bool
func checkConnect() -> Bool
```

### Error Handling

**Always provide LocalizedError conformance:**
```swift
enum WSError: LocalizedError {
  case timeout
  case disconnected
  case connectionFailed(String)

  var errorDescription: String? {
    switch self {
    case .timeout: "Request timed out"
    case .disconnected: "Disconnected from server"
    case .connectionFailed(let msg): "Connection failed: \(msg)"
    }
  }
}
```

**Prefer Result or throwing functions:**
```swift
// Good: throws
func connect(to host: Host) async throws

// Good: Result-based
func connectResult(to host: Host) async -> Result<Void, Error>

// Avoid: Bool with error sideband
func connect(to host: Host) async -> Bool // Where does error go?
```

## SwiftUI Patterns

### @Observable for State

**Always use `@Observable` macro (macOS 14+):**
```swift
@MainActor
@Observable
final class AppViewModel {
  var selectedHostID: UUID?
  var connectionState: ConnectionState = .disconnected

  func connect(hostID: UUID) async { ... }
}

// In view:
struct MyView: View {
  @Environment(AppViewModel.self) private var viewModel

  var body: some View {
    Text(viewModel.selectedHostID?.uuidString ?? "None")
      // Automatic subscription to changes
  }
}
```

**Never use ObservableObject:**
```swift
// Bad: verbose, requires @Published, oldish
@MainActor
final class AppViewModel: ObservableObject {
  @Published var selectedHostID: UUID?
}
```

### NavigationSplitView

**Standard 2-column layout (sidebar + detail):**
```swift
NavigationSplitView {
  SidebarView()
} detail: {
  DetailView()
}
.frame(minWidth: 900, minHeight: 600)
```

**Never use NavigationStack for primary nav:**
```swift
// Bad: stack-based nav is for embedded navigation, not main app
NavigationStack {
  ...
}

// Good: NavigationSplitView for primary split UI
NavigationSplitView {
  ...
}
```

### @Environment for Dependency Injection

**Pass observable objects via @Environment:**
```swift
@main
struct OpenClawManagerApp: App {
  @State private var appViewModel = AppViewModel()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(appViewModel)
    }
  }
}

// In any child view:
struct MyView: View {
  @Environment(AppViewModel.self) private var viewModel
  // viewModel now available, auto-updates on changes
}
```

**Never pass via @StateObject in child views:**
```swift
// Bad: creates new instance in child
struct MyView: View {
  @StateObject private var viewModel = AppViewModel()
}

// Good: share via @Environment
struct MyView: View {
  @Environment(AppViewModel.self) private var viewModel
}
```

### Conditional Rendering

**Use `if let` for optionals:**
```swift
if let host = appViewModel.selectedHost {
  HostDetailView(host: host)
} else {
  ContentUnavailableView("Select a host")
}
```

**Use `switch` for enums:**
```swift
switch appViewModel.selectedSection {
case .dashboard:
  DashboardView()
case .configuration:
  ConfigEditorView()
case .sessions:
  SessionListView()
}
```

### Sheets & Dialogs

**Use `.sheet()` modifier:**
```swift
.sheet(isPresented: Binding(
  get: { appViewModel.showingAddHost },
  set: { appViewModel.showingAddHost = $0 }
)) {
  AddHostSheet()
    .environment(appViewModel)
}
```

**Use `.alert()` for errors:**
```swift
.alert("Error", isPresented: Binding(
  get: { appViewModel.errorMessage != nil },
  set: { if !$0 { appViewModel.errorMessage = nil } }
)) {
  Button("OK") { appViewModel.errorMessage = nil }
} message: {
  if let msg = appViewModel.errorMessage {
    Text(msg)
  }
}
```

## File Organization

### Naming Convention

```
{Type}{Feature}.swift
```

| File | Type | Feature | Example |
|------|------|---------|---------|
| Views | View name | Section name | `SidebarView.swift`, `DashboardView.swift` |
| Services | Service class | Domain | `ConnectionManager.swift`, `KeychainService.swift` |
| Models | Struct/Enum name | Domain | `Host.swift`, `ConnectionState.swift` |
| ViewModels | ViewModel class | Feature | `AppViewModel.swift` |

### File Size Target

- **Views:** 200-500 lines (extract reusable components early)
- **Services:** 200-400 lines (use private helpers)
- **Models:** 50-200 lines (simple data + convenience)

### Directory Structure

```
OpenClawManager/
├── App/
│   └── OpenClawManagerApp.swift          # Single file, @main entry
├── ViewModels/
│   └── AppViewModel.swift                # Typically 1-2 files
├── Views/
│   ├── Shared/                           # Reusable components
│   │   ├── AddHostSheet.swift
│   │   ├── StatusBadge.swift
│   │   └── ContentRouterView.swift
│   ├── Sidebar/
│   │   └── SidebarView.swift
│   ├── Dashboard/
│   │   └── DashboardView.swift
│   ├── Config/
│   │   └── ConfigEditorView.swift
│   └── Sessions/
│       └── SessionListView.swift
├── Services/
│   ├── HostStore.swift
│   ├── ConnectionManager.swift
│   ├── WebSocketClient.swift
│   ├── SSHTunnelManager.swift
│   ├── RPCClient.swift
│   └── KeychainService.swift
├── Models/
│   ├── Host.swift
│   ├── ConnectionMethod.swift
│   ├── ConnectionState.swift
│   ├── GatewayStatus.swift
│   ├── WSMessage.swift
│   ├── Session.swift
│   ├── Channel.swift
│   ├── Message.swift
│   └── OpenClawConfig.swift
└── Utilities/
    └── Constants.swift
```

### Import Organization

**Group and sort imports:**
```swift
import Foundation                          // System (alphabetical)
import Security
import SwiftUI

// No blank line between system imports, one blank line before local
```

## Async/Await Patterns

### Actor for Thread Safety

**Use `actor` for concurrent access:**
```swift
actor RPCClient {
  private var pendingRequests: [String: CheckedContinuation<JSONValue?, Error>] = [:]

  func call(method: String) async throws -> JSONValue? {
    // Actor isolation prevents race conditions
  }
}
```

### @MainActor for UI Updates

**Always annotate view-layer classes:**
```swift
@MainActor
@Observable
final class ConnectionManager {
  private(set) var connectionState: ConnectionState = .disconnected

  func connect(to host: Host) async throws {
    connectionState = .connecting  // Safe on main thread
  }
}
```

### Structured Concurrency

**Use Task spawning for background work:**
```swift
func connect(hostID: UUID) {
  Task {
    do {
      try await hostStore.connectHost(hostID)
    } catch {
      self.errorMessage = error.localizedDescription
    }
  }
}
```

**Use Task.detached for non-MainActor work:**
```swift
private func waitForTunnelReady(port: Int) async throws {
  let deadline = Date().addingTimeInterval(10)

  await withCheckedContinuation { continuation in
    Task.detached {  // Non-MainActor background thread
      let p = process
      while p.isRunning && Date() < deadline {
        try? await Task.sleep(for: .milliseconds(100))
      }
      continuation.resume()
    }
  }
}
```

## Testing Conventions

### Test File Structure

```
OpenClawManagerTests/
├── ModelTests.swift                      # Model serialization
├── ServiceTests.swift                    # Service logic (if added)
└── ViewModelTests.swift                  # ViewModel logic (if added)
```

### Test Naming

```swift
class ModelTests: XCTestCase {
  func testHostCodable() {
    // Arrange
    let host = Host(...)

    // Act
    let encoded = try JSONEncoder().encode(host)
    let decoded = try JSONDecoder().decode(Host.self, from: encoded)

    // Assert
    XCTAssertEqual(host, decoded)
  }

  func testConnectionStateEquatable() {
    XCTAssertEqual(
      ConnectionState.connected,
      ConnectionState.connected
    )
  }
}
```

## Documentation Conventions

### Function Documentation

**Use standard documentation format:**
```swift
/// Connects to a gateway via the configured method.
///
/// Establishes SSH tunnel (if needed), performs WebSocket handshake,
/// and starts RPC listener. Updates connectionState and gatewayStatus
/// on success. Throws error on failure.
///
/// - Parameter host: The host to connect to
/// - Throws: WSError on connection failure
func connect(to host: Host) async throws
```

### Inline Comments

**Explain "why," not "what":**
```swift
// Good: why
// Register continuation BEFORE sending to avoid race
pendingRequests[id] = PendingRequest(...)

// Bad: what (code already shows this)
// Register pending request
pendingRequests[id] = PendingRequest(...)
```

## Codable Implementation

### Explicit CodingKeys Only When Needed

```swift
// Good: default naming matches property names
struct Host: Codable {
  let id: UUID
  var name: String
  // Encode/decode as-is
}

// Only if API uses different field names:
struct GatewayStatus: Codable {
  let isOnline: Bool
  let version: String?

  enum CodingKeys: String, CodingKey {
    case isOnline = "ok"      // API sends "ok", we map to isOnline
    case version
  }
}
```

### Date Handling

**Use ISO8601DateFormatter for timestamp fields:**
```swift
struct Message: Codable {
  let timestamp: Date

  enum CodingKeys: String, CodingKey {
    case timestamp
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let timeStr = try container.decode(String.self, forKey: .timestamp)
    self.timestamp = ISO8601DateFormatter().date(from: timeStr) ?? Date()
  }
}
```

## Performance Guidelines

| Aspect | Do | Don't |
|--------|----|----|
| **MainActor** | Update @Observable on MainActor | Block MainActor with sync I/O |
| **Memory** | Reuse ConnectionManager pool | Create new ConnectionManager per connect |
| **Closures** | Capture [weak self] in handlers | Strong self in long-lived closures |
| **Tasks** | Cancel on teardown | Leave tasks dangling |
| **Strings** | Use String interpolation | NSString (legacy) |
| **Collections** | Use native Array/Dict | NSArray/NSDictionary |

## Security Review Checklist

- [ ] No hardcoded secrets (use Keychain or env)
- [ ] All network connections use TLS (wss:// or SSH)
- [ ] User credentials never logged or printed
- [ ] Keychain items use appropriate accessibility flags
- [ ] SSH command line args properly quoted (no injection)
- [ ] Error messages don't leak sensitive details

---

**Last Updated:** 2026-02-23 | **Version:** 1.0
