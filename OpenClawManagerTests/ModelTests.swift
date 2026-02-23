import Testing
import Foundation
@testable import OpenClawManager

@Suite("Model Encoding/Decoding")
struct ModelTests {

    @Test("Host encodes and decodes correctly")
    func hostRoundtrip() throws {
        let host = Host(
            name: "Test VPS",
            hostname: "10.0.0.1",
            port: 18789,
            connectionMethod: .sshTunnel,
            sshUser: "root",
            sshPort: 22,
            sshKeyPath: "~/.ssh/id_ed25519"
        )

        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)

        #expect(decoded.name == host.name)
        #expect(decoded.hostname == host.hostname)
        #expect(decoded.port == host.port)
        #expect(decoded.connectionMethod == .sshTunnel)
        #expect(decoded.sshUser == "root")
        #expect(decoded.sshPort == 22)
        #expect(decoded.sshKeyPath == "~/.ssh/id_ed25519")
    }

    @Test("Host with all connection methods")
    func connectionMethods() throws {
        for method in ConnectionMethod.allCases {
            let host = Host(name: "Test", hostname: "test.com", connectionMethod: method)
            let data = try JSONEncoder().encode(host)
            let decoded = try JSONDecoder().decode(Host.self, from: data)
            #expect(decoded.connectionMethod == method)
        }
    }

    @Test("GatewayStatus encodes and decodes")
    func gatewayStatusRoundtrip() throws {
        let status = GatewayStatus(
            isOnline: true,
            version: "2.4.1",
            pid: 28491,
            memoryMB: 142.0,
            startedAt: Date()
        )

        let data = try JSONEncoder().encode(status)
        let decoded = try JSONDecoder().decode(GatewayStatus.self, from: data)

        #expect(decoded.isOnline == true)
        #expect(decoded.version == "2.4.1")
        #expect(decoded.pid == 28491)
    }

    @Test("Channel encodes and decodes")
    func channelRoundtrip() throws {
        let channel = Channel(
            id: "ch-1",
            name: "slack-general",
            provider: "Slack",
            status: .active,
            sessionCount: 8,
            messagesPerHour: 245
        )

        let data = try JSONEncoder().encode(channel)
        let decoded = try JSONDecoder().decode(Channel.self, from: data)

        #expect(decoded.id == "ch-1")
        #expect(decoded.name == "slack-general")
        #expect(decoded.status == .active)
    }

    @Test("Session encodes and decodes")
    func sessionRoundtrip() throws {
        let session = Session(
            id: "ses-abc",
            channelName: "web-chat",
            userName: "@john",
            agentName: "support-agent",
            status: .active,
            lastMessage: "Hello!",
            startedAt: Date(),
            updatedAt: Date()
        )

        let data = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(Session.self, from: data)

        #expect(decoded.id == "ses-abc")
        #expect(decoded.status == .active)
        #expect(decoded.userName == "@john")
    }

    @Test("ConnectionState labels are correct")
    func connectionStateLabels() {
        #expect(ConnectionState.disconnected.label == "Disconnected")
        #expect(ConnectionState.connecting.label == "Connecting...")
        #expect(ConnectionState.connected.label == "Connected")
        #expect(ConnectionState.reconnecting(attempt: 3).label == "Reconnecting (3)...")
        #expect(ConnectionState.error("fail").label == "Error: fail")
    }

    @Test("ConnectionState isConnected")
    func connectionStateIsConnected() {
        #expect(ConnectionState.connected.isConnected == true)
        #expect(ConnectionState.disconnected.isConnected == false)
        #expect(ConnectionState.connecting.isConnected == false)
    }
}

@Suite("JSONValue")
struct JSONValueTests {

    @Test("JSONValue from native types")
    func fromNative() {
        #expect(JSONValue.from("hello") == .string("hello"))
        #expect(JSONValue.from(42) == .number(42))
        #expect(JSONValue.from(true) == .bool(true))
        #expect(JSONValue.from(NSNull()) == .null)
    }

    @Test("JSONValue roundtrip encoding")
    func roundtrip() throws {
        let value: JSONValue = .object([
            "name": .string("test"),
            "count": .number(5),
            "active": .bool(true),
            "tags": .array([.string("a"), .string("b")]),
            "meta": .null
        ])

        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(decoded == value)
    }

    @Test("JSONValue accessors")
    func accessors() {
        #expect(JSONValue.string("hi").stringValue == "hi")
        #expect(JSONValue.number(42).intValue == 42)
        #expect(JSONValue.bool(true).boolValue == true)
        #expect(JSONValue.object([:]).objectValue != nil)
        #expect(JSONValue.array([]).arrayValue != nil)
    }
}

@Suite("WSMessage Parsing")
struct WSMessageParsingTests {

    @Test("Parse response message")
    func parseResponse() {
        let json = """
        {"type":"res","id":"abc-123","ok":true,"payload":{"status":"online"}}
        """
        guard let result = WSMessageParser.parse(json) else {
            Issue.record("Failed to parse")
            return
        }
        if case .response(let response) = result {
            #expect(response.id == "abc-123")
            #expect(response.ok == true)
            #expect(response.payload?.objectValue?["status"]?.stringValue == "online")
        } else {
            Issue.record("Expected response, got different type")
        }
    }

    @Test("Parse event message")
    func parseEvent() {
        let json = """
        {"type":"event","event":"gateway.status.changed","payload":{"ok":true},"seq":1}
        """
        guard let result = WSMessageParser.parse(json) else {
            Issue.record("Failed to parse")
            return
        }
        if case .event(let event) = result {
            #expect(event.event == "gateway.status.changed")
            #expect(event.seq == 1)
        } else {
            Issue.record("Expected event, got different type")
        }
    }

    @Test("Parse invalid JSON returns nil")
    func parseInvalid() {
        #expect(WSMessageParser.parse("not json") == nil)
        #expect(WSMessageParser.parse("{}") == nil)
    }

    @Test("Encode request message")
    func encodeRequest() throws {
        let msg = WSRequestMessage(id: "test-1", method: "gateway.status", params: nil)
        let string = try WSMessageParser.encode(msg)
        #expect(string.contains("gateway.status"))
        #expect(string.contains("test-1"))
    }
}
