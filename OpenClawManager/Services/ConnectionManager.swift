import Foundation

@MainActor
@Observable
final class ConnectionManager {
    private(set) var connectionState: ConnectionState = .disconnected
    private(set) var gatewayStatus: GatewayStatus?

    let webSocket = WebSocketClient()
    let tunnelManager = SSHTunnelManager()
    let keychain = KeychainService()
    private(set) var rpcClient: RPCClient?

    private var host: Host?
    private var reconnectTask: Task<Void, Never>?

    /// Connect to host using configured method
    func connect(to host: Host) async throws {
        self.host = host
        connectionState = .connecting

        do {
            let url = try await establishTransport(for: host)
            try await webSocket.connect(to: url)

            // Perform OpenClaw handshake (before RPC listener starts)
            try await performHandshake(host: host)

            // Setup RPC client after handshake
            let rpc = RPCClient(webSocket: webSocket)
            self.rpcClient = rpc
            await rpc.startListening()

            // Register event handler for live updates
            await rpc.onEvent { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleEvent(event)
                }
            }

            try await fetchGatewayStatus()
            connectionState = .connected

        } catch {
            connectionState = .error(error.localizedDescription)
            throw error
        }
    }

    /// Disconnect from host
    func disconnect() async {
        reconnectTask?.cancel()
        reconnectTask = nil

        await rpcClient?.stopListening()
        await rpcClient?.clearEventHandlers()
        rpcClient = nil

        webSocket.disconnect()
        await tunnelManager.close()

        connectionState = .disconnected
        gatewayStatus = nil
        host = nil
    }

    /// Fetch gateway status via RPC
    func fetchGatewayStatus() async throws {
        guard let rpc = rpcClient else { return }
        let result = try await rpc.call(method: "gateway.status")
        if let obj = result?.objectValue {
            gatewayStatus = GatewayStatus(
                isOnline: obj["ok"]?.boolValue ?? true,
                version: obj["version"]?.stringValue,
                pid: obj["pid"]?.intValue,
                memoryMB: nil,
                startedAt: nil
            )
        }
    }

    // MARK: - Private

    private func establishTransport(for host: Host) async throws -> URL {
        switch host.connectionMethod {
        case .sshTunnel:
            guard let user = host.sshUser, !user.isEmpty else {
                throw WSError.connectionFailed("SSH user is required")
            }
            let localPort = try await tunnelManager.open(
                user: user,
                host: host.hostname,
                sshPort: host.sshPort ?? AppConstants.defaultSSHPort,
                remotePort: host.port,
                keyPath: host.sshKeyPath
            )
            return URL(string: "ws://127.0.0.1:\(localPort)")!

        case .directWebSocket:
            return URL(string: "wss://\(host.hostname):\(host.port)")!

        case .tailscale:
            return URL(string: "ws://\(host.hostname):\(host.port)")!
        }
    }

    private func performHandshake(host: Host) async throws {
        let authToken = keychain.loadAuthToken(forHostID: host.id)
        let deviceToken = keychain.loadDeviceToken(forHostID: host.id)

        let connectMsg = WSConnectMessage(params: .init(
            auth: .init(token: authToken, deviceToken: deviceToken),
            device: DeviceInfo.current,
            role: "operator",
            scopes: ["operator.read", "operator.write"]
        ))

        try await webSocket.send(connectMsg)

        // Use one-shot event wait instead of consuming a stream
        let event = try await webSocket.waitForEvent(named: "hello-ok")

        // Store device token if returned
        if let payload = event.payload?.objectValue,
           let auth = payload["auth"]?.objectValue,
           let newToken = auth["deviceToken"]?.stringValue {
            try? keychain.saveDeviceToken(newToken, forHostID: host.id)
        }
    }

    private func handleEvent(_ event: WSEvent) {
        switch event.event {
        case "gateway.status.changed":
            if let obj = event.payload?.objectValue {
                gatewayStatus = GatewayStatus(
                    isOnline: obj["ok"]?.boolValue ?? false,
                    version: obj["version"]?.stringValue,
                    pid: obj["pid"]?.intValue,
                    memoryMB: nil,
                    startedAt: nil
                )
            }
        default:
            break
        }
    }

    /// Auto-reconnect with exponential backoff
    func scheduleReconnect() {
        guard let host else { return }
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            for attempt in 1...AppConstants.reconnectMaxAttempts {
                guard !Task.isCancelled else { return }

                self?.connectionState = .reconnecting(attempt: attempt)

                let delay = min(pow(2.0, Double(attempt)), AppConstants.reconnectMaxDelay)
                try? await Task.sleep(for: .seconds(delay))

                guard !Task.isCancelled else { return }

                do {
                    try await self?.connect(to: host)
                    return
                } catch {
                    continue
                }
            }

            self?.connectionState = .error("Connection lost after \(AppConstants.reconnectMaxAttempts) attempts")
        }
    }
}
