---
title: "Phase 6 - Session & Chat Management"
status: pending
priority: P1
effort: 8h
---

# Phase 6: Session & Chat Management

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 5](./phase-05-configuration-editor.md) | **Next:** [Phase 7](./phase-07-polish-distribution.md)

## Overview

Build session list view with filtering/search, session detail with conversation history, send test messages, and real-time session event processing. Also includes approval workflow (accept/deny agent actions).

## Key Insights

- Sessions fetched via `sessions.list` (with filters), detail via `sessions.get(id)`
- Live updates via `session.created`, `session.updated`, `session.deleted` events
- Chat messages are part of session state (returned in `sessions.get`)
- Send test messages via `chat.send` RPC (requires idempotency key)
- Approvals (agent tool calls requiring human approval) shown inline or in separate panel
- `approval.pending` events trigger approval UI; resolve via `approvals.accept`/`approvals.deny`

## Requirements

- List all sessions with channel, status, participant info, timestamps
- Filter sessions by: channel, status (active/archived/all), search text
- Session detail shows full conversation history
- Send test messages from the app
- Real-time updates as new messages arrive in active sessions
- Approval queue: view pending approvals, accept/deny with optional comment
- Delete/archive sessions

## Architecture & Code Structure

```
Views/
├── Sessions/
│   ├── SessionListView.swift            # Session list with search/filter bar
│   ├── SessionRowView.swift             # Single session row (channel, preview, timestamp)
│   ├── SessionDetailView.swift          # Conversation history + send input
│   ├── MessageBubble.swift              # Individual message display
│   ├── SessionFilterBar.swift           # Filter controls (channel, status, search)
│   ├── SendMessageBar.swift             # Text input + send button
│   └── ApprovalBanner.swift             # Inline approval prompt (accept/deny)

ViewModels/
├── SessionListViewModel.swift           # @Observable, session list + filtering
└── SessionDetailViewModel.swift         # @Observable, single session + messages + send
```

## Implementation Steps

### Step 1: SessionListViewModel

**File: `ViewModels/SessionListViewModel.swift`**

```swift
import Foundation

@Observable
final class SessionListViewModel {
    var sessions: [Session] = []
    var filteredSessions: [Session] { applyFilters() }
    var searchText: String = ""
    var filterChannel: String? = nil       // nil = all channels
    var filterStatus: SessionStatusFilter = .active
    var isLoading = false
    var error: String?

    private var eventTask: Task<Void, Never>?
    private weak var connectionManager: ConnectionManager?

    enum SessionStatusFilter: String, CaseIterable {
        case all, active, archived
    }

    func attach(to manager: ConnectionManager) {
        self.connectionManager = manager
        eventTask?.cancel()
        eventTask = Task { await listenForEvents() }
    }

    func fetchSessions() async {
        guard let rpc = connectionManager?.rpcClient else { return }
        isLoading = true
        do {
            let result = try await rpc.call(method: "sessions.list")
            sessions = try decode(result)
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
        }
    }

    func deleteSession(id: String) async {
        guard let rpc = connectionManager?.rpcClient else { return }
        do {
            try await rpc.call(method: "sessions.delete", params: ["id": .string(id)])
            sessions.removeAll { $0.id == id }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func detach() { eventTask?.cancel() }

    // Private
    private func applyFilters() -> [Session] {
        sessions.filter { session in
            let matchesChannel = filterChannel == nil || session.channelID == filterChannel
            let matchesStatus: Bool = {
                switch filterStatus {
                case .all: true
                case .active: session.isActive
                case .archived: !session.isActive
                }
            }()
            let matchesSearch = searchText.isEmpty
                || session.participantName?.localizedCaseInsensitiveContains(searchText) == true
                || session.id.localizedCaseInsensitiveContains(searchText)
            return matchesChannel && matchesStatus && matchesSearch
        }
    }

    private func listenForEvents() async {
        // Handle session.created, session.updated, session.deleted events
    }
}
```

### Step 2: SessionDetailViewModel

**File: `ViewModels/SessionDetailViewModel.swift`**

