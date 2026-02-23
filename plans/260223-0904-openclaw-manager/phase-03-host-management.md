---
title: "Phase 3 - Host Management"
status: pending
priority: P1
effort: 6h
---

# Phase 3: Host Management

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 2](./phase-02-connection-layer.md) | **Next:** [Phase 4](./phase-04-dashboard-monitoring.md)

## Overview

Implement host CRUD (add, edit, delete VPS hosts), persist host configurations to a JSON file, build the sidebar host list with live connection status indicators, and wire host selection to ConnectionManager.

## Key Insights

- Store hosts as JSON file in Application Support (not UserDefaults -- complex nested config)
- Sidebar shows hosts with colored status dot (green=connected, yellow=connecting, red=error, gray=disconnected)
- Add Host sheet: form with name, hostname, connection method, SSH config, auth token
- Edit inline or via sheet; delete with confirmation
- Selecting a host triggers connection; deselecting disconnects (or stays connected in background -- user pref)

## Requirements

- Add/edit/delete host configurations
- Host list persists across app launches
- Connection status indicator per host in sidebar
- Selecting host initiates connection + shows detail view
- Auth token input stored in Keychain (never on disk)
- Validate host form inputs before save

## Architecture & Code Structure

```
Services/
├── HostStore.swift                # JSON file persistence for host configs

Views/
├── Sidebar/
│   ├── SidebarView.swift          # Updated: real host list + status + section picker
│   └── HostRowView.swift          # Single host row with status badge
├── Hosts/
│   ├── AddHostSheet.swift         # Sheet form for new host
│   ├── EditHostSheet.swift        # Sheet form for editing host
│   └── HostFormFields.swift       # Shared form fields (reused in add/edit)

ViewModels/
├── AppViewModel.swift             # Updated: integrates HostStore + HostConnectionStore
└── HostFormViewModel.swift        # @Observable form state + validation
```

## Implementation Steps

### Step 1: HostStore (JSON file persistence)

**File: `Services/HostStore.swift`**

```swift
import Foundation

@Observable
final class HostStore {
    private(set) var hosts: [Host] = []
    private let fileURL: URL

    init() {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first!.appending(path: "OpenClawManager")
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.fileURL = appSupport.appending(path: AppConstants.hostStorageFilename)
        load()
    }

    func add(_ host: Host) { ... }
    func update(_ host: Host) { ... }
    func delete(id: UUID) { ... }

    private func load() { ... }  // JSONDecoder from fileURL
    private func save() { ... }  // JSONEncoder to fileURL
}
```

**Key behaviors:**
- Auto-loads on init; auto-saves on every mutation
- File path: `~/Library/Application Support/OpenClawManager/hosts.json`
- Encode/decode with JSONEncoder/JSONDecoder, `.prettyPrinted` output
- `authToken` excluded from serialization via Host's CodingKeys (stored in Keychain separately)

### Step 2: HostFormViewModel

**File: `ViewModels/HostFormViewModel.swift`**

```swift
import Foundation

@Observable
final class HostFormViewModel {
    var name: String = ""
    var hostname: String = ""
    var port: Int = AppConstants.defaultPort
    var connectionMethod: ConnectionMethod = .sshTunnel
    var sshUser: String = ""
    var sshPort: Int = AppConstants.defaultSSHPort
    var sshKeyPath: String = ""
    var authToken: String = ""

    var isSSH: Bool { connectionMethod == .sshTunnel }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && !hostname.trimmingCharacters(in: .whitespaces).isEmpty
        && port > 0 && port <= 65535
        && (!isSSH || !sshUser.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var validationErrors: [String] { ... }

    func populate(from host: Host, authToken: String?) { ... }
    func toHost(id: UUID = UUID()) -> Host { ... }
}
```

### Step 3: HostFormFields (shared form UI)

**File: `Views/Hosts/HostFormFields.swift`**

```swift
import SwiftUI

struct HostFormFields: View {
    @Bindable var formVM: HostFormViewModel

    var body: some View {
        Form {
            Section("General") {
                TextField("Name", text: $formVM.name)
                TextField("Hostname / IP", text: $formVM.hostname)
                TextField("Port", value: $formVM.port, format: .number)
                Picker("Connection Method", selection: $formVM.connectionMethod) {
                    ForEach(ConnectionMethod.allCases) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
            }

            if formVM.isSSH {
                Section("SSH Configuration") {
                    TextField("SSH User", text: $formVM.sshUser)
                    TextField("SSH Port", value: $formVM.sshPort, format: .number)
                    TextField("SSH Key Path (optional)", text: $formVM.sshKeyPath)
                        .help("Leave empty to use default ~/.ssh keys")
                }
            }

            Section("Authentication") {
                SecureField("Gateway Auth Token", text: $formVM.authToken)
                    .help("OPENCLAW_GATEWAY_TOKEN value from server")
            }
        }
    }
}
```

### Step 4: AddHostSheet

**File: `Views/Hosts/AddHostSheet.swift`**

```swift
import SwiftUI

struct AddHostSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppViewModel.self) private var appViewModel
    @State private var formVM = HostFormViewModel()

    var body: some View {
        VStack(spacing: 0) {
            HostFormFields(formVM: formVM)
                .padding()

            Divider()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add Host") { addHost() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!formVM.isValid)
            }
            .padding()
        }
        .frame(width: 480, height: 420)
    }

    private func addHost() {
        let host = formVM.toHost()
        appViewModel.addHost(host, authToken: formVM.authToken)
        dismiss()
    }
}
```

