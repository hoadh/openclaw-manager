---
title: "Phase 5 - Configuration Editor"
status: pending
priority: P1
effort: 8h
---

# Phase 5: Configuration Editor

> **Context:** [plan.md](./plan.md) | **Prev:** [Phase 4](./phase-04-dashboard-monitoring.md) | **Next:** [Phase 6](./phase-06-session-chat.md)

## Overview

Build a visual editor for remote openclaw.json configuration. Fetch current config via RPC, present structured form editors for channels, models, agents, sessions, and access control. Provide raw JSON preview/edit mode. Apply changes via `config.apply` (full replace) or `config.patch` (incremental update).

## Key Insights

- Config is a single JSON document (`openclaw.json`) managed server-side
- Two apply strategies: `config.apply` (atomic full replace) and `config.patch` (merge partial changes)
- Use `config.patch` for individual field edits; `config.apply` for bulk/import operations
- Visual form for common fields; JSON textarea for advanced/unknown fields
- Detect remote changes via `stateVersion` to prevent overwrite conflicts
- Config sections: channels, models, agents, sessions, access control (gateway.auth)

## Requirements

- Fetch and display current configuration from connected gateway
- Visual form editors for: channels, models, agents, session defaults, auth settings
- Raw JSON preview with syntax highlighting (basic)
- Raw JSON edit mode for advanced users
- Apply changes via `config.patch` for field-level edits
- Apply full config via `config.apply` for import/bulk operations
- Detect conflicts (stateVersion mismatch) before apply
- Undo/revert to last-fetched config

## Architecture & Code Structure

```
Views/
├── Config/
│   ├── ConfigEditorView.swift           # Tab-based config editor (visual + JSON)
│   ├── ConfigTabBar.swift               # Tabs: Channels, Models, Agents, Sessions, Auth, JSON
│   ├── ChannelConfigView.swift          # Channel list + add/edit/delete forms
│   ├── ModelConfigView.swift            # Model provider list + settings
│   ├── AgentConfigView.swift            # Agent definitions + parameters
│   ├── SessionConfigView.swift          # Session defaults + policies
│   ├── AuthConfigView.swift             # Auth mode, tokens, access policies
│   ├── RawJSONView.swift                # JSON text editor with preview
│   └── ConfigDiffView.swift             # Shows pending changes before apply

ViewModels/
└── ConfigViewModel.swift                # @Observable, manages config state + apply logic

Models/
├── OpenClawConfig.swift                 # Top-level config model (expanded from Phase 1)
├── ChannelConfig.swift                  # Channel configuration
├── ModelConfig.swift                    # Model provider configuration
├── AgentConfig.swift                    # Agent definition
├── SessionConfig.swift                  # Session defaults
└── AuthConfig.swift                     # Auth settings
```

## Implementation Steps

### Step 1: Config models

**File: `Models/OpenClawConfig.swift`**

```swift
import Foundation

struct OpenClawConfig: Codable {
    var gateway: GatewayConfig?
    var channels: [ChannelConfig]
    var models: [ModelConfig]
    var agents: [AgentConfig]
    var sessions: SessionDefaults?

    // Store raw JSON for fields not modeled
    var rawJSON: [String: AnyCodable]?
}

struct GatewayConfig: Codable {
    var bind: String?
    var port: Int?
    var auth: AuthConfig?
}

struct AuthConfig: Codable {
    var mode: String       // "token", "password", "trusted-proxy"
    var allowedDevices: [String]?
}
```

**File: `Models/ChannelConfig.swift`**

```swift
struct ChannelConfig: Identifiable, Codable {
    var id: String         // channel identifier
    var provider: String   // "whatsapp", "telegram", "discord", etc.
    var name: String
    var enabled: Bool
    var config: [String: AnyCodable]   // provider-specific settings
}
```

**File: `Models/ModelConfig.swift`**

```swift
struct ModelConfig: Identifiable, Codable {
    var id: String
    var provider: String   // "openai", "anthropic", "ollama", etc.
    var model: String      // model name/ID
    var apiKey: String?    // masked in UI
    var baseURL: String?
    var parameters: [String: AnyCodable]?
}
```

**File: `Models/AgentConfig.swift`**

```swift
struct AgentConfig: Identifiable, Codable {
    var id: String
    var name: String
    var model: String      // references ModelConfig.id
    var systemPrompt: String?
    var tools: [String]?
    var maxTokens: Int?
}
```

### Step 2: ConfigViewModel

**File: `ViewModels/ConfigViewModel.swift`**

