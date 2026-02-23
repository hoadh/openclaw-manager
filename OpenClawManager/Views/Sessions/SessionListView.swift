import SwiftUI

struct SessionListView: View {
    let host: Host
    @Environment(AppViewModel.self) private var appViewModel

    @State private var sessions: [Session] = []
    @State private var selectedSessionID: String?
    @State private var searchText = ""
    @State private var filterStatus: Session.SessionStatus? = nil

    var filteredSessions: [Session] {
        sessions.filter { session in
            let matchesSearch = searchText.isEmpty ||
                session.userName.localizedCaseInsensitiveContains(searchText) ||
                session.channelName.localizedCaseInsensitiveContains(searchText) ||
                (session.lastMessage?.localizedCaseInsensitiveContains(searchText) ?? false)
            let matchesFilter = filterStatus == nil || session.status == filterStatus
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        HSplitView {
            // Session List
            VStack(spacing: 0) {
                // Search & Filter
                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search sessions...", text: $searchText)
                            .textFieldStyle(.plain)
                    }
                    .padding(8)
                    .background(Color(.controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 6) {
                        FilterChip(label: "All", isSelected: filterStatus == nil) {
                            filterStatus = nil
                        }
                        FilterChip(label: "Active", isSelected: filterStatus == .active) {
                            filterStatus = .active
                        }
                        FilterChip(label: "Ended", isSelected: filterStatus == .ended) {
                            filterStatus = .ended
                        }
                        Spacer()
                    }
                }
                .padding(12)

                Divider()

                // Session List
                List(filteredSessions, selection: $selectedSessionID) { session in
                    SessionRowView(session: session)
                        .tag(session.id)
                }
                .listStyle(.plain)
            }
            .frame(minWidth: 280, maxWidth: 360)

            // Session Detail
            if let sessionID = selectedSessionID,
               let session = sessions.first(where: { $0.id == sessionID }) {
                SessionDetailView(session: session, host: host)
            } else {
                ContentUnavailableView(
                    "No Session Selected",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Select a session to view conversation history.")
                )
            }
        }
        .task { await loadSessions() }
    }

    @State private var loadError: String?

    private func loadSessions() async {
        guard appViewModel.connectionState(for: host.id).isConnected else { return }
        let manager = appViewModel.connectionManager(for: host.id)
        guard let rpc = manager.rpcClient else { return }
        do {
            let result = try await rpc.call(method: "sessions.list")
            if let arr = result?.objectValue?["sessions"]?.arrayValue ?? result?.arrayValue {
                sessions = arr.compactMap { item -> Session? in
                    guard let obj = item.objectValue,
                          let id = obj["id"]?.stringValue else { return nil }
                    return Session(
                        id: id,
                        channelName: obj["channel"]?.stringValue ?? obj["channelName"]?.stringValue ?? "—",
                        userName: obj["user"]?.stringValue ?? obj["userName"]?.stringValue ?? "—",
                        agentName: obj["agent"]?.stringValue ?? obj["agentName"]?.stringValue,
                        status: obj["status"]?.stringValue == "active" ? .active : .ended,
                        lastMessage: obj["lastMessage"]?.stringValue,
                        startedAt: Date(),
                        updatedAt: Date()
                    )
                }
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}

struct SessionRowView: View {
    let session: Session

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(session.id)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Spacer()
                Text(session.updatedAt, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let lastMsg = session.lastMessage {
                Text(lastMsg)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                StatusBadge(
                    status: session.status.rawValue.capitalized,
                    color: session.status == .active ? .blue : .gray
                )
                StatusBadge(status: session.channelName, color: .secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct SessionDetailView: View {
    let session: Session
    let host: Host
    @State private var messages: [ChatMessage] = []
    @State private var newMessage = ""

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading) {
                    Text("Session \(session.id)")
                        .font(.headline)
                    Text("\(session.channelName) · \(session.userName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(
                    status: session.status.rawValue.capitalized,
                    color: session.status == .active ? .blue : .gray
                )
                if session.status == .active {
                    Button("End Session", role: .destructive) {}
                }
            }
            .padding()

            Divider()

            // Messages
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { message in
                        ChatBubbleView(message: message)
                    }
                }
                .padding()
            }

            Divider()

            // Input
            if session.status == .active {
                HStack {
                    TextField("Send a message as operator...", text: $newMessage)
                        .textFieldStyle(.plain)
                        .onSubmit { sendMessage() }
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .disabled(newMessage.isEmpty)
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                }
                .padding(12)
            }
        }
    }

    private func sendMessage() {
        guard !newMessage.isEmpty else { return }
        newMessage = ""
    }
}

struct ChatBubbleView: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.isFromAgent { Spacer(minLength: 60) }

            VStack(alignment: message.isFromAgent ? .trailing : .leading, spacing: 4) {
                Text(message.sender)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(message.content)
                    .padding(10)
                    .background(message.isFromAgent ? Color.blue : Color(.controlBackgroundColor))
                    .foregroundStyle(message.isFromAgent ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(message.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !message.isFromAgent { Spacer(minLength: 60) }
        }
    }
}

struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor : Color(.controlBackgroundColor))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