```swift
import Foundation

@Observable
final class SessionDetailViewModel {
    var session: Session?
    var messages: [Message] = []
    var pendingApprovals: [Approval] = []
    var draftMessage: String = ""
    var isSending = false
    var isLoading = false
    var error: String?

    private var eventTask: Task<Void, Never>?
    private weak var connectionManager: ConnectionManager?

    func attach(to manager: ConnectionManager) { ... }

    func fetchSession(id: String) async {
        guard let rpc = connectionManager?.rpcClient else { return }
        isLoading = true
        do {
            let result = try await rpc.call(method: "sessions.get", params: ["id": .string(id)])
            session = try decode(result)
            messages = session?.messages ?? []
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
        }
    }

    func sendMessage() async {
        guard let rpc = connectionManager?.rpcClient,
              let sessionID = session?.id,
              !draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isSending = true
        let idempotencyKey = UUID().uuidString
        do {
            try await rpc.call(method: "chat.send", params: [
                "sessionId": .string(sessionID),
                "message": .string(draftMessage),
                "idempotencyKey": .string(idempotencyKey)
            ])
            draftMessage = ""
            isSending = false
        } catch {
            self.error = error.localizedDescription
            isSending = false
        }
    }

    func acceptApproval(id: String) async {
        guard let rpc = connectionManager?.rpcClient else { return }
        try? await rpc.call(method: "approvals.accept", params: ["id": .string(id)])
        pendingApprovals.removeAll { $0.id == id }
    }

    func denyApproval(id: String, reason: String? = nil) async {
        guard let rpc = connectionManager?.rpcClient else { return }
        var params: [String: AnyCodable] = ["id": .string(id)]
        if let reason { params["reason"] = .string(reason) }
        try? await rpc.call(method: "approvals.deny", params: params)
        pendingApprovals.removeAll { $0.id == id }
    }

    func detach() { eventTask?.cancel() }

    // Private
    private func listenForEvents() async {
        // Handle session.updated (new messages), approval.pending, agent.progress/completed
    }
}
```

### Step 3: Session model expansion

```swift
struct Session: Identifiable, Codable {
    let id: String
    var channelID: String
    var channelProvider: String?
    var participantName: String?
    var participantID: String?
    var isActive: Bool
    var messages: [Message]?
    var createdAt: Date
    var updatedAt: Date
    var agentID: String?
}

struct Message: Identifiable, Codable {
    let id: String
    var role: MessageRole      // user, assistant, system
    var content: String
    var timestamp: Date
    var metadata: [String: AnyCodable]?
}

enum MessageRole: String, Codable {
    case user, assistant, system
}

struct Approval: Identifiable, Codable {
    let id: String
    var sessionID: String
    var toolName: String
    var description: String
    var createdAt: Date
}
```

### Step 4: SessionListView

**File: `Views/Sessions/SessionListView.swift`**

```swift
import SwiftUI

struct SessionListView: View {
    @Environment(AppViewModel.self) private var appViewModel
    @State private var listVM = SessionListViewModel()
    @State private var selectedSessionID: String?

    var body: some View {
        HSplitView {
            // Session list
            VStack(spacing: 0) {
                SessionFilterBar(
                    searchText: $listVM.searchText,
                    filterStatus: $listVM.filterStatus,
                    filterChannel: $listVM.filterChannel
                )

                List(listVM.filteredSessions, selection: $selectedSessionID) { session in
                    SessionRowView(session: session)
                        .tag(session.id)
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                Task { await listVM.deleteSession(id: session.id) }
                            }
                        }
                }
            }
            .frame(minWidth: 280)

            // Session detail
            if let id = selectedSessionID {
                SessionDetailView(sessionID: id)
            } else {
                ContentUnavailableView("Select a session",
                    systemImage: "bubble.left.and.bubble.right")
            }
        }
        .navigationTitle("Sessions")
        .task {
            if let manager = appViewModel.currentConnectionManager() {
                listVM.attach(to: manager)
                await listVM.fetchSessions()
            }
        }
        .onDisappear { listVM.detach() }
    }
}
```

### Step 5: SessionRowView

**File: `Views/Sessions/SessionRowView.swift`**

```swift
import SwiftUI

struct SessionRowView: View {
    let session: Session

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(session.participantName ?? session.id.prefix(8).description)
                    .font(.headline)
                Spacer()
                Text(session.updatedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Image(systemName: providerIcon(session.channelProvider))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(lastMessagePreview(session))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if session.isActive {
                    Circle().fill(.green).frame(width: 6, height: 6)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func lastMessagePreview(_ session: Session) -> String {
        session.messages?.last?.content.prefix(60).description ?? "No messages"
    }
}
```

### Step 6: SessionDetailView

**File: `Views/Sessions/SessionDetailView.swift`**

```swift
import SwiftUI

struct SessionDetailView: View {
    let sessionID: String
    @Environment(AppViewModel.self) private var appViewModel
    @State private var detailVM = SessionDetailViewModel()

    var body: some View {
        VStack(spacing: 0) {
            // Approval banners
            ForEach(detailVM.pendingApprovals) { approval in
                ApprovalBanner(
                    approval: approval,
                    onAccept: { Task { await detailVM.acceptApproval(id: approval.id) } },
                    onDeny: { Task { await detailVM.denyApproval(id: approval.id) } }
                )
            }

            // Message list
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(detailVM.messages) { message in
                            MessageBubble(message: message)
                                .id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: detailVM.messages.count) { _, _ in
                    if let last = detailVM.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            Divider()

            // Send bar
            SendMessageBar(
                text: $detailVM.draftMessage,
                isSending: detailVM.isSending,
                onSend: { Task { await detailVM.sendMessage() } }
            )
        }
        .task(id: sessionID) {
            if let manager = appViewModel.currentConnectionManager() {
                detailVM.attach(to: manager)
                await detailVM.fetchSession(id: sessionID)
            }
        }
        .onDisappear { detailVM.detach() }
    }
}
```