```swift
import Foundation

@Observable
final class ConfigViewModel {
    var config: OpenClawConfig?
    var originalConfig: OpenClawConfig?     // for diff/revert
    var rawJSON: String = ""
    var selectedTab: ConfigTab = .channels
    var isLoading = false
    var isSaving = false
    var error: String?
    var hasUnsavedChanges: Bool { config != originalConfig }
    var stateVersion: Int?

    private weak var connectionManager: ConnectionManager?

    enum ConfigTab: String, CaseIterable, Identifiable {
        case channels, models, agents, sessions, auth, json
        var id: String { rawValue }
    }

    func attach(to manager: ConnectionManager) { ... }

    func fetchConfig() async {
        guard let rpc = connectionManager?.rpcClient else { return }
        isLoading = true
        do {
            let result = try await rpc.call(method: "gateway.status")
            // Decode config from result; store stateVersion
            config = try decode(result)
            originalConfig = config
            rawJSON = try prettyPrint(config)
            isLoading = false
        } catch {
            self.error = error.localizedDescription
            isLoading = false
        }
    }

    func applyChanges() async {
        guard let rpc = connectionManager?.rpcClient, let config else { return }
        isSaving = true
        do {
            let diff = computeDiff(original: originalConfig, current: config)
            if diff.isFullReplace {
                try await rpc.call(method: "config.apply", params: encode(config))
            } else {
                try await rpc.call(method: "config.patch", params: encode(diff))
            }
            originalConfig = config
            isSaving = false
        } catch {
            self.error = error.localizedDescription
            isSaving = false
        }
    }

    func revert() {
        config = originalConfig
        rawJSON = (try? prettyPrint(originalConfig)) ?? ""
    }

    func applyRawJSON() throws {
        config = try JSONDecoder().decode(OpenClawConfig.self, from: Data(rawJSON.utf8))
    }

    // Channel CRUD
    func addChannel(_ channel: ChannelConfig) { config?.channels.append(channel) }
    func updateChannel(_ channel: ChannelConfig) { ... }
    func deleteChannel(id: String) { config?.channels.removeAll { $0.id == id } }

    // Model CRUD
    func addModel(_ model: ModelConfig) { ... }
    func updateModel(_ model: ModelConfig) { ... }
    func deleteModel(id: String) { ... }

    // Agent CRUD
    func addAgent(_ agent: AgentConfig) { ... }
    func updateAgent(_ agent: AgentConfig) { ... }
    func deleteAgent(id: String) { ... }
}
```

### Step 3: ConfigEditorView

**File: `Views/Config/ConfigEditorView.swift`**

```swift
import SwiftUI

struct ConfigEditorView: View {
    @Environment(AppViewModel.self) private var appViewModel
    @State private var configVM = ConfigViewModel()

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            ConfigTabBar(selectedTab: $configVM.selectedTab)

            Divider()

            // Content
            Group {
                switch configVM.selectedTab {
                case .channels: ChannelConfigView(configVM: configVM)
                case .models:   ModelConfigView(configVM: configVM)
                case .agents:   AgentConfigView(configVM: configVM)
                case .sessions: SessionConfigView(configVM: configVM)
                case .auth:     AuthConfigView(configVM: configVM)
                case .json:     RawJSONView(configVM: configVM)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Action bar
            HStack {
                if configVM.hasUnsavedChanges {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption2)
                    Text("Unsaved changes")
                        .font(.caption)
                }
                Spacer()
                Button("Revert") { configVM.revert() }
                    .disabled(!configVM.hasUnsavedChanges)
                Button("Apply") { Task { await configVM.applyChanges() } }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!configVM.hasUnsavedChanges || configVM.isSaving)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .navigationTitle("Configuration")
        .task {
            if let manager = appViewModel.currentConnectionManager() {
                configVM.attach(to: manager)
                await configVM.fetchConfig()
            }
        }
    }
}
```

### Step 4: ChannelConfigView

**File: `Views/Config/ChannelConfigView.swift`**

```swift
import SwiftUI

struct ChannelConfigView: View {
    @Bindable var configVM: ConfigViewModel
    @State private var selectedChannelID: String?
    @State private var showAddChannel = false

    var body: some View {
        HSplitView {
            // Channel list
            List(configVM.config?.channels ?? [], selection: $selectedChannelID) { channel in
                HStack {
                    Image(systemName: providerIcon(channel.provider))
                    VStack(alignment: .leading) {
                        Text(channel.name)
                        Text(channel.provider)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !channel.enabled {
                        Text("Disabled")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(channel.id)
            }
            .frame(minWidth: 200)
            .toolbar {
                ToolbarItem {
                    Button(action: { showAddChannel = true }) {
                        Label("Add Channel", systemImage: "plus")
                    }
                }
            }

            // Channel detail form
            if let id = selectedChannelID,
               let index = configVM.config?.channels.firstIndex(where: { $0.id == id }) {
                ChannelDetailForm(channel: Binding(
                    get: { configVM.config!.channels[index] },
                    set: { configVM.config!.channels[index] = $0 }
                ))
            } else {
                ContentUnavailableView("Select a channel", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
    }
}
```

