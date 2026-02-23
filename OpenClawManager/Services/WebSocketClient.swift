import Foundation
import Network

/// WebSocket client using NWConnection (raw TCP) with manual HTTP upgrade.
/// Accepts HTTP/1.0 and HTTP/1.1 upgrade responses (URLSessionWebSocketTask rejects HTTP/1.0).
/// Uses callback-based message dispatch to support multiple listeners simultaneously.
@MainActor
@Observable
final class WebSocketClient {
    private(set) var state: ConnectionState = .disconnected

    private var connection: NWConnection?
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var messageHandlers: [(WSIncoming) -> Void] = []
    private var buffer = Data()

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

    /// Connect to WebSocket URL (ws:// or wss://)
    func connect(to url: URL) async throws {
        state = .connecting

        let host = url.host ?? "localhost"
        let useTLS = url.scheme == "wss"
        let port = UInt16(url.port ?? (useTLS ? 443 : 80))

        let params = useTLS ? NWParameters.tls : NWParameters.tcp
        let conn = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(integerLiteral: port),
            using: params
        )
        self.connection = conn

        // Wait for TCP connection
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            conn.stateUpdateHandler = { newState in
                guard !resumed else { return }
                switch newState {
                case .ready:
                    resumed = true
                    cont.resume()
                case .failed(let error):
                    resumed = true
                    cont.resume(throwing: error)
                case .cancelled:
                    resumed = true
                    cont.resume(throwing: WSError.disconnected)
                default:
                    break
                }
            }
            conn.start(queue: .main)
        }

        // Perform WebSocket HTTP upgrade handshake
        try await performUpgrade(url: url)

        state = .connected
        startReceiveLoop()
        startPingLoop()
    }

    /// Send an encodable message as a text frame
    func send(_ message: any Encodable) async throws {
        let string = try WSMessageParser.encode(message)
        print("[WebSocket] Sending: \(string)")
        let frame = encodeFrame(opcode: .text, payload: Data(string.utf8))
        try await sendRaw(frame)
        print("[WebSocket] Send complete")
    }

    /// Wait for a specific event (one-shot). Used by handshake challenge.
    func waitForEvent(named eventName: String, timeout: TimeInterval = 10) async throws -> WSEvent {
        try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            _ = addMessageHandler { message in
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

    /// Wait for a specific response by request ID (one-shot). Used by handshake connect.
    func waitForResponse(id requestId: String, timeout: TimeInterval = 10) async throws -> WSResponse {
        try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            _ = addMessageHandler { message in
                guard !resumed else { return }
                if case .response(let response) = message, response.id == requestId {
                    resumed = true
                    continuation.resume(returning: response)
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

    /// Disconnect and clean up
    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil

        // Send close frame best-effort
        if connection != nil {
            let closeFrame = encodeFrame(opcode: .close, payload: Data())
            Task { try? await sendRaw(closeFrame) }
        }

        connection?.cancel()
        connection = nil
        messageHandlers.removeAll()
        buffer.removeAll()
        state = .disconnected
    }

    // MARK: - HTTP Upgrade Handshake

    private func performUpgrade(url: URL) async throws {
        // Generate random 16-byte WebSocket key
        var keyBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, 16, &keyBytes)
        let wsKey = Data(keyBytes).base64EncodedString()

        let host = url.host ?? "localhost"
        let portSuffix = url.port.map { ":\($0)" } ?? ""
        let path = url.path.isEmpty ? "/" : url.path

        let request = [
            "GET \(path) HTTP/1.1",
            "Host: \(host)\(portSuffix)",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Key: \(wsKey)",
            "Sec-WebSocket-Version: 13",
            "",
            ""
        ].joined(separator: "\r\n")

        try await sendRaw(Data(request.utf8))

        // Accumulate data until we receive the full HTTP headers (\r\n\r\n).
        // With TLS, the response may arrive in multiple TCP segments.
        let headerTerminator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        var accumulated = Data()
        let deadline = Date().addingTimeInterval(10)

        while Date() < deadline {
            let chunk = try await receiveRaw(maxLength: 8192)
            accumulated.append(chunk)

            if let range = accumulated.range(of: headerTerminator) {
                // Found end of HTTP headers — parse them
                let headerData = accumulated[accumulated.startIndex..<range.upperBound]
                guard let response = String(data: headerData, encoding: .utf8) ??
                        String(data: headerData, encoding: .ascii) else {
                    throw WSError.connectionFailed("Invalid upgrade response encoding")
                }

                print("[WebSocket] Upgrade response: \(response.prefix(200))")

                guard response.contains("101") else {
                    throw WSError.connectionFailed("WebSocket upgrade rejected: \(response.prefix(100))")
                }

                // Any data after the headers is the start of WebSocket frames — put it in the buffer
                let remaining = accumulated[range.upperBound...]
                if !remaining.isEmpty {
                    buffer.append(contentsOf: remaining)
                }
                return
            }

            // Safety: don't accumulate more than 16KB of headers
            if accumulated.count > 16384 {
                throw WSError.connectionFailed("Upgrade response too large")
            }
        }

        throw WSError.timeout
    }

    // MARK: - WebSocket Frame Encoding

    private enum Opcode: UInt8 {
        case text = 1, binary = 2, close = 8, ping = 9, pong = 0xA
    }

    private func encodeFrame(opcode: Opcode, payload: Data) -> Data {
        var frame = Data()

        // FIN (1) + opcode
        frame.append(0x80 | opcode.rawValue)

        // MASK (1) + payload length
        let length = payload.count
        if length < 126 {
            frame.append(0x80 | UInt8(length))
        } else if length < 65536 {
            frame.append(0x80 | 126)
            frame.append(UInt8((length >> 8) & 0xFF))
            frame.append(UInt8(length & 0xFF))
        } else {
            frame.append(0x80 | 127)
            for i in (0..<8).reversed() {
                frame.append(UInt8((length >> (i * 8)) & 0xFF))
            }
        }

        // Random 4-byte masking key (required for client → server)
        var mask = [UInt8](repeating: 0, count: 4)
        _ = SecRandomCopyBytes(kSecRandomDefault, 4, &mask)
        frame.append(contentsOf: mask)

        // XOR-masked payload
        for i in 0..<payload.count {
            frame.append(payload[i] ^ mask[i % 4])
        }

        return frame
    }

    // MARK: - WebSocket Frame Decoding

    private struct DecodedFrame {
        let opcode: UInt8
        let payload: Data
        let totalLength: Int
    }

    private func decodeFrame(from data: Data) -> DecodedFrame? {
        guard data.count >= 2 else { return nil }

        let byte0 = data[data.startIndex]
        let byte1 = data[data.startIndex + 1]
        let opcode = byte0 & 0x0F
        let isMasked = (byte1 & 0x80) != 0
        var payloadLength = Int(byte1 & 0x7F)
        var offset = 2

        if payloadLength == 126 {
            guard data.count >= 4 else { return nil }
            payloadLength = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
            offset = 4
        } else if payloadLength == 127 {
            guard data.count >= 10 else { return nil }
            payloadLength = 0
            for i in 0..<8 {
                payloadLength = (payloadLength << 8) | Int(data[data.startIndex + 2 + i])
            }
            offset = 10
        }

        if isMasked {
            guard data.count >= offset + 4 else { return nil }
            offset += 4 // skip mask bytes (server→client is typically unmasked)
        }

        let totalLength = offset + payloadLength
        guard data.count >= totalLength else { return nil }

        var payload = Data(data[(data.startIndex + offset)..<(data.startIndex + offset + payloadLength)])

        // Unmask if needed (server frames shouldn't be masked, but handle it)
        if isMasked {
            let maskStart = offset - 4
            let mask = Array(data[(data.startIndex + maskStart)..<(data.startIndex + maskStart + 4)])
            for i in 0..<payload.count {
                payload[i] ^= mask[i % 4]
            }
        }

        return DecodedFrame(opcode: opcode, payload: payload, totalLength: totalLength)
    }

    // MARK: - Raw TCP I/O

    private func sendRaw(_ data: Data) async throws {
        guard let conn = connection else { throw WSError.disconnected }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            conn.send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            })
        }
    }

    private func receiveRaw(maxLength: Int = 65536) async throws -> Data {
        guard let conn = connection else { throw WSError.disconnected }
        return try await withCheckedThrowingContinuation { cont in
            conn.receive(minimumIncompleteLength: 1, maximumLength: maxLength) { data, _, _, error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume(returning: data ?? Data()) }
            }
        }
    }

    // MARK: - Receive Loop

    private func startReceiveLoop() {
        receiveTask = Task { [weak self] in
            guard let self else { return }
            do {
                // Process any data already buffered from HTTP upgrade
                if !self.buffer.isEmpty {
                    print("[WebSocket] Processing \(self.buffer.count) bytes buffered from upgrade")
                    self.processBuffer()
                }
                while !Task.isCancelled {
                    let data = try await self.receiveRaw()
                    print("[WebSocket] Received \(data.count) bytes")
                    self.buffer.append(data)
                    self.processBuffer()
                }
            } catch {
                if !Task.isCancelled {
                    print("[WebSocket] Receive loop error: \(error)")
                    self.state = .error(error.localizedDescription)
                }
            }
        }
    }

    private func processBuffer() {
        while let frame = decodeFrame(from: buffer) {
            buffer.removeFirst(frame.totalLength)
            handleFrame(opcode: frame.opcode, payload: frame.payload)
        }
    }

    private func handleFrame(opcode: UInt8, payload: Data) {
        switch opcode {
        case 1, 2: // text or binary
            let text = String(data: payload, encoding: .utf8)
            print("[WebSocket] Frame opcode=\(opcode) text=\(text?.prefix(200) ?? "<non-utf8>")")
            guard let text, let parsed = WSMessageParser.parse(text) else { return }
            for handler in messageHandlers {
                handler(parsed)
            }
        case 9: // ping → reply pong
            print("[WebSocket] Ping received")
            Task {
                let pong = encodeFrame(opcode: .pong, payload: payload)
                try? await sendRaw(pong)
            }
        case 8: // close
            var code: UInt16 = 0
            var reason = ""
            if payload.count >= 2 {
                code = UInt16(payload[0]) << 8 | UInt16(payload[1])
                if payload.count > 2 {
                    reason = String(data: payload[2...], encoding: .utf8) ?? "<non-utf8>"
                }
            }
            print("[WebSocket] Close frame: code=\(code) reason=\(reason)")
            disconnect()
        default:
            print("[WebSocket] Unknown frame opcode=\(opcode)")
            break
        }
    }

    private func startPingLoop() {
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(AppConstants.pingInterval))
                guard !Task.isCancelled, let self else { break }
                let ping = self.encodeFrame(opcode: .ping, payload: Data())
                try? await self.sendRaw(ping)
            }
        }
    }
}