### Step 7: MessageBubble

**File: `Views/Sessions/MessageBubble.swift`**

```swift
import SwiftUI

struct MessageBubble: View {
    let message: Message

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 2) {
                Text(message.content)
                    .padding(10)
                    .background(backgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(message.role == .user ? .white : .primary)

                Text(message.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if message.role != .user { Spacer(minLength: 60) }
        }
    }

    private var backgroundColor: Color {
        switch message.role {
        case .user: .accentColor
        case .assistant: Color(nsColor: .controlBackgroundColor)
        case .system: .yellow.opacity(0.2)
        }
    }
}
```

### Step 8: SendMessageBar

```swift
struct SendMessageBar: View {
    @Binding var text: String
    let isSending: Bool
    let onSend: () -> Void

    var body: some View {
        HStack {
            TextField("Send a test message...", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if !text.isEmpty { onSend() } }
            Button(action: onSend) {
                if isSending {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            .buttonStyle(.borderless)
        }
        .padding(8)
    }
}
```

### Step 9: ApprovalBanner

```swift
struct ApprovalBanner: View {
    let approval: Approval
    let onAccept: () -> Void
    let onDeny: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.shield")
                .foregroundStyle(.orange)
            VStack(alignment: .leading) {
                Text("Approval Required: \(approval.toolName)")
                    .font(.headline)
                Text(approval.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Deny") { onDeny() }
            Button("Accept") { onAccept() }
                .buttonStyle(.borderedProminent)
        }
        .padding(8)
        .background(.orange.opacity(0.1))
    }
}
```

### Step 10: SessionFilterBar

```swift
struct SessionFilterBar: View {
    @Binding var searchText: String
    @Binding var filterStatus: SessionListViewModel.SessionStatusFilter
    @Binding var filterChannel: String?

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search sessions...", text: $searchText)
                .textFieldStyle(.plain)
            Picker("Status", selection: $filterStatus) {
                ForEach(SessionListViewModel.SessionStatusFilter.allCases, id: \.self) { status in
                    Text(status.rawValue.capitalized).tag(status)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 200)
        }
        .padding(8)
    }
}
```

### Step 11: Helper function

```swift
func providerIcon(_ provider: String?) -> String {
    switch provider?.lowercased() {
    case "whatsapp": "message.fill"
    case "telegram": "paperplane.fill"
    case "discord": "gamecontroller.fill"
    case "slack": "number"
    default: "bubble.left.fill"
    }
}
```

## Todo Checklist

- [ ] Expand `Session`, `Message`, `Approval` models
- [ ] Implement `SessionListViewModel` with fetch + filtering + events
- [ ] Implement `SessionDetailViewModel` with message fetch + send + approvals
- [ ] Build `SessionListView` with HSplitView master-detail
- [ ] Build `SessionRowView` with channel icon, preview, timestamp
- [ ] Build `SessionFilterBar` with search + status picker
- [ ] Build `SessionDetailView` with message list + send bar + approvals
- [ ] Build `MessageBubble` with role-based styling
- [ ] Build `SendMessageBar` with send action + loading state
- [ ] Build `ApprovalBanner` with accept/deny actions
- [ ] Implement idempotency key generation for chat.send
- [ ] Wire session events for live message updates
- [ ] Implement auto-scroll to bottom on new messages
- [ ] Implement session delete via context menu
- [ ] Add `providerIcon()` helper
- [ ] Test: send test message -> appears in conversation
- [ ] Test: filter by channel/status/search text

## Success Criteria

- Session list populates from RPC
- Filtering by channel, status, and search text works
- Session detail shows full conversation history
- Sending test message works (appears in conversation)
- New messages from events appear in real-time
- Approval banner shows for pending approvals; accept/deny works
- Auto-scroll to newest message

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| Large conversation history slow to render | Medium | Use LazyVStack; paginate if >500 messages |
| Duplicate messages from idempotency failure | Low | Deduplicate by message ID in display |
| Approval timeout (user doesn't act) | Low | Show timestamp + auto-dismiss if resolved server-side |
| Session events arrive before list fetch | Low | Buffer events; apply after initial fetch completes |

## Security Considerations

- Test messages are real (not sandboxed) -- warn user in SendMessageBar placeholder text
- Approval actions are irreversible -- confirm deny if destructive tool
- Session data may contain PII -- no logging of message content

## Next Steps

Phase 7 handles polish, packaging, code signing, and distribution.
