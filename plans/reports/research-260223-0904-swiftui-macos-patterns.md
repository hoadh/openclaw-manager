# SwiftUI macOS Dashboard Patterns Research
**Date:** Feb 23, 2026 | **Focus:** macOS 14+ Sonoma | **Status:** Final

---

## 1. Architecture Patterns

**MVVM Status in 2025:** Traditional MVVM debate ongoing—community split between classic ViewModels vs. lightweight patterns.

**Recommended Approach:**
- Use `@Observable` macro (replaces ObservableObject) with Repository/Service layers
- Modern structure: NetworkService → Repository → `@Observable` ViewModel → View
- Implement ViewModels only at root views where state management provides real benefits
- Avoid ViewModels for pure display views (Text, Image)
- Consider Composable Architecture (TCA) for large dashboard apps with complex state

**State Management:** @Observable + Swift macros replace verbose Combine/ObservableObject boilerplate. Bind with `@Bindable`.

---

## 2. Real-Time Data Patterns

**WebSocket Integration:**
- Use native `URLSessionWebSocketTask` (iOS 13+, macOS 10.15+) or wrap with [swift-websocket](https://github.com/wvteijlingen/swift-websocket) for async/await ergonomics
- Convert `URLSessionWebSocketTask.receive()` to `AsyncThrowingStream` for `for await` iteration
- Wrap connection logic in @Observable class, expose message streams for View binding

**Live Updates:**
- Event-driven: Use `@Observable` state changes + `onReceive` or direct binding
- **Avoid:** TimelineView for event streams; prefer Observation framework
- Pattern: `@Observable` class manages WebSocket → publishes updates → View redraws reactively

**Example Arch:**
```
WebSocketManager (@Observable)
  ↓ (manages connection/messages)
  ↓ (publishes state changes)
View (subscribes to state)
```

---

## 3. Multi-Window Support

**Scene Types (macOS-specific):**

| Type | Use Case | Behavior |
|------|----------|----------|
| `WindowGroup` | Multiple independent windows, same layout | Each window owns state |
| `DocumentGroup` | File-centric apps (document management) | Native file picker + save/open |
| `Window` | Single fixed window | Literal single-window panel |
| `UtilityWindow` | Floating inspector/tool palettes | Lightweight, stays-on-top |

**Programmatic Control:**
- `@Environment(\.openWindow)` action: present windows from code
- Data-driven WindowGroup: one window per model value (prevents duplicates)
- State isolation: each window maintains independent state

**For Dashboard:** Use `WindowGroup` for detachable detail windows; main window (sidebar+content) drives app state.

---

## 4. Sidebar + Detail Navigation

**NavigationSplitView (Current Standard):**
- Three-column: sidebar | content | detail
- Selection-based binding: `@State var selection: ID?`
- Layout control: `NavigationSplitViewVisibility` enum (.all, .doubleColumn, .detailOnly)

**Implementations:**
1. **NavigationSplitView(sidebar:content:detail:)** – explicit three-column
2. **Selection binding + tag** – list items tagged, detail renders based on selection
3. **Toggle sidebar visibility** programmatically via `@Environment(\.toggleSidebar)`

**Best for Management Apps:**
```swift
NavigationSplitView {
  List(items, selection: $selectedID) { item in
    NavigationLink(value: item.id) { Label(item.name, systemImage: item.icon) }
  }
} detail: {
  if let id = selectedID, let item = items.first(where: { $0.id == id }) {
    DetailView(item: item)
  }
}
```

---

## 5. Recommended Swift Packages

| Package | Purpose | Notes |
|---------|---------|-------|
| [swift-websocket](https://github.com/wvteijlingen/swift-websocket) | WebSocket async/await wrapper | Wraps URLSessionWebSocketTask elegantly |
| [NWWebSocket](https://github.com/pusher/NWWebSocket) | Network framework WebSocket | Lower-level, more control |
| [Alamofire](https://github.com/Alamofire/Alamofire) + async extensions | HTTP client | Mature, though more geared to iOS |
| SSH: [SSH2.swift](https://github.com/tuist/SSH2.swift) or libssh2 binding | SSH connections | Limited first-party options; consider libssh2 C bindings |
| [Codable](native) | JSON parsing | Built-in; combine with async decoding |
| Vapor WebSocket (server-side) | WebSocket testing | Not for client apps directly |

**SSH Status:** No battle-tested pure-Swift SSH clients in 2025. Options: libssh2 C binding, Citrix libraries, or Paramiko-like alternatives.

---

## 6. Swift Concurrency Patterns

**Network Operations:**
- Mark all async functions with `async` keyword
- Use `await` to pause until result (no completion handlers)
- Deprecate callbacks/delegates for networking

**Structured Concurrency Best Practices:**
1. **Task creation:** Use `Task { await doWork() }` for immediate execution
2. **Concurrent batching:** `withThrowingTaskGroup(maxConcurrency: N) { group in ... }`
3. **Cancellation:** Check `Task.isCancelled` in loops; call `.cancel()` to abort
4. **Error propagation:** Thrown errors propagate naturally up scope

**For Dashboard Real-Time:**
```swift
@Observable
class DataFeed {
  var data: [Item] = []

  func startPolling() {
    Task {
      for await message in socketManager.messages {
        self.data = parse(message)  // Auto-updates bound views
      }
    }
  }
}
```

**Deployment:** Async/await available back to macOS 10.15 (Xcode 13.2+).

---

## Key Takeaways

1. **Replace MVVM boilerplate** with @Observable + minimal ViewModels (root only)
2. **WebSocket:** Use URLSessionWebSocketTask or swift-websocket wrapper; convert to AsyncSequence
3. **Multi-window:** DocumentGroup for docs, WindowGroup for detail windows
4. **Navigation:** NavigationSplitView with selection binding for sidebar+detail
5. **Networking:** async/await everywhere; structured concurrency with TaskGroup for batching
6. **No battle-tested pure-Swift SSH**—plan C binding or third-party integration

---

## Unresolved Questions

- SSH client best practice for Swift macOS (C binding maturity, error handling)?
- Recommended JSON parsing beyond Codable for highly dynamic nested streams?
- Performance implications of @Observable with high-frequency WebSocket updates (>10/sec)?

---

## Sources

- [Introducing MVVM into SwiftUI](https://www.hackingwithswift.com/books/ios-swiftui/introducing-mvvm-into-your-swiftui-project)
- [SwiftUI 2025: Forget MVVM](https://dimillian.medium.com/swiftui-in-2025-forget-mvvm-262ff2bbd2ed)
- [Real-time with WebSockets and Swift Concurrency](https://medium.com/@thomsmed/real-time-with-websockets-and-swift-concurrency-8b44a8808d0d)
- [URLSessionWebSocketTask Documentation](https://developer.apple.com/documentation/foundation/urlsessionwebsockettask)
- [Bringing Multiple Windows to SwiftUI](https://developer.apple.com/documentation/swiftui/bringing-multiple-windows-to-your-swiftui-app)
- [WWDC 2022: Multiple Windows](https://developer.apple.com/videos/play/wwdc2022/10061/)
- [Mastering NavigationSplitView](https://swiftwithmajid.com/2022/10/18/mastering-navigationsplitview-in-swiftui/)
- [Swift Concurrency Best Practices](https://www.zen8labs.com/insights/mobile-application/best-practices-for-mastering-concurrency-in-swift-with-async-await/)
- [Apple Swift Concurrency Documentation](https://developer.apple.com/documentation/swift/concurrency)
- [swift-websocket GitHub](https://github.com/wvteijlingen/swift-websocket)
- [NWWebSocket GitHub](https://github.com/pusher/NWWebSocket)