### Step 5: EditHostSheet

Same structure as AddHostSheet but pre-populates `formVM` from existing host. Calls `appViewModel.updateHost(...)`.

### Step 6: Updated SidebarView

**File: `Views/Sidebar/SidebarView.swift`**

```swift
import SwiftUI

struct SidebarView: View {
    @Environment(AppViewModel.self) private var appViewModel
    @State private var showAddHost = false
    @State private var editingHost: Host?

    var body: some View {
        @Bindable var vm = appViewModel

        List(selection: $vm.selectedHostID) {
            Section("Hosts") {
                ForEach(vm.hosts) { host in
                    HostRowView(
                        host: host,
                        connectionState: vm.connectionState(for: host.id)
                    )
                    .tag(host.id)
                    .contextMenu {
                        Button("Edit...") { editingHost = host }
                        Divider()
                        Button("Delete", role: .destructive) {
                            vm.deleteHost(id: host.id)
                        }
                    }
                }
            }

            if vm.selectedHostID != nil {
                Section("Sections") {
                    ForEach(SidebarSection.allCases) { section in
                        Label(section.rawValue, systemImage: section.systemImage)
                            .tag(section)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        .toolbar {
            ToolbarItem {
                Button(action: { showAddHost = true }) {
                    Label("Add Host", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddHost) {
            AddHostSheet()
        }
        .sheet(item: $editingHost) { host in
            EditHostSheet(host: host)
        }
        .onChange(of: vm.selectedHostID) { _, newID in
            if let id = newID {
                Task { await vm.connectToHost(id: id) }
            }
        }
    }
}
```

### Step 7: HostRowView

**File: `Views/Sidebar/HostRowView.swift`**

```swift
import SwiftUI

struct HostRowView: View {
    let host: Host
    let connectionState: ConnectionState

    var body: some View {
        HStack {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading) {
                Text(host.name)
                    .font(.body)
                Text(host.hostname)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusColor: Color {
        switch connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .yellow
        case .error: .red
        case .disconnected: .gray
        }
    }
}
```

### Step 8: Updated AppViewModel

Integrate HostStore and HostConnectionStore:

```swift
@Observable
final class AppViewModel {
    var selectedHostID: Host.ID?
    var selectedSection: SidebarSection = .dashboard

    let hostStore: HostStore
    let connectionStore: HostConnectionStore

    var hosts: [Host] { hostStore.hosts }
    var selectedHost: Host? { hosts.first { $0.id == selectedHostID } }

    init() {
        self.hostStore = HostStore()
        self.connectionStore = HostConnectionStore()
    }

    func addHost(_ host: Host, authToken: String) {
        hostStore.add(host)
        if !authToken.isEmpty {
            try? KeychainService().saveAuthToken(authToken, forHostID: host.id)
        }
    }

    func updateHost(_ host: Host, authToken: String?) { ... }
    func deleteHost(id: UUID) { ... }

    func connectToHost(id: UUID) async { ... }
    func connectionState(for hostID: UUID) -> ConnectionState { ... }

    func currentConnectionManager() -> ConnectionManager? {
        guard let id = selectedHostID else { return nil }
        return connectionStore.manager(for: id)
    }
}
```

## Todo Checklist

- [ ] Implement `HostStore` with JSON file persistence
- [ ] Create Application Support directory on first launch
- [ ] Implement `HostFormViewModel` with validation
- [ ] Build `HostFormFields` reusable form component
- [ ] Build `AddHostSheet` with Keychain token storage
- [ ] Build `EditHostSheet` pre-populated from existing host
- [ ] Update `SidebarView` with real host list + context menus
- [ ] Build `HostRowView` with status color indicator
- [ ] Wire `AppViewModel` to HostStore + HostConnectionStore
- [ ] Implement `connectToHost()` triggering ConnectionManager
- [ ] Implement `deleteHost()` with disconnect + Keychain cleanup
- [ ] Handle host selection change (connect on select)
- [ ] Add section picker in sidebar (Dashboard/Config/Sessions)
- [ ] Test: add host -> persists across relaunch
- [ ] Test: delete host -> removes from file + Keychain

## Success Criteria

- Can add a host with all fields, see it in sidebar
- Host persists after app restart
- Auth token stored in Keychain, not in hosts.json
- Connection status dot updates in real-time
- Edit/delete work via context menu
- Section picker appears when host is selected

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| hosts.json corruption | Medium | Write atomically; keep backup before write |
| Keychain prompt annoying users | Low | Use `kSecAttrAccessibleWhenUnlocked`; codesigning resolves prompts |
| Sheet dismissal loses unsaved edits | Low | Confirm discard on modified forms |

## Security Considerations

- Auth tokens stored in Keychain only; Host CodingKeys excludes `authToken`
- SecureField for token input (masked)
- Delete host cleans up Keychain entries
- hosts.json readable only by current user (default macOS permissions)

## Next Steps

Phase 4 builds the dashboard showing real-time gateway status, metrics, and live event processing.
