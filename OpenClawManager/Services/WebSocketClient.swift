import Foundation

/// WebSocket client using URLSessionWebSocketTask.
/// Uses callback-based message dispatch (not single-consumer stream) to support
/// multiple listeners (handshake + RPCClient) simultaneously.
@MainActor
@Observable
final class WebSocketClient {
    private(set) var state: ConnectionState = .disconnected

    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var messageHandlers: [(WSIncoming) -> Void] = []

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Register a message handler. Returns a removal token.
    func addMessageHandler(_ handler: @escaping (WSIncoming) -> Void) -> Int {
        let id = messageHandlers.count
        messageHandlers.append(handler)
        return id
    }

    /// Remove all message handlers
    func clearMessageHandlers() {
        messageHandlers.removeAll()
    }

    /// Connect to WebSocket URL
    func connect(to url: URL) async throws {
        state = .connecting

        var request = URLRequest(url: url)
        request.timeoutInterval = 10

        let task = session.webSocketTask(with: request)
        self.webSocketTask = task
        task.resume()

        state = .connected
        startReceiveLoop()
        startPingLoop()
    }

    /// Send an encodable message
    func send(_ message: any Encodable) async throws {
        guard let task = webSocketTask else {
            throw WSError.disconnected
        }
        let string = try WSMessageParser.encode(message)
        try await task.send(.string(string))
    }

    /// Wait for a specific event (one-shot). Used by handshake.
    func waitForEvent(named eventName: String, timeout: TimeInterval = 10) async throws -> WSEvent {
        try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            let handlerID = addMessageHandler { message in
                guard !resumed else { return }
                if case .event(let event) = message, event.event == eventName {
                    resumed = true
                    continuation.resume(returning: event)
                }
            }

            Task {
                try? await Task.sleep(for: .seconds(timeout))
                if !resumed {
                    resumed = true
                    continuation.resume(throwing: WSError.timeout)
                }
            }
        }
    }

    /// Disconnect
    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        messageHandlers.removeAll()
        state = .disconnected
    }

    // MARK: - Private

    private func startReceiveLoop() {
        receiveTask = Task { [weak self] in
            guard let self, let task = self.webSocketTask else { return }
            do {
                while !Task.isCancelled {
                    let message = try await task.receive()
                    await self.dispatchMessage(message)
                }
            } catch {
                if !Task.isCancelled {
                    await MainActor.run {
                        self.state = .error(error.localizedDescription)
                    }
                }
            }
        }
    }

    private func dispatchMessage(_ message: URLSessionWebSocketTask.Message) {
        let text: String?
        switch message {
        case .string(let s): text = s
        case .data(let d): text = String(data: d, encoding: .utf8)
        @unknown default: text = nil
        }

        guard let text, let parsed = WSMessageParser.parse(text) else { return }
        for handler in messageHandlers {
            handler(parsed)
        }
    }

    private func startPingLoop() {
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(AppConstants.pingInterval))
                guard !Task.isCancelled else { break }
                self?.webSocketTask?.sendPing { error in
                    if let error, !Task.isCancelled {
                        Task { @MainActor in
                            self?.state = .error("Ping failed: \(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }
}