### Step 5: RawJSONView

**File: `Views/Config/RawJSONView.swift`**

```swift
import SwiftUI

struct RawJSONView: View {
    @Bindable var configVM: ConfigViewModel
    @State private var isEditing = false
    @State private var parseError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Edit Mode", isOn: $isEditing)
                Spacer()
                if isEditing {
                    Button("Parse & Apply") {
                        do {
                            try configVM.applyRawJSON()
                            parseError = nil
                        } catch {
                            parseError = error.localizedDescription
                        }
                    }
                }
            }
            .padding(.horizontal)

            if let error = parseError {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.caption)
                    .padding(.horizontal)
            }

            // JSON text area
            TextEditor(text: isEditing ? $configVM.rawJSON : .constant(configVM.rawJSON))
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .textBackgroundColor))
                .disabled(!isEditing)
        }
        .padding(.top, 8)
    }
}
```

### Step 6: ModelConfigView, AgentConfigView, SessionConfigView, AuthConfigView

Same master-detail pattern as ChannelConfigView:
- **ModelConfigView:** List models, detail form with provider picker, model name, API key (SecureField), base URL, parameters
- **AgentConfigView:** List agents, detail form with name, model picker (references models), system prompt (TextEditor), tools checkboxes, max tokens
- **SessionConfigView:** Single form for session defaults (timeout, max messages, auto-archive)
- **AuthConfigView:** Auth mode picker, token display (masked), allowed devices list, access policies

### Step 7: ConfigTabBar

```swift
struct ConfigTabBar: View {
    @Binding var selectedTab: ConfigViewModel.ConfigTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ConfigViewModel.ConfigTab.allCases) { tab in
                Button(action: { selectedTab = tab }) {
                    Text(tab.rawValue.capitalized)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .background(selectedTab == tab ? Color.accentColor.opacity(0.15) : .clear)
            }
        }
    }
}
```

## Todo Checklist

- [ ] Define `OpenClawConfig`, `ChannelConfig`, `ModelConfig`, `AgentConfig`, `SessionDefaults`, `AuthConfig` models
- [ ] Implement `ConfigViewModel` with fetch, apply, patch, revert
- [ ] Implement diff computation for config.patch vs config.apply decision
- [ ] Build `ConfigEditorView` with tab bar + action bar
- [ ] Build `ConfigTabBar` component
- [ ] Build `ChannelConfigView` master-detail with CRUD
- [ ] Build channel detail form (provider picker, name, enabled toggle, provider-specific fields)
- [ ] Build `ModelConfigView` master-detail with CRUD
- [ ] Build `AgentConfigView` master-detail with CRUD
- [ ] Build `SessionConfigView` single form
- [ ] Build `AuthConfigView` with mode picker + device list
- [ ] Build `RawJSONView` with toggle between read-only and edit mode
- [ ] Implement Cmd+S shortcut for apply
- [ ] Implement unsaved changes indicator
- [ ] Implement revert to last-fetched config
- [ ] Handle stateVersion conflicts (warn if remote changed since fetch)
- [ ] Test: edit channel -> apply -> verify via re-fetch

## Success Criteria

- Config loads and displays in visual tabs
- Can add/edit/delete channels, models, agents
- Changes apply via `config.patch` successfully
- Raw JSON view shows current config
- Raw JSON edit mode parses and applies
- Unsaved changes indicator works
- Revert restores original config
- Cmd+S triggers apply

## Risk Assessment

| Risk | Impact | Mitigation |
|------|--------|------------|
| Config schema mismatch (server version differs) | High | Use AnyCodable for unknown fields; preserve unmodeled fields on roundtrip |
| Concurrent remote edit overwrite | Medium | Check stateVersion before apply; warn user on mismatch |
| API key exposure in UI | Medium | Use SecureField for API keys; mask in JSON view |
| Large config slows JSON parsing | Low | Async decode; show loading state |

## Security Considerations

- API keys displayed as SecureField (masked by default)
- Raw JSON view masks apiKey fields when in read-only mode
- Apply operations require active authenticated connection
- Config changes are server-validated; invalid configs rejected with error message

## Next Steps

Phase 6 builds session management and chat views.
