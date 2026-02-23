import Foundation

/// Represents the openclaw.json configuration file.
/// Uses [String: AnyCodable] for dynamic sections since the schema varies.
struct OpenClawConfig: Equatable {
    var rawJSON: [String: Any]
    var jsonString: String

    init(from data: Data) throws {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConfigError.invalidJSON
        }
        self.rawJSON = json
        self.jsonString = String(data: try JSONSerialization.data(
            withJSONObject: json, options: [.prettyPrinted, .sortedKeys]
        ), encoding: .utf8) ?? "{}"
    }

    init() {
        self.rawJSON = [:]
        self.jsonString = "{}"
    }

    func serialized() throws -> Data {
        try JSONSerialization.data(withJSONObject: rawJSON, options: [.prettyPrinted, .sortedKeys])
    }

    static func == (lhs: OpenClawConfig, rhs: OpenClawConfig) -> Bool {
        lhs.jsonString == rhs.jsonString
    }

    enum ConfigError: LocalizedError {
        case invalidJSON
        var errorDescription: String? { "Invalid JSON configuration" }
    }
}
