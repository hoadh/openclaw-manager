import Foundation

actor RPCClient {
    private let webSocket: WebSocketClient
    private var pendingRequests: [String: PendingRequest] = [:]
    private var eventHandlers: [(WSEvent) -> Void] = []

    private struct PendingRequest {
        let continuation: CheckedContinuation<JSONValue?, Error>
        let timeoutTask: Task<Void, Never>
    }

    init(webSocket: WebSocketClient) {
        self.webSocket = webSocket
    }

    /// Start listening for WebSocket messages via callback
    func startListening() async {
        await webSocket.addMessageHandler { [weak self] message in
            guard let self else { return }
            Task { await self.handleMessage(message) }
        }
    }

    /// Stop listening and cancel pending requests
    func stopListening() {
        cancelAllPending(error: WSError.disconnected)
    }

    /// Make an RPC call and wait for response
    func call(method: String, params: [String: JSONValue]? = nil) async throws -> JSONValue? {
        let id = UUID().uuidString

        // Register continuation BEFORE sending to avoid race
        let result: JSONValue? = try await withCheckedThrowingContinuation { continuation in
            // Create timeout task
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(AppConstants.rpcTimeout))
                guard !Task.isCancelled else { return }
                await self?.timeoutRequest(id: id)
            }

            pendingRequests[id] = PendingRequest(
                continuation: continuation,
                timeoutTask: timeout
            )

            // Send request after registration
            Task { [weak self] in
                do {
                    let request = WSRequestMessage(id: id, method: method, params: params)
                    try await self?.webSocket.send(request)
                } catch {
                    await self?.failRequest(id: id, error: error)
                }
            }
        }

        return result
    }

    /// Register an event handler
    func onEvent(_ handler: @escaping (WSEvent) -> Void) {
        eventHandlers.append(handler)
    }

    /// Clear event handlers
    func clearEventHandlers() {
        eventHandlers.removeAll()
    }

    // MARK: - Private

    private func handleMessage(_ message: WSIncoming) {
        switch message {
        case .response(let response):
            guard let pending = pendingRequests.removeValue(forKey: response.id) else { return }
            pending.timeoutTask.cancel()
            if response.ok {
                pending.continuation.resume(returning: response.payload)
            } else {
                pending.continuation.resume(throwing: WSError.connectionFailed(response.error ?? "Unknown error"))
            }

        case .event(let event):
            for handler in eventHandlers {
                handler(event)
            }

        case .unknown:
            break
        }
    }

    private func timeoutRequest(id: String) {
        guard let pending = pendingRequests.removeValue(forKey: id) else { return }
        pending.continuation.resume(throwing: WSError.timeout)
    }

    private func failRequest(id: String, error: Error) {
        guard let pending = pendingRequests.removeValue(forKey: id) else { return }
        pending.timeoutTask.cancel()
        pending.continuation.resume(throwing: error)
    }

    private func cancelAllPending(error: Error) {
        for (_, pending) in pendingRequests {
            pending.timeoutTask.cancel()
            pending.continuation.resume(throwing: error)
        }
        pendingRequests.removeAll()
    }
}
