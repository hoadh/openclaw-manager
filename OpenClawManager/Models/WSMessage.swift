import Foundation

// MARK: - Outgoing Messages

struct WSRequestMessage: Encodable {
    let type = "req"
    let id: String
    let method: String
    let params: [String: JSONValue]?
}

// MARK: - Incoming Messages

enum WSIncoming {
    case response(WSResponse)
    case event(WSEvent)
    case unknown(String)
}

struct WSResponse {
    let id: String
    let ok: Bool
    let payload: JSONValue?
    /// Error can be a string or an object with code/message
    let error: String?
    let errorCode: String?
}

struct WSEvent {
    let event: String
    let payload: JSONValue?
    let seq: Int?
    let stateVersion: Int?
}

// MARK: - Device Info

struct DeviceInfo: Codable {
    let deviceId: String
    let name: String
    let platform: String

    static var current: DeviceInfo {
        DeviceInfo(
            deviceId: deviceIdentifier,
            name: ProcessInfo.processInfo.hostName,
            platform: "macos"
        )
    }

    private static var deviceIdentifier: String {
        let key = "deviceId"
        if let existing = UserDefaults.standard.string(forKey: key) {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

// MARK: - JSONValue (type-erased JSON)

enum JSONValue: Equatable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var intValue: Int? {
        if case .number(let n) = self { return Int(n) }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    /// Convert to native Foundation types for JSONSerialization
    var nativeValue: Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b
        case .null: return NSNull()
        case .array(let a): return a.map(\.nativeValue)
        case .object(let o): return o.mapValues(\.nativeValue)
        }
    }

    /// Create from native Foundation types
    static func from(_ value: Any) -> JSONValue {
        switch value {
        case let s as String: return .string(s)
        case let n as NSNumber:
            if CFBooleanGetTypeID() == CFGetTypeID(n) {
                return .bool(n.boolValue)
            }
            return .number(n.doubleValue)
        case let a as [Any]: return .array(a.map { from($0) })
        case let d as [String: Any]: return .object(d.mapValues { from($0) })
        case is NSNull: return .null
        default: return .string(String(describing: value))
        }
    }
}

extension JSONValue: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .null: try container.encodeNil()
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        }
    }
}

extension JSONValue: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            self = .null
        }
    }
}

// MARK: - Parsing

enum WSMessageParser {
    static func parse(_ text: String) -> WSIncoming? {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else {
            return nil
        }

        switch type {
        case "res":
            guard let id = json["id"] as? String else { return nil }
            let ok = json["ok"] as? Bool ?? false
            let payload = json["payload"].map { JSONValue.from($0) }
            // Error can be a string or an object with code/message
            let error: String?
            let errorCode: String?
            if let errStr = json["error"] as? String {
                error = errStr
                errorCode = nil
            } else if let errObj = json["error"] as? [String: Any] {
                error = errObj["message"] as? String
                errorCode = errObj["code"] as? String
            } else {
                error = nil
                errorCode = nil
            }
            return .response(WSResponse(id: id, ok: ok, payload: payload, error: error, errorCode: errorCode))

        case "event":
            guard let event = json["event"] as? String else { return nil }
            let payload = json["payload"].map { JSONValue.from($0) }
            let seq = json["seq"] as? Int
            let stateVersion = json["stateVersion"] as? Int
            return .event(WSEvent(event: event, payload: payload, seq: seq, stateVersion: stateVersion))

        default:
            return .unknown(type)
        }
    }

    static func encode(_ message: any Encodable) throws -> String {
        let data = try JSONEncoder().encode(message)
        guard let string = String(data: data, encoding: .utf8) else {
            throw WSError.encodingFailed
        }
        return string
    }
}

enum WSError: LocalizedError {
    case encodingFailed
    case connectionFailed(String)
    case handshakeFailed(String)
    case timeout
    case disconnected

    var errorDescription: String? {
        switch self {
        case .encodingFailed: "Failed to encode message"
        case .connectionFailed(let msg): "Connection failed: \(msg)"
        case .handshakeFailed(let msg): "Handshake failed: \(msg)"
        case .timeout: "Request timed out"
        case .disconnected: "Disconnected from server"
        }
    }
}
