import SwiftUI

struct ConfigEditorView: View {
    let host: Host
    @Environment(AppViewModel.self) private var appViewModel

    @State private var configJSON = ""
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
        if appViewModel.connectionState(for: host.id).isConnected {
            VStack(alignment: .leading, spacing: 16) {
                configSection("Channels", icon: "antenna.radiowaves.left.and.right") {
                    Text("Channel configuration will appear here when connected")
                        .foregroundStyle(.secondary)
                }
                configSection("Models", icon: "cpu") {
                    Text("Model configuration will appear here when connected")
                        .foregroundStyle(.secondary)
                }
                configSection("Agents", icon: "person.crop.circle.badge.checkmark") {
                    Text("Agent configuration will appear here when connected")
                        .foregroundStyle(.secondary)
                }
                configSection("Session Settings", icon: "bubble.left.and.bubble.right") {
                    Text("Session settings will appear here when connected")
                        .foregroundStyle(.secondary)
                }
                configSection("Access Control", icon: "lock.shield") {
                    Text("Access control settings will appear here when connected")
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            ContentUnavailableView(
                "Not Connected",
                systemImage: "wifi.slash",
                description: Text("Connect to \(host.name) to edit configuration.")
            )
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
                let data = try JSONSerialization.data(
                    withJSONObject: json.nativeValue,
                    options: [.prettyPrinted, .sortedKeys]
                )
                configJSON = String(data: data, encoding: .utf8) ?? "{}"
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
