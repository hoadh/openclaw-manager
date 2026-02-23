import Foundation

@MainActor
@Observable
final class SSHTunnelManager {
    private(set) var isRunning = false
    private(set) var localPort: Int = 0

    private var process: Process?
    private var errorPipe: Pipe?

    /// Opens SSH tunnel. Returns local port when ready.
    func open(
        user: String,
        host: String,
        sshPort: Int = 22,
        remoteHost: String = "127.0.0.1",
        remotePort: Int = AppConstants.defaultPort,
        keyPath: String? = nil
    ) async throws -> Int {
        await close()

        let port = try findAvailablePort()
        self.localPort = port

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")

        var args = [
            "-N",
            "-L", "127.0.0.1:\(port):\(remoteHost):\(remotePort)",
            "-p", "\(sshPort)",
            "-o", "ServerAliveInterval=30",
            "-o", "ServerAliveCountMax=3",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "BatchMode=yes",
        ]

        if let keyPath, !keyPath.isEmpty {
            let expandedPath = (keyPath as NSString).expandingTildeInPath
            args += ["-i", expandedPath]
        }

        args.append("\(user)@\(host)")
        process.arguments = args

        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = FileHandle.nullDevice
        self.errorPipe = pipe
        self.process = process

        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.isRunning = false
            }
        }

        try process.run()
        isRunning = true

        try await waitForTunnelReady(port: port)
        return port
    }

    /// Close the SSH tunnel (non-blocking)
    func close() async {
        guard let process, process.isRunning else {
            self.process = nil
            isRunning = false
            return
        }
        process.terminate()

        // Wait in background with timeout, then force kill
        let p = process
        await withCheckedContinuation { continuation in
            Task.detached {
                let deadline = Date().addingTimeInterval(5)
                while p.isRunning && Date() < deadline {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if p.isRunning {
                    p.interrupt() // SIGINT as fallback
                }
                continuation.resume()
            }
        }

        self.process = nil
        isRunning = false
        localPort = 0
    }

    /// Read any error output from SSH
    var lastError: String? {
        guard let pipe = errorPipe else { return nil }
        let data = pipe.fileHandleForReading.availableData
        return data.isEmpty ? nil : String(data: data, encoding: .utf8)
    }

    // MARK: - Private

    private nonisolated func findAvailablePort() throws -> Int {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { throw SSHTunnelError.portBindFailed }
        defer { Darwin.close(sock) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw SSHTunnelError.portBindFailed }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                getsockname(sock, sockPtr, &addrLen)
            }
        }
        guard nameResult == 0 else { throw SSHTunnelError.portBindFailed }

        return Int(UInt16(bigEndian: boundAddr.sin_port))
    }

    private func waitForTunnelReady(port: Int) async throws {
        let deadline = Date().addingTimeInterval(AppConstants.sshTunnelTimeout)

        while Date() < deadline {
            if checkPortOpen(port) { return }
            try await Task.sleep(for: .milliseconds(250))

            if let p = process, !p.isRunning {
                let error = lastError ?? "SSH process exited unexpectedly"
                throw SSHTunnelError.processExited(error)
            }
        }
        throw SSHTunnelError.timeout
    }

    private nonisolated func checkPortOpen(_ port: Int) -> Bool {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }
}

enum SSHTunnelError: LocalizedError {
    case portBindFailed
    case processExited(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .portBindFailed: "Failed to find available port"
        case .processExited(let msg): "SSH tunnel failed: \(msg)"
        case .timeout: "SSH tunnel connection timed out"
        }
    }
}
