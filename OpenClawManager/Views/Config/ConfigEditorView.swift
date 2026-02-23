import SwiftUI

struct ConfigEditorView: View {
    let host: Host
    @Environment(AppViewModel.self) private var appViewModel

    @State private var configJSON = ""
    @State private var parsedConfig: [String: Any] = [:]
    @State private var isLoading = false
    @State private var showRawJSON = false
    @State private var hasChanges = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    Text("Configuration")
                        .font(.title)
                        .fontWeight(.bold)
                    Text("— \(host.name)")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Spacer()

                    Toggle("Raw JSON", isOn: $showRawJSON)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Button("Reload") { Task { await loadConfig() } }
                        .disabled(!appViewModel.connectionState(for: host.id).isConnected)

                    Button("Apply Changes") { applyChanges() }
                        .disabled(!hasChanges || !appViewModel.connectionState(for: host.id).isConnected)
                        .buttonStyle(.borderedProminent)
                }

                if let error = errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                        Text(error)
                            .foregroundStyle(.red)
                    }
                    .padding()
                    .background(.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                if showRawJSON {
                    rawJSONEditor
                } else {
                    visualEditor
                }
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await loadConfig() }
    }

    // MARK: - Visual Editor

    @ViewBuilder
    private var visualEditor: some View {
        if appViewModel.connectionState(for: host.id).isConnected && !parsedConfig.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                channelsSection
                agentsSection
                gatewaySection
                pluginsSection
                skillsSection
            }
        } else if appViewModel.connectionState(for: host.id).isConnected {
            ProgressView("Loading configuration...")
        } else {
            ContentUnavailableView(
                "Not Connected",
                systemImage: "wifi.slash",
                description: Text("Connect to \(host.name) to edit configuration.")
            )
        }
    }

    // MARK: - Channels Section

    @ViewBuilder
    private var channelsSection: some View {
        let channels = (parsedConfig["channels"] as? [String: Any]) ?? [:]
        configSection("Channels", icon: "antenna.radiowaves.left.and.right") {
            if channels.isEmpty {
                Text("No channels configured")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(channels.keys.sorted(), id: \.self) { key in
                    let chan = (channels[key] as? [String: Any]) ?? [:]
                    let enabled = chan["enabled"] as? Bool ?? false
                    HStack {
                        Image(systemName: enabled ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(enabled ? .green : .gray)
                        Text(key.capitalized)
                            .fontWeight(.medium)
                        Spacer()
                        if let policy = chan["groupPolicy"] as? String {
                            StatusBadge(status: policy, color: .secondary)
                        }
                        StatusBadge(
                            status: enabled ? "Enabled" : "Disabled",
                            color: enabled ? .green : .gray
                        )
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Agents Section

    @ViewBuilder
    private var agentsSection: some View {
        let agents = (parsedConfig["agents"] as? [String: Any]) ?? [:]
        let agentList = (agents["list"] as? [[String: Any]]) ?? []
        configSection("Agents", icon: "person.crop.circle.badge.checkmark") {
            if agentList.isEmpty {
                Text("No agents configured")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(agentList.indices, id: \.self) { index in
                    let agent = agentList[index]
                    let name = agent["name"] as? String ?? "Unknown"
                    let id = agent["id"] as? String ?? ""
                    let model = agent["model"] as? String ?? ""
                    let shortModel = model.components(separatedBy: "/").last ?? model

                    HStack {
                        Image(systemName: "cpu")
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .fontWeight(.medium)
                            Text(id)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatusBadge(status: shortModel, color: .blue)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Gateway Section

    @ViewBuilder
    private var gatewaySection: some View {
        let gateway = (parsedConfig["gateway"] as? [String: Any]) ?? [:]
        let auth = (gateway["auth"] as? [String: Any]) ?? [:]
        configSection("Gateway", icon: "network") {
            LabeledContent("Port", value: "\(gateway["port"] ?? "—")")
            LabeledContent("Bind", value: "\(gateway["bind"] ?? "—")")
            LabeledContent("Mode", value: "\(gateway["mode"] ?? "—")")
            LabeledContent("Auth Mode", value: "\(auth["mode"] ?? "—")")
        }
    }

    // MARK: - Plugins Section

    @ViewBuilder
    private var pluginsSection: some View {
        let plugins = ((parsedConfig["plugins"] as? [String: Any])?["entries"] as? [String: Any]) ?? [:]
        configSection("Plugins", icon: "puzzlepiece") {
            if plugins.isEmpty {
                Text("No plugins configured")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(plugins.keys.sorted(), id: \.self) { key in
                    let info = (plugins[key] as? [String: Any]) ?? [:]
                    let enabled = info["enabled"] as? Bool ?? false
                    HStack {
                        Image(systemName: enabled ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(enabled ? .green : .gray)
                        Text(key.capitalized)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Skills Section

    @ViewBuilder
    private var skillsSection: some View {
        let skills = ((parsedConfig["skills"] as? [String: Any])?["entries"] as? [String: Any]) ?? [:]
        configSection("Skills", icon: "wand.and.stars") {
            if skills.isEmpty {
                Text("No skills configured")
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(skills.keys.sorted(), id: \.self) { key in
                        let info = (skills[key] as? [String: Any]) ?? [:]
                        let enabled = info["enabled"] as? Bool ?? true
                        HStack {
                            Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(enabled ? .green : .gray)
                            Text(key)
                                .font(.callout)
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func configSection(_ title: String, icon: String, @ViewBuilder content: @escaping () -> some View) -> some View {
        DisclosureGroup {
            content()
                .padding(.vertical, 8)
        } label: {
            Label(title, systemImage: icon)
                .font(.headline)
        }
        .padding()
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
    }

    // MARK: - Raw JSON Editor

    @ViewBuilder
    private var rawJSONEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("openclaw.json")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $configJSON)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 400)
                .padding(8)
                .background(Color(.textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onChange(of: configJSON) { hasChanges = true }
        }
    }

    // MARK: - Actions

    private func loadConfig() async {
        guard appViewModel.connectionState(for: host.id).isConnected else { return }
        isLoading = true
        defer { isLoading = false }

        let manager = appViewModel.connectionManager(for: host.id)
        guard let rpc = manager.rpcClient else { return }
        do {
            let result = try await rpc.call(method: "config.get")
            if let json = result {
                let nativeValue = json.nativeValue
                let data = try JSONSerialization.data(
                    withJSONObject: nativeValue,
                    options: [.prettyPrinted, .sortedKeys]
                )
                configJSON = String(data: data, encoding: .utf8) ?? "{}"

                // Extract the config section for visual editor
                if let topLevel = nativeValue as? [String: Any],
                   let config = topLevel["config"] as? [String: Any] {
                    parsedConfig = config
                } else if let topLevel = nativeValue as? [String: Any] {
                    parsedConfig = topLevel
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyChanges() {
        Task {
            let manager = appViewModel.connectionManager(for: host.id)
            guard let rpc = manager.rpcClient else { return }
            do {
                guard let data = configJSON.data(using: .utf8),
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    errorMessage = "Invalid JSON"
                    return
                }
                let params: [String: JSONValue] = ["config": JSONValue.from(json)]
                _ = try await rpc.call(method: "config.apply", params: params)
                hasChanges = false
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
