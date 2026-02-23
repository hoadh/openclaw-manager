import SwiftUI

struct AddHostSheet: View {
    @Environment(AppViewModel.self) private var appViewModel
    @Environment(\.dismiss) private var dismiss

    var editingHost: Host?

    @State private var name = ""
    @State private var hostname = ""
    @State private var port = String(AppConstants.defaultPort)
    @State private var connectionMethod: ConnectionMethod = .sshTunnel
    @State private var sshUser = ""
    @State private var sshPort = String(AppConstants.defaultSSHPort)
    @State private var sshKeyPath = "~/.ssh/id_ed25519"
    @State private var useTLS = false
    @State private var authToken = ""

    var isEditing: Bool { editingHost != nil }

    var body: some View {
        VStack(spacing: 0) {
            Text(isEditing ? "Edit Host" : "Add New Host")
                .font(.title2)
                .fontWeight(.semibold)
                .padding(.top, 20)
                .padding(.bottom, 16)

            Form {
                Section {
                    TextField("Display Name", text: $name, prompt: Text("e.g., Production VPS"))
                    TextField("Hostname / IP", text: $hostname, prompt: Text("e.g., 165.22.15.42"))
                }

                Section("Connection Method") {
                    Picker("Method", selection: $connectionMethod) {
                        ForEach(ConnectionMethod.allCases) { method in
                            Label(method.rawValue, systemImage: method.systemImage)
                                .tag(method)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    TextField("OpenClaw Port", text: $port, prompt: Text("\(AppConstants.defaultPort)"))

                    if connectionMethod != .sshTunnel {
                        Toggle("Use TLS (wss://)", isOn: $useTLS)
                    }

                    if connectionMethod == .sshTunnel {
                        TextField("SSH Username", text: $sshUser, prompt: Text("root"))
                        TextField("SSH Port", text: $sshPort, prompt: Text("\(AppConstants.defaultSSHPort)"))
                        HStack {
                            TextField("SSH Key Path", text: $sshKeyPath, prompt: Text("~/.ssh/id_ed25519"))
                            Button("Browse...") { browseForKey() }
                        }
                        Text("Uses system SSH agent if no key specified")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Authentication") {
                    SecureField("Gateway Auth Token", text: $authToken, prompt: Text("OPENCLAW_GATEWAY_TOKEN"))
                    Text("Stored securely in macOS Keychain")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            // Footer buttons
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(isEditing ? "Save" : "Add Host") { saveHost() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || hostname.isEmpty)
            }
            .padding()
        }
        .frame(width: 480, height: connectionMethod == .sshTunnel ? 520 : 380)
        .onAppear { populateFromEditing() }
    }

    private func populateFromEditing() {
        guard let host = editingHost else { return }
        name = host.name
        hostname = host.hostname
        port = String(host.port)
        connectionMethod = host.connectionMethod
        useTLS = host.useTLS
        sshUser = host.sshUser ?? ""
        sshPort = String(host.sshPort ?? AppConstants.defaultSSHPort)
        sshKeyPath = host.sshKeyPath ?? ""
        authToken = KeychainService().loadAuthToken(forHostID: host.id) ?? ""
    }

    private func saveHost() {
        let portInt = Int(port) ?? AppConstants.defaultPort
        let sshPortInt = Int(sshPort) ?? AppConstants.defaultSSHPort

        let host = Host(
            id: editingHost?.id ?? UUID(),
            name: name,
            hostname: hostname,
            port: portInt,
            connectionMethod: connectionMethod,
            useTLS: connectionMethod == .sshTunnel ? false : useTLS,
            sshUser: connectionMethod == .sshTunnel ? sshUser : nil,
            sshPort: connectionMethod == .sshTunnel ? sshPortInt : nil,
            sshKeyPath: connectionMethod == .sshTunnel ? sshKeyPath : nil
        )

        if !authToken.isEmpty {
            do {
                try KeychainService().saveAuthToken(authToken, forHostID: host.id)
            } catch {
                print("[Keychain] Failed to save auth token: \(error)")
            }
        }

        if isEditing {
            appViewModel.hostStore.updateHost(host)
        } else {
            appViewModel.hostStore.addHost(host)
        }

        dismiss()
    }

    private func browseForKey() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url {
            sshKeyPath = url.path
        }
    }
}
