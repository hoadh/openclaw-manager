import Foundation

@MainActor
@Observable
final class ConnectionManager {
    private(set) var connectionState: ConnectionState = .disconnected
    private(set) var gatewayStatus: GatewayStatus?
    private(set) var channels: [Channel] = []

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
            // Pre-load keychain values BEFORE connecting WebSocket.
            // macOS may show security prompts for unsigned binaries which block
            // for seconds — doing this before the nonce timer starts.
            print("[Connect] 1/7 Pre-loading credentials...")
            let authToken = keychain.loadAuthToken(forHostID: host.id)
            let deviceToken = keychain.loadDeviceToken(forHostID: host.id)
            // Force device key initialization (triggers keychain access)
            _ = DeviceKeyManager.deviceId
            _ = DeviceKeyManager.publicKeyBase64URL
            print("[Connect] 2/7 Credentials ready. Establishing transport...")

            let url = try await establishTransport(for: host)
            print("[Connect] 3/7 Transport ready: \(url). Connecting WebSocket...")
            try await webSocket.connect(to: url)
            print("[Connect] 4/7 WebSocket connected. Starting handshake...")

            // Perform OpenClaw handshake (before RPC listener starts)
            try await performHandshake(host: host, authToken: authToken, deviceToken: deviceToken)
            print("[Connect] 5/7 Handshake complete. Setting up RPC...")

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

            print("[Connect] 6/7 RPC ready.")
            print("[Connect] 7/7 Connected successfully!")
            connectionState = .connected

        } catch {
            print("[Connect] FAILED: \(error)")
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
        channels = []
        host = nil
    }


    // MARK: - Private

    private func establishTransport(for host: Host) async throws -> URL {
        let scheme = host.useTLS ? "wss" : "ws"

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
            // SSH tunnel is always local plain TCP
            return URL(string: "ws://127.0.0.1:\(localPort)")!

        case .directWebSocket, .tailscale:
            return URL(string: "\(scheme)://\(host.hostname):\(host.port)")!
        }
    }

    // OpenClaw protocol constants
    private static let clientId = "openclaw-macos"
    private static let clientMode = "ui"
    private static let operatorScopes = ["operator.admin", "operator.approvals", "operator.pairing"]

    private func performHandshake(host: Host, authToken: String?, deviceToken: String?) async throws {
        // 1. Wait for server challenge (nonce)
        let challenge = try await webSocket.waitForEvent(named: "connect.challenge")
        guard let challengePayload = challenge.payload?.objectValue,
              let nonce = challengePayload["nonce"]?.stringValue else {
            throw WSError.handshakeFailed("No nonce in server challenge")
        }

        // 2. Build connect request — all keychain values pre-loaded, no blocking calls
        let requestId = UUID().uuidString
        let signedAt = Int(Date().timeIntervalSince1970 * 1000)

        print("[Handshake] nonce: \(nonce.prefix(8))..., authToken present: \(authToken != nil), deviceToken present: \(deviceToken != nil)")

        let signature = try DeviceKeyManager.signConnect(
            nonce: nonce,
            clientId: Self.clientId,
            clientMode: Self.clientMode,
            role: "operator",
            scopes: Self.operatorScopes,
            token: authToken,
            signedAt: signedAt
        )

        var authObj: [String: JSONValue] = [:]
        if let token = authToken { authObj["token"] = .string(token) }

        var deviceObj: [String: JSONValue] = [
            "id": .string(DeviceKeyManager.deviceId),
            "publicKey": .string(DeviceKeyManager.publicKeyBase64URL),
            "signature": .string(signature),
            "signedAt": .number(Double(signedAt)),
            "nonce": .string(nonce)
        ]
        // Note: deviceToken is not sent in connect — it's only received from the server

        let params: [String: JSONValue] = [
            "minProtocol": .number(3),
            "maxProtocol": .number(3),
            "client": .object([
                "id": .string(Self.clientId),
                "version": .string("1.0.0"),
                "platform": .string("macos"),
                "mode": .string(Self.clientMode)
            ]),
            "role": .string("operator"),
            "scopes": .array(Self.operatorScopes.map { .string($0) }),
            "auth": .object(authObj),
            "device": .object(deviceObj)
        ]

        let msg = WSRequestMessage(id: requestId, method: "connect", params: params)
        try await webSocket.send(msg)

        // 3. Wait for response (type: "res" with hello-ok payload)
        let response = try await webSocket.waitForResponse(id: requestId)
        print("[Handshake] response ok: \(response.ok), error: \(response.error ?? "nil")")

        guard response.ok else {
            // Extract error details from response
            let serverError = response.error
                ?? response.payload?.objectValue?["error"]?.stringValue
                ?? response.payload?.objectValue?["message"]?.stringValue
                ?? "Authentication failed"
            throw WSError.handshakeFailed(serverError)
        }

        // 4. Extract server info from hello-ok response
        if let resPayload = response.payload?.objectValue {
            let server = resPayload["server"]?.objectValue
            gatewayStatus = GatewayStatus(
                isOnline: true,
                version: server?["version"]?.stringValue,
                host: server?["host"]?.stringValue,
                connId: server?["connId"]?.stringValue
            )

            // Store device token if returned
            if let auth = resPayload["auth"]?.objectValue,
               let newToken = auth["deviceToken"]?.stringValue {
                try? keychain.saveDeviceToken(newToken, forHostID: host.id)
            }
        }
    }

    private func handleEvent(_ event: WSEvent) {
        switch event.event {
        case "health":
            if let obj = event.payload?.objectValue {
                let ts = obj["ts"]?.intValue.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                gatewayStatus?.isOnline = obj["ok"]?.boolValue ?? true
                gatewayStatus?.healthOk = obj["ok"]?.boolValue
                gatewayStatus?.healthTs = ts

                // Parse channel status from health payload
                if let chans = obj["channels"]?.objectValue {
                    channels = chans.map { (key, value) in
                        let info = value.objectValue ?? [:]
                        return Channel(
                            id: key,
                            name: key.capitalized,
                            enabled: info["configured"]?.boolValue ?? false,
                            running: info["running"]?.boolValue ?? false,
                            configured: info["configured"]?.boolValue ?? false
                        )
                    }.sorted { $0.id < $1.id }
                }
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
